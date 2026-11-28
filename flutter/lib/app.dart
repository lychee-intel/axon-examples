import 'dart:async';
import 'dart:io';
import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';

import 'spectrum_canvas.dart';
import 'signal_canvas.dart';
import 'waveform.dart';
import 'filter_config.dart';
import 'device_stream_config.dart';
import 'attention_score.dart';
import 'ble_provisioning.dart';

/// 数据源：协议模拟器 / EEG 分数模拟器 / 力之真实数据。
enum _DataSource { simulator, eegSimulator, lychee }

/// 应用根：MaterialApp + 主屏幕。
class AxonDemoApp extends StatelessWidget {
  const AxonDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Axon EEG Demo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blueGrey),
        useMaterial3: true,
      ),
      home: const AxonDemoScreen(),
    );
  }
}

/// 主屏幕：启停按钮、通道选择和实时分析画布。
class AxonDemoScreen extends StatefulWidget {
  const AxonDemoScreen({super.key, this.createAxon = Axon.new});

  final Axon Function() createAxon;

  @override
  State<AxonDemoScreen> createState() => _AxonDemoScreenState();
}

class _AxonDemoScreenState extends State<AxonDemoScreen> {
  late final Axon _axon;
  AxonSession? _deviceSession;
  AxonProcessingPipeline? _pipeline;
  AxonSubscription? _session;
  AxonProcessingPipeline? _attentionPipeline;
  AxonSubscription? _attentionSession;
  StreamSubscription<AttentionScoreEvent>? _attentionSub;
  final _attention = AttentionScoreHistory();
  AxonSimulator? _simulator;
  StreamSubscription<SampleBlock>? _dataSub;
  StreamSubscription<SessionDiagnostic>? _diagnosticSub;
  StreamSubscription<List<DeviceInfo>>? _deviceSub;
  List<DeviceInfo> _devices = const [];
  String? _selectedDeviceSerial;
  bool _running = false;
  _DataSource _dataSource = _DataSource.simulator;
  int _numChannels = 3;
  List<String> _channelLabels = List.generate(3, (i) => 'CH${i + 1}');
  double _sampleRateHz = 250;
  int _channel = 0;
  int _viewMode = 0; // 0=波形 1=频谱 2=信号 3=注意力分数
  final List<double> _recorded = [];

  /// Dart 侧维护的滤波器链（每次 start 时重建 native pipeline）。
  final List<FilterEntry> _filters = [FilterEntry()]; // 默认带一个 40Hz 低通

  String? get _connectedDeviceSerial {
    final serial = _selectedDeviceSerial;
    return _devices.any((device) => device.serial == serial) ? serial : null;
  }

  @override
  void initState() {
    super.initState();
    _axon = widget.createAxon();
    _axon.start();
    _deviceSub = _axon.watchDevices().listen(
      (devices) {
        if (!mounted) return;
        setState(() {
          _devices = devices;
          if (!_running) _selectedDeviceSerial = _connectedDeviceSerial;
        });
      },
      onError: (Object error, StackTrace stack) =>
          debugPrint('device watch: $error'),
    );
  }

  void _start() {
    _attention.begin();
    try {
      final serial = switch (_dataSource) {
        _DataSource.simulator => () {
          _axon.start();
          final simulator = _axon.startSimulator(
            model: DeviceModel.lycheeBci100,
            serial: '0A1B2C',
          );
          _simulator = simulator;
          return simulator.serial;
        }(),
        _DataSource.eegSimulator => () {
          _axon.start();
          final simulator = _axon.startSimulator(
            model: DeviceModel.custom,
            serial: 'attention-preview',
            customOptions: CustomSimulatorOptions(eegChannels: 3),
          );
          _simulator = simulator;
          return simulator.serial;
        }(),
        _DataSource.lychee => () {
          _axon.start();
          final selected = _connectedDeviceSerial;
          if (selected == null) throw StateError('请选择已连接设备');
          return selected;
        }(),
      };
      final stream = selectDemoStream(_axon.deviceStreams(serial));
      final deviceSession = _axon.newSession(serial);
      _deviceSession = deviceSession;
      final pipeline = deviceSession.createPipeline(stream.id);
      _pipeline = pipeline;
      _numChannels = stream.numChannels;
      _sampleRateHz = stream.sampleRateHz;
      _channelLabels = _axon
          .deviceStreamChannels(serial, stream.id)
          .map(
            (channel) => channel.label.isEmpty ? channel.name : channel.label,
          )
          .toList(growable: false);
      _channel = 0;
      _recorded.clear();
      for (final filter in _filters) {
        pipeline.addFilter(filter.toStage());
      }
      final session = pipeline.subscribe();
      _session = session;
      _diagnosticSub = session.diagnostics.listen((event) {
        debugPrint('axon ${event.stage}: ${event.kind} ${event.diagnostic}');
      });
      // 默认频谱配置：fft 1024、hop 512（50% 重叠）、Hann、symmetric、Amplitude 刻度。
      session.configureSpectrum(fftSize: 1024, hop: 512);
      // 默认信号分析配置：与频谱同参数，selectedChannel 跟随当前通道。
      session.configureBandPower(
        fftSize: 1024,
        hop: 512,
        selectedChannel: _channel,
      );
      // 认知指标（Focus/Calm/SQI），供 SignalCanvas 下半部分显示。
      session.configureCognitive();
      session.events.listen((e) {
        debugPrint('axon event: ${e.eventType} @ ${e.onset}');
      });
      _dataSub = session.signal.listen((b) => _recorded.addAll(b.data));
      _startAttention(deviceSession, stream.id);
      switch (_dataSource) {
        case _DataSource.lychee:
          setState(() {
            _running = true;
            _channel = 0;
          });
        case _DataSource.simulator:
        case _DataSource.eegSimulator:
          setState(() => _running = true);
      }
    } catch (e) {
      _stop();
      _showMessage('启动失败：$e');
    }
  }

  void _startAttention(AxonSession deviceSession, String streamId) {
    try {
      // The score uses every EEG channel on its own unfiltered branch.
      final pipeline = deviceSession.createPipeline(streamId);
      _attentionPipeline = pipeline;
      final subscription = pipeline.subscribe(
        deliveryKinds: {DeliveryKind.attentionScore},
      );
      _attentionSession = subscription;
      _attentionSub = subscription.attentionScoreStream.listen(
        _attention.add,
        onError: (Object error, StackTrace stack) {
          _closeAttention();
          _attention.fail('$error');
        },
      );
      subscription.configureAttentionScore();
    } catch (error) {
      _closeAttention();
      _attention.fail('$error');
    }
  }

  void _closeAttention() {
    _attentionSub?.cancel();
    _attentionSub = null;
    _attentionSession?.dispose();
    _attentionSession = null;
    _attentionPipeline?.dispose();
    _attentionPipeline = null;
  }

  void _stop() {
    _diagnosticSub?.cancel();
    _diagnosticSub = null;
    _closeAttention();
    _attention.stop();
    _dataSub?.cancel();
    _dataSub = null;
    _session?.dispose();
    _session = null;
    _pipeline?.dispose();
    _pipeline = null;
    _deviceSession?.dispose();
    _deviceSession = null;
    _simulator?.stop();
    _simulator = null;
    setState(() {
      _running = false;
      _selectedDeviceSerial = _connectedDeviceSerial;
    });
  }

  void _showMessage(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _openFilterSheet() {
    showFilterSheet(
      context,
      filters: _filters,
      sampleRateHz: _sampleRateHz,
      onApply: (updated) {
        setState(
          () => _filters
            ..clear()
            ..addAll(updated),
        );
      },
    );
  }

  @override
  void dispose() {
    _deviceSub?.cancel();
    _diagnosticSub?.cancel();
    _closeAttention();
    _attention.dispose();
    _dataSub?.cancel();
    _session?.dispose();
    _pipeline?.dispose();
    _deviceSession?.dispose();
    _simulator?.stop();
    _axon.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final useConnectedDevice = _dataSource == _DataSource.lychee;
    final connectedSerial = _connectedDeviceSerial;
    final canStart =
        !_running && (!useConnectedDevice || connectedSerial != null);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Axon EEG Demo'),
        actions: [
          if (Platform.isWindows)
            IconButton(
              onPressed: _running
                  ? null
                  : () => showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const BleProvisioningDialog(),
                    ),
              icon: const Icon(Icons.bluetooth_searching),
              tooltip: '蓝牙配网',
            ),
          IconButton(
            onPressed: _openFilterSheet,
            icon: const Icon(Icons.tune),
            tooltip: 'Filters',
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: canStart ? _start : null,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('开始'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _running ? _stop : null,
                  icon: const Icon(Icons.stop),
                  label: const Text('停止'),
                ),
                SegmentedButton<_DataSource>(
                  segments: const [
                    ButtonSegment(
                      value: _DataSource.simulator,
                      label: Text('Lychee BCI100 模拟器'),
                      icon: Icon(Icons.memory),
                    ),
                    ButtonSegment(
                      value: _DataSource.eegSimulator,
                      label: Text('EEG 分数模拟器'),
                      icon: Icon(Icons.science_outlined),
                    ),
                    ButtonSegment(
                      value: _DataSource.lychee,
                      label: Text('力之真实数据'),
                      icon: Icon(Icons.sensors),
                    ),
                  ],
                  selected: {_dataSource},
                  onSelectionChanged: _running
                      ? null
                      : (sel) async {
                          final src = sel.first;
                          _attention.reset();
                          setState(() {
                            _dataSource = src;
                            _recorded.clear();
                            _numChannels = 3;
                            _channel = 0;
                            _sampleRateHz = 250;
                          });
                        },
                ),
                if (useConnectedDevice)
                  Tooltip(
                    message: '已连接设备',
                    child: SizedBox(
                      width: 256,
                      child: DropdownButton<String>(
                        isExpanded: true,
                        menuMaxHeight: 280,
                        value: connectedSerial,
                        hint: const Text('选择已连接设备'),
                        disabledHint: Text(
                          _running && _selectedDeviceSerial != null
                              ? '$_selectedDeviceSerial（已断开）'
                              : '暂无已连接设备',
                        ),
                        items: [
                          for (final device in _devices)
                            DropdownMenuItem(
                              value: device.serial,
                              child: Text(
                                device.name.isEmpty
                                    ? device.serial
                                    : '${device.name} · ${device.serial}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _running || _devices.isEmpty
                            ? null
                            : (serial) => setState(
                                () => _selectedDeviceSerial = serial,
                              ),
                      ),
                    ),
                  ),
                if (_running)
                  DropdownButton<int>(
                    value: _channel,
                    items: _channelLabels
                        .asMap()
                        .entries
                        .map(
                          (e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _channel = v);
                      // 信号分析跟随当前通道
                      _session?.configureBandPower(
                        fftSize: 1024,
                        hop: 512,
                        selectedChannel: v,
                      );
                    },
                  ),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(
                      value: 0,
                      label: Text('波形'),
                      icon: Icon(Icons.show_chart),
                    ),
                    ButtonSegment(
                      value: 1,
                      label: Text('频谱'),
                      icon: Icon(Icons.graphic_eq),
                    ),
                    ButtonSegment(
                      value: 2,
                      label: Text('信号'),
                      icon: Icon(Icons.insights),
                    ),
                    ButtonSegment(
                      value: 3,
                      label: Text('注意力分数'),
                      icon: Icon(Icons.psychology),
                    ),
                  ],
                  selected: {_viewMode},
                  onSelectionChanged: (sel) =>
                      setState(() => _viewMode = sel.first),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: scheme.outlineVariant),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _viewMode == 3
                      ? AttentionScoreView(history: _attention)
                      : _viewMode == 1
                      ? SpectrumCanvas(
                          key: ObjectKey(_session),
                          stream: _session?.spectrum ?? const Stream.empty(),
                          channel: _channel,
                        )
                      : _viewMode == 2
                      ? SignalCanvas(
                          key: ObjectKey(_session),
                          stream: _session?.bandPower ?? const Stream.empty(),
                          cognitiveStream: _session?.cognitive,
                        )
                      : WaveformCanvas(
                          key: ObjectKey(_session),
                          stream: _session?.signal ?? const Stream.empty(),
                          numChannels: _numChannels,
                          channelLabels: _channelLabels,
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
