import 'dart:async';
import 'dart:io';

import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'attention_score.dart';
import 'ble_provisioning.dart';
import 'device_stream_config.dart';
import 'frontal_trends.dart';
import 'spectrum_canvas.dart';
import 'signal_canvas.dart';
import 'waveform.dart';
import 'filter_config.dart';

/// 应用根：MaterialApp + 主屏幕。
class AxonDemoApp extends StatelessWidget {
  const AxonDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF326B5D),
      surface: const Color(0xFFFFFDF8),
      onSurface: const Color(0xFF20312C),
    );
    return MaterialApp(
      title: 'Axon EEG Demo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFFF6F5EF),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF6F5EF),
          surfaceTintColor: Colors.transparent,
        ),
        fontFamilyFallback: const [
          'Microsoft YaHei UI',
          'PingFang SC',
          'Noto Sans CJK SC',
          'Noto Sans SC',
        ],
        useMaterial3: true,
      ),
      home: const AxonDemoScreen(),
    );
  }
}

/// 主屏幕：设备选择、采集控制与实时 EEG 显示。
class AxonDemoScreen extends StatefulWidget {
  const AxonDemoScreen({super.key, this.createAxon = Axon.new});

  final Axon Function() createAxon;

  @override
  State<AxonDemoScreen> createState() => _AxonDemoScreenState();
}

class _AxonDemoScreenState extends State<AxonDemoScreen> {
  Axon? _axon;
  StreamSubscription<List<DeviceInfo>>? _deviceWatch;
  List<DeviceInfo> _devices = const [];
  final _simulators = <String, String>{};
  int _nextSimulatorId = 0xf00000;
  String? _discoveryError;
  String? _selectedSerial;
  bool _acquisitionStep = false;
  AxonSession? _session;
  AxonSubscription? _subscription;
  StreamSubscription<SampleBlock>? _firstFrame;
  StreamSubscription<SessionDiagnostic>? _diagnosticSub;
  AxonProcessingPipeline? _attentionPipeline;
  StreamSubscription<AttentionScoreEvent>? _attentionSub;
  final _attention = AttentionScoreHistory();
  bool _receivedData = false;
  bool _hasStopped = false;
  double? _sampleRateHz;
  String? _acquisitionError;
  FrontalTrendMonitor? _trendMonitor;
  List<String> _channelLabels = const [];
  List<String> _channelUnits = const [];
  int _channel = 0;
  int _viewMode = 0; // 0=波形 1=频谱 2=信号 3=趋势 4=注意力分数
  /// Dart 侧维护的滤波器链（每次 start 时重建 native pipeline）。
  // 串联高通和低通，分别设置带通的两个截止频率。
  final List<FilterEntry> _filters = [
    FilterEntry(kind: FilterKind.highPass, cutoffHz: 0.4),
    FilterEntry(kind: FilterKind.lowPass, cutoffHz: 70),
    FilterEntry(kind: FilterKind.notch, cutoffHz: 50, order: 1, q: 20),
  ];

  bool get _running => _session != null;
  LycheeBleCapture? _bleCapture;
  Timer? _blePoll;
  bool _scanningBle = false;
  String? _bleMessage;
  String? _deviceMessage;

  bool get _supportsBle =>
      Platform.isWindows || Platform.isLinux || Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    try {
      final axon = _axon = widget.createAxon();
      axon.start();
      _deviceWatch = axon.watchDevices().listen(
        _updateDevices,
        onError: (Object error) {
          if (mounted) setState(() => _discoveryError = '设备发现失败：$error');
        },
      );
    } catch (error) {
      _discoveryError = '设备发现启动失败：$error';
    }
  }

  void _updateDevices(List<DeviceInfo> devices) {
    if (!mounted) return;
    final disconnected =
        _selectedSerial != null &&
        !devices.any((device) => device.serial == _selectedSerial);
    if (disconnected) {
      if (_running) _stop();
      _attention.reset();
    }
    setState(() {
      _devices = devices;
      _discoveryError = null;
      if (disconnected) {
        _deviceMessage = '所选设备已断开。请重新连接或选择其他设备。';
        _selectedSerial = null;
        _acquisitionStep = false;
      }
    });
  }

  Future<void> _connectBle() async {
    final axon = _axon;
    if (axon == null || _scanningBle || _bleCapture != null) return;
    setState(() {
      _scanningBle = true;
      _bleMessage = '正在扫描附近的蓝牙设备…';
      _deviceMessage = null;
    });
    try {
      if (Platform.isAndroid) {
        const android = MethodChannel('axon_demo/bluetooth');
        final granted = await android.invokeMethod<bool>('requestPermissions');
        if (!mounted) return;
        if (granted != true) {
          setState(() => _bleMessage = '请在系统设置中允许蓝牙扫描所需的权限');
          return;
        }
      }
      final devices = await LycheeBleProvisioning.scan();
      if (!mounted) return;
      if (devices.isEmpty) {
        setState(() => _bleMessage = '未发现蓝牙设备。请确认设备已开启，再重新扫描。');
        return;
      }
      setState(() => _bleMessage = null);
      final selected = await showDialog<LycheeBlePeripheral>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('选择力之蓝牙设备'),
          children: [
            for (final device in devices)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, device),
                child: Text('${device.name} · ${device.address}'),
              ),
          ],
        ),
      );
      if (!mounted || selected == null) return;
      _bleCapture = axon.connectLycheeBle(selected.address);
      _blePoll = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _refreshBleStatus(),
      );
      _refreshBleStatus();
    } catch (error) {
      if (mounted) {
        setState(() => _bleMessage = '蓝牙操作失败。请检查蓝牙后重试。\n$error');
      }
    } finally {
      if (mounted) setState(() => _scanningBle = false);
    }
  }

  void _refreshBleStatus() {
    final capture = _bleCapture;
    if (capture == null) return;
    try {
      final (:state, :error) = capture.status;
      final message = switch (state) {
        LycheeBleCaptureState.connecting => '正在连接蓝牙设备…',
        LycheeBleCaptureState.initializing => '正在启用蓝牙数据通知…',
        LycheeBleCaptureState.ready => '蓝牙已连接，收到数据后设备将出现在列表中',
        LycheeBleCaptureState.closed =>
          '蓝牙连接已结束${error == null ? '' : '：$error'}',
      };
      if (state == LycheeBleCaptureState.closed) {
        _disconnectBle(message);
      } else if (_bleMessage != message) {
        setState(() => _bleMessage = message);
      }
    } catch (error) {
      _disconnectBle('读取蓝牙连接状态失败：$error');
    }
  }

  void _disconnectBle([String? message]) {
    _blePoll?.cancel();
    _bleCapture?.dispose();
    setState(() {
      _bleCapture = null;
      _bleMessage = message;
    });
  }

  static const _simulatorChoices = [
    (name: 'BCS100', model: DeviceModel.lycheeBcs100, channels: 1),
    (name: '自定义 EEG', model: DeviceModel.custom, channels: 19),
    (name: 'Lychee BCI100', model: DeviceModel.lycheeBci100, channels: 3),
    (name: 'EEG 分数模拟器', model: DeviceModel.custom, channels: 3),
  ];

  Future<void> _addSimulator() async {
    final axon = _axon;
    if (axon == null) return;
    final choice = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('选择模拟器'),
        children: [
          for (final (index, option) in _simulatorChoices.indexed)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, index),
              child: Text('${option.name}（${option.channels} 通道）'),
            ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    final (:name, :model, :channels) = _simulatorChoices[choice];
    try {
      String serial;
      do {
        serial = (_nextSimulatorId++ & 0xffffff)
            .toRadixString(16)
            .padLeft(6, '0')
            .toUpperCase();
      } while (_simulators.containsKey(serial) ||
          _devices.any((device) => device.serial == serial));

      final simulator = axon.startSimulator(
        model: model,
        serial: serial,
        customOptions: model == DeviceModel.custom
            ? CustomSimulatorOptions(eegChannels: channels)
            : null,
      );
      _simulators[simulator.serial] = name;
      setState(() => _deviceMessage = null);
    } catch (error) {
      setState(() => _deviceMessage = '添加模拟器失败。请重试。\n$error');
    }
  }

  DeviceStreamInfo? _eegStream(String serial) {
    final activeStreams = _axon!
        .deviceStreams(serial)
        .where((stream) => stream.availability == StreamAvailability.active)
        .toList();
    try {
      return selectDemoStream(activeStreams);
    } on StateError {
      return null;
    } on UnsupportedError {
      return null;
    }
  }

  String _deviceName(DeviceInfo device) {
    return _simulators[device.serial] ??
        (device.name.isEmpty ? 'EEG 设备' : device.name);
  }

  String _deviceDetails(DeviceInfo device) {
    return _simulators.containsKey(device.serial)
        ? device.serial
        : '实际设备 · ${device.serial}';
  }

  void _start() {
    final axon = _axon;
    final serial = _selectedSerial;
    if (axon == null || serial == null || _running) return;

    AxonSession? session;
    try {
      final eeg = _eegStream(serial);
      if (eeg == null) {
        setState(() => _acquisitionError = '所选设备暂无可用的 EEG 数据。请检查设备后重试。');
        return;
      }
      final channels = axon.deviceStreamChannels(serial, eeg.id);
      final labels = List.generate(eeg.numChannels, (index) {
        final label = index < channels.length ? channels[index].label : '';
        return label.isEmpty ? 'Ch${index + 1}' : label;
      });
      session = axon.newSession(serial);
      final pipeline = session.createPipeline(eeg.id);
      pipeline.replaceFilters(_filters.map((filter) => filter.toStage()));
      final subscription = pipeline.subscribe()
        ..configureSpectrum()
        ..configureBandPower()
        ..configureCognitive();
      final trendMonitor = FrontalTrendMonitor(
        samples: subscription.signal,
        stream: eeg,
        channels: [
          for (final (index, label) in labels.indexed)
            FrontalTrendChannel(
              label,
              index < channels.length ? channels[index] : null,
            ),
        ],
        simulated: _simulators.containsKey(serial),
      );
      final firstFrame = subscription.signal
          .where((block) => block.frameCount > 0)
          .take(1)
          .listen(
            (_) {
              if (mounted && identical(_subscription, subscription)) {
                setState(() {
                  _receivedData = true;
                  _acquisitionError = null;
                });
              }
            },
            onError: (Object error) {
              if (mounted && identical(_subscription, subscription)) {
                setState(
                  () => _acquisitionError = '读取 EEG 数据失败。请停止采集后重试。\n$error',
                );
              }
            },
          );
      _diagnosticSub = subscription.diagnostics.listen(
        (event) => debugPrint(
          'axon ${event.stage}: ${event.kind} ${event.diagnostic}',
        ),
        onError: (Object error) => debugPrint('axon diagnostics: $error'),
      );
      _attention.begin();
      _startAttention(session, eeg.id);
      setState(() {
        _session = session;
        _subscription = subscription;
        _firstFrame = firstFrame;
        _trendMonitor = trendMonitor;
        _channelLabels = labels;
        _channelUnits = [for (final channel in channels) channel.unit.trim()];
        _channel = 0;
        _receivedData = false;
        _sampleRateHz = eeg.sampleRateHz;
        _acquisitionError = null;
      });
    } catch (error) {
      try {
        session?.dispose();
      } catch (cleanupError) {
        debugPrint('关闭未启动的采集会话失败：$cleanupError');
      }
      setState(() => _acquisitionError = '启动采集失败。请检查设备后重试。\n$error');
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
    _attentionPipeline?.dispose();
    _attentionPipeline = null;
  }

  void _stop() {
    final session = _session;
    final trendMonitor = _trendMonitor;
    _firstFrame?.cancel();
    _firstFrame = null;
    _diagnosticSub?.cancel();
    _diagnosticSub = null;
    _attention.stop();
    setState(() {
      _session = null;
      _subscription = null;
      _trendMonitor = null;
      _channelLabels = const [];
      _channelUnits = const [];
      _channel = 0;
      _receivedData = false;
      _hasStopped = true;
      _sampleRateHz = null;
      _acquisitionError = null;
    });
    try {
      try {
        try {
          _closeAttention();
        } finally {
          trendMonitor?.dispose();
        }
      } finally {
        session?.dispose();
      }
    } catch (error) {
      setState(() => _acquisitionError = '停止采集失败：$error');
    }
  }

  void _showMessage(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _openFilterSheet() {
    final serial = _selectedSerial;
    double sampleRateHz;
    try {
      sampleRateHz = serial == null
          ? 250
          : _eegStream(serial)?.sampleRateHz ?? 250;
    } catch (error) {
      _showMessage('读取设备采样率失败：$error');
      return;
    }
    showFilterSheet(
      context,
      filters: _filters,
      sampleRateHz: sampleRateHz,
      onApply: (updated) {
        setState(
          () => _filters
            ..clear()
            ..addAll(updated),
        );
      },
    );
  }

  void _selectChannel(int? channel) {
    if (channel == null) return;
    try {
      _subscription?.configureBandPower(selectedChannel: channel);
      _subscription?.configureCognitive(selectedChannel: channel);
      setState(() => _channel = channel);
    } catch (error) {
      _showMessage('切换通道失败：$error');
    }
  }

  @override
  void dispose() {
    _blePoll?.cancel();
    _bleCapture?.dispose();
    _deviceWatch?.cancel();
    _firstFrame?.cancel();
    _diagnosticSub?.cancel();
    try {
      try {
        _closeAttention();
      } finally {
        _attention.dispose();
        _trendMonitor?.dispose();
      }
    } finally {
      _axon?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_acquisitionStep ? '数据采集' : 'Axon EEG'),
        leading: _acquisitionStep
            ? IconButton(
                tooltip: _running ? '请先停止采集' : '返回选择设备',
                icon: const Icon(Icons.arrow_back),
                onPressed: _running
                    ? null
                    : () => setState(() => _acquisitionStep = false),
              )
            : null,
        actions: [
          if (Platform.isWindows && !_acquisitionStep)
            IconButton(
              onPressed: _scanningBle || _bleCapture != null
                  ? null
                  : () => showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const BleProvisioningDialog(),
                    ),
              icon: const Icon(Icons.bluetooth_searching),
              tooltip: '蓝牙配网',
            ),
          if (_acquisitionStep)
            IconButton(
              onPressed: _openFilterSheet,
              icon: const Icon(Icons.tune),
              tooltip: '滤波器',
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _acquisitionStep ? _buildAcquisition() : _buildDeviceSelection(),
      ),
    );
  }

  Widget _buildDeviceSelection() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  '选择采集设备',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '连接 EEG 设备，或用模拟信号体验实时采集。',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              Material(
                color: scheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: _devices.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          '暂无可选设备',
                          style: theme.textTheme.titleMedium,
                        ),
                      )
                    : RadioGroup<String>(
                        groupValue: _selectedSerial,
                        onChanged: (serial) {
                          if (serial != _selectedSerial) _attention.reset();
                          setState(() {
                            _selectedSerial = serial;
                            _deviceMessage = null;
                          });
                        },
                        child: Column(
                          children: [
                            for (final (index, device) in _devices.indexed) ...[
                              if (index > 0)
                                const Divider(
                                  height: 1,
                                  indent: 16,
                                  endIndent: 16,
                                ),
                              RadioListTile<String>(
                                value: device.serial,
                                selected: device.serial == _selectedSerial,
                                selectedTileColor: scheme.primaryContainer,
                                title: Text(_deviceName(device)),
                                subtitle: Text(_deviceDetails(device)),
                              ),
                            ],
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_supportsBle)
                    OutlinedButton.icon(
                      onPressed: _bleCapture != null
                          ? () => _disconnectBle()
                          : _scanningBle || _discoveryError != null
                          ? null
                          : _connectBle,
                      icon: const Icon(Icons.bluetooth),
                      label: Text(_bleCapture == null ? '连接蓝牙设备' : '断开蓝牙设备'),
                    ),
                  OutlinedButton.icon(
                    onPressed: _discoveryError == null && !_scanningBle
                        ? _addSimulator
                        : null,
                    icon: const Icon(Icons.science_outlined),
                    label: const Text('使用模拟器'),
                  ),
                ],
              ),
              for (final message in [
                _deviceMessage,
                _bleMessage,
                _discoveryError,
              ])
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        message,
                        style: TextStyle(
                          color: message == _discoveryError
                              ? scheme.error
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              const SizedBox(height: 24),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton(
                  onPressed: _selectedSerial == null || _scanningBle
                      ? null
                      : () => setState(() {
                          _hasStopped = false;
                          _acquisitionError = null;
                          _acquisitionStep = true;
                        }),
                  child: const Text('进入数据采集'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAcquisition() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final device = _devices.firstWhere(
      (device) => device.serial == _selectedSerial,
    );
    final (status, statusIcon) = switch ((
      _running,
      _receivedData,
      _hasStopped,
    )) {
      (true, true, _) => ('正在采集', Icons.sensors),
      (true, false, _) => ('等待 EEG 数据', Icons.schedule),
      (false, _, true) => ('已停止', Icons.stop_circle_outlined),
      _ => ('待开始', Icons.radio_button_unchecked),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _deviceName(device),
                    style: theme.textTheme.titleLarge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    _deviceDetails(device),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Semantics(
                liveRegion: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, size: 18, color: scheme.primary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        status,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _running ? _stop : _start,
                icon: Icon(_running ? Icons.stop : Icons.play_arrow),
                label: Text(_running ? '停止采集' : '开始采集'),
              ),
            ],
          ),
          if (_acquisitionError case final error?)
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(error, style: TextStyle(color: scheme.error)),
                ),
              ),
            ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  for (final (index, name) in const [
                    '波形',
                    '频谱',
                    '信号',
                    '趋势',
                    '注意力分数',
                  ].indexed)
                    ChoiceChip(
                      label: Text(name),
                      selected: _viewMode == index,
                      showCheckmark: false,
                      onSelected: (selected) {
                        if (selected) setState(() => _viewMode = index);
                      },
                    ),
                ],
              ),
              if (_running && (_viewMode == 1 || _viewMode == 2))
                DropdownButton<int>(
                  value: _channel,
                  items: [
                    for (final (index, label) in _channelLabels.indexed)
                      DropdownMenuItem(value: index, child: Text(label)),
                  ],
                  onChanged: _selectChannel,
                ),
              if (_sampleRateHz case final rate?)
                Text(
                  '${_channelLabels.length} 通道 · ${rate.toStringAsFixed(rate == rate.roundToDouble() ? 0 : 2)} Hz',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Material(
              color: scheme.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: _viewMode == 4
                  ? AttentionScoreView(history: _attention)
                  : !_running
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          _hasStopped
                              ? '选择「开始采集」可继续查看实时数据。'
                              : '开始采集后，这里会显示实时 EEG 数据。',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : IndexedStack(
                      key: ValueKey(_subscription),
                      index: _viewMode,
                      sizing: StackFit.expand,
                      children: [
                        if (_viewMode == 0)
                          WaveformCanvas(
                            stream:
                                _subscription?.signal ?? const Stream.empty(),
                            numChannels: _channelLabels.length,
                            channelLabels: _channelLabels,
                            channelUnits: _channelUnits,
                          )
                        else
                          const SizedBox.shrink(),
                        SpectrumCanvas(
                          stream:
                              _subscription?.spectrum ?? const Stream.empty(),
                          channel: _channel,
                        ),
                        SignalCanvas(
                          stream:
                              _subscription?.bandPower ?? const Stream.empty(),
                          cognitiveStream: _subscription?.cognitive,
                        ),
                        if (_viewMode == 3)
                          FrontalTrendPanel(monitor: _trendMonitor),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
