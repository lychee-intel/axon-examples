import 'dart:async';
import 'dart:io';
import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';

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

/// 主屏幕：设备选择、采集控制与实时 EEG 显示。
class AxonDemoScreen extends StatefulWidget {
  const AxonDemoScreen({super.key});

  @override
  State<AxonDemoScreen> createState() => _AxonDemoScreenState();
}

class _AxonDemoScreenState extends State<AxonDemoScreen> {
  Axon? _axon;
  StreamSubscription<List<DeviceInfo>>? _deviceWatch;
  List<DeviceInfo> _devices = const [];
  final _simulators = <String, DeviceModel>{};
  int _nextSimulatorId = 0xf00000;
  String? _discoveryError;
  String? _selectedSerial;
  AxonSession? _session;
  AxonSubscription? _subscription;
  FrontalTrendMonitor? _trendMonitor;
  List<String> _channelLabels = const [];
  int _channel = 0;
  int _viewMode = 0; // 0=波形 1=频谱 2=信号 3=趋势
  /// Dart 侧维护的滤波器链（每次 start 时重建 native pipeline）。
  final List<FilterEntry> _filters = [FilterEntry()]; // 默认带一个 40Hz 低通

  bool get _running => _session != null;
  LycheeBleCapture? _bleCapture;
  Timer? _blePoll;
  bool _scanningBle = false;
  String? _bleMessage;

  @override
  void initState() {
    super.initState();
    try {
      final axon = _axon = Axon();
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
    if (disconnected && _running) {
      _stop();
      _showMessage('采集设备已断开');
    }
    setState(() {
      _devices = devices;
      _discoveryError = null;
      if (disconnected) _selectedSerial = null;
    });
  }

  Future<void> _connectBle() async {
    final axon = _axon;
    if (axon == null || _scanningBle || _bleCapture != null) return;
    setState(() {
      _scanningBle = true;
      _bleMessage = '正在扫描附近的蓝牙设备…';
    });
    try {
      final devices = await LycheeBleProvisioning.scan();
      if (!mounted) return;
      if (devices.isEmpty) {
        setState(() => _bleMessage = '未发现正在广播的蓝牙设备');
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
      if (mounted) setState(() => _bleMessage = '蓝牙操作失败：$error');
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

  static const _simulatorNames = {
    DeviceModel.lycheeBcs100: 'BCS100',
    DeviceModel.custom: '自定义 EEG',
  };

  Future<void> _addSimulator() async {
    final axon = _axon;
    if (axon == null) return;
    final model = await showDialog<DeviceModel>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('添加模拟器'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, DeviceModel.lycheeBcs100),
            child: const Text('BCS100（1 通道）'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, DeviceModel.custom),
            child: const Text('自定义 EEG（19 通道）'),
          ),
        ],
      ),
    );
    if (!mounted || model == null) return;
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
            ? CustomSimulatorOptions(eegChannels: 19)
            : null,
      );
      _simulators[simulator.serial] = model;
    } catch (error) {
      _showMessage('添加模拟器失败：$error');
    }
  }

  DeviceStreamInfo? _eegStream(String serial) => _axon!
      .deviceStreams(serial)
      .where(
        (stream) =>
            stream.kind == StreamKind.eeg &&
            stream.availability == StreamAvailability.active,
      )
      .firstOrNull;

  String _deviceLabel(DeviceInfo device) {
    final model = _simulators[device.serial];
    if (model != null) {
      return '模拟 · ${_simulatorNames[model]} · ${device.serial}';
    }
    return device.name.isEmpty
        ? device.serial
        : '${device.name} · ${device.serial}';
  }

  void _start() {
    final axon = _axon;
    final serial = _selectedSerial;
    if (axon == null || serial == null || _running) return;

    AxonSession? session;
    try {
      final eeg = _eegStream(serial);
      if (eeg == null) {
        _showMessage('所选设备没有可用的 EEG 数据流');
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
        session: session,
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
      setState(() {
        _session = session;
        _subscription = subscription;
        _trendMonitor = trendMonitor;
        _channelLabels = labels;
        _channel = 0;
      });
    } catch (error) {
      try {
        session?.dispose();
      } catch (cleanupError) {
        debugPrint('关闭未启动的采集会话失败：$cleanupError');
      }
      _showMessage('启动采集失败：$error');
    }
  }

  void _stop() {
    final session = _session;
    final trendMonitor = _trendMonitor;
    setState(() {
      _session = null;
      _subscription = null;
      _trendMonitor = null;
      _channelLabels = const [];
      _channel = 0;
    });
    try {
      try {
        trendMonitor?.dispose();
      } finally {
        session?.dispose();
      }
    } catch (error) {
      _showMessage('停止采集失败：$error');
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
    try {
      _trendMonitor?.dispose();
    } finally {
      _axon?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Axon EEG Demo'),
        actions: [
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
                SizedBox(
                  width: 280,
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _selectedSerial,
                    hint: Text(_devices.isEmpty ? '暂无已连接设备' : '选择采集设备'),
                    items: [
                      for (final device in _devices)
                        DropdownMenuItem(
                          value: device.serial,
                          child: Text(
                            _deviceLabel(device),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _running
                        ? null
                        : (serial) => setState(() => _selectedSerial = serial),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _discoveryError == null ? _addSimulator : null,
                  icon: const Icon(Icons.add),
                  label: const Text('添加模拟器'),
                ),
                if (Platform.isWindows || Platform.isLinux)
                  OutlinedButton.icon(
                    onPressed: _bleCapture != null
                        ? () => _disconnectBle()
                        : _scanningBle || _discoveryError != null
                        ? null
                        : _connectBle,
                    icon: const Icon(Icons.bluetooth),
                    label: Text(_bleCapture == null ? '连接蓝牙设备' : '断开蓝牙设备'),
                  ),
                FilledButton.icon(
                  onPressed: _running || _selectedSerial == null
                      ? null
                      : _start,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('开始'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _running ? _stop : null,
                  icon: const Icon(Icons.stop),
                  label: const Text('停止'),
                ),
                if (_running && _viewMode != 3)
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
                    onChanged: _selectChannel,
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
                      label: Text('趋势'),
                      icon: Icon(Icons.timeline),
                    ),
                  ],
                  selected: {_viewMode},
                  onSelectionChanged: (sel) =>
                      setState(() => _viewMode = sel.first),
                ),
              ],
            ),
          ),
          if (_discoveryError case final error?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(error, style: TextStyle(color: scheme.error)),
            ),
          if (_bleMessage case final message?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(message),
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
                  key: ValueKey(_subscription),
                  borderRadius: BorderRadius.circular(8),
                  child: switch (_viewMode) {
                    1 => SpectrumCanvas(
                      stream: _subscription?.spectrum ?? const Stream.empty(),
                      channel: _channel,
                    ),
                    2 => SignalCanvas(
                      stream: _subscription?.bandPower ?? const Stream.empty(),
                      cognitiveStream: _subscription?.cognitive,
                    ),
                    3 => FrontalTrendPanel(monitor: _trendMonitor),
                    _ => WaveformCanvas(
                      stream: _subscription?.signal ?? const Stream.empty(),
                      numChannels: _channelLabels.length,
                      channelLabels: _channelLabels,
                    ),
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
