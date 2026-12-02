import 'dart:async';
import 'dart:typed_data';

import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';

final _frontalSite = RegExp(r'^(FP[12Z]|AF[1-8Z])$');
final _otherSite = RegExp(r'^(FC|FT|C|T|TP|CP|P|PO|O|I)[0-9Z]$');

bool isFrontalElectrode(String label) =>
    _frontalSite.hasMatch(label.trim().toUpperCase());

bool isOtherElectrode(String label) =>
    _otherSite.hasMatch(label.trim().toUpperCase());

double? microvoltScale(String unit) => switch (unit.trim()) {
  'uV' || 'µV' || 'μV' => 1,
  'mV' => 1000,
  'V' => 1000000,
  'nV' => 0.001,
  _ => null,
};

Float32List selectedSamplesUv(SampleBlock block, List<(int, double)> channels) {
  if (channels.length == block.numChannels &&
      channels.indexed.every((entry) => entry.$2 == (entry.$1, 1.0))) {
    return block.data;
  }
  final values = Float32List(block.frameCount * channels.length);
  var i = 0;
  for (var frame = 0; frame < block.frameCount; frame++) {
    for (final (index, scale) in channels) {
      values[i++] = block.data[frame * block.numChannels + index] * scale;
    }
  }
  return values;
}

class FrontalTrendChannel {
  FrontalTrendChannel(this.label, DeviceStreamChannelInfo? descriptor)
    : scale = microvoltScale(descriptor?.unit ?? ''),
      frontal = [label, descriptor?.name ?? ''].any(isFrontalElectrode),
      excluded = [label, descriptor?.name ?? ''].any(isOtherElectrode);

  final String label;
  final double? scale;
  final bool frontal;
  final bool excluded;

  bool get selectable => scale != null && !excluded;
}

class FrontalTrendMonitor extends ChangeNotifier {
  FrontalTrendMonitor({
    required this.samples,
    required this.stream,
    required this.channels,
    required this.simulated,
  }) {
    final confirmed = [
      for (final (index, channel) in channels.indexed)
        if (channel.selectable && channel.frontal) index,
    ];
    if (confirmed.length == 1 || confirmed.length == 3) {
      selected.addAll(confirmed);
    }
  }

  static const staleAfter = Duration(seconds: 5);
  static const historySpan = Duration(minutes: 2);
  static const _maxHistory = 600;
  final Stream<SampleBlock> samples;
  final DeviceStreamInfo stream;
  final List<FrontalTrendChannel> channels;
  final bool simulated;
  final selected = <int>{};
  final history = <FrontalEegTrendEvent>[];

  FrontalEegTrends? _analyzer;
  StreamSubscription<SampleBlock>? _listener;
  Timer? _staleTimer;
  bool stale = false;
  String? error;

  bool get running => _analyzer != null;
  bool get supported => stream.samplingMode == SamplingMode.uniform;
  FrontalEegTrendEvent? get latest =>
      stale || history.isEmpty ? null : history.last;

  void select(int index, bool checked) {
    if (running || !channels[index].selectable) return;
    if (checked && selected.length < 3) selected.add(index);
    if (!checked) selected.remove(index);
    history.clear();
    error = null;
    stale = false;
    notifyListeners();
  }

  void start() {
    if (running ||
        !supported ||
        (selected.length != 1 && selected.length != 3)) {
      return;
    }
    history.clear();
    stale = false;
    error = null;
    final indexes = selected.toList()..sort();
    final inputs = [
      for (final index in indexes) (index, channels[index].scale!),
    ];
    try {
      final analyzer = _analyzer = FrontalEegTrends(
        sampleRateHz: stream.sampleRateHz,
        channelCount: inputs.length,
        qualityFallback: true,
      );
      _listener = samples.listen(
        (block) {
          try {
            if (block.numChannels != channels.length ||
                block.sampleRateHz != stream.sampleRateHz ||
                block.samplingMode != SamplingMode.uniform) {
              _fail('EEG 数据格式已变化，请重新开始采集。');
              return;
            }
            final events = analyzer.pushBlock(
              timestampUs: block.startTimestamp,
              samplesUv: selectedSamplesUv(block, inputs),
            );
            if (events.isEmpty) {
              _armExpiry();
              return;
            }
            for (final event in events) {
              if (history.isNotEmpty &&
                  event.timestampUs < history.last.timestampUs) {
                history.clear();
              }
              history.add(event);
            }
            final cutoff =
                history.last.timestampUs - historySpan.inMicroseconds;
            history.removeWhere((event) => event.timestampUs < cutoff);
            if (history.length > _maxHistory) {
              history.removeRange(0, history.length - _maxHistory);
            }
            stale = false;
            _armExpiry();
            notifyListeners();
          } catch (e) {
            _fail('处理趋势失败：$e');
          }
        },
        onError: (Object e) => _fail('读取 EEG 失败：$e'),
        onDone: () => _fail('EEG 数据流已结束。'),
      );
      _armExpiry();
    } catch (e) {
      _fail('启动趋势监测失败：$e');
      return;
    }
    notifyListeners();
  }

  void _armExpiry() {
    _staleTimer?.cancel();
    _staleTimer = Timer(staleAfter, () {
      stale = true;
      try {
        _analyzer?.discontinuity();
        notifyListeners();
      } catch (e) {
        _fail('恢复趋势监测失败：$e');
      }
    });
  }

  void _fail(String message) {
    _release();
    error = message;
    notifyListeners();
  }

  void stop() {
    _release();
    notifyListeners();
  }

  void _release() {
    _staleTimer?.cancel();
    unawaited(_listener?.cancel());
    _listener = null;
    final analyzer = _analyzer;
    _analyzer = null;
    try {
      analyzer?.dispose();
    } finally {
      history.clear();
      stale = false;
    }
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }
}

String _qualityDetail(FrontalEegQualityFailure failure) {
  final (label, unit) = switch (failure.metric) {
    'nonFiniteFraction' => ('无效样本比例', '%'),
    'flatlineFraction' => ('平线比例', '%'),
    'peakToPeakUv' => ('峰峰值', ' µV'),
    'transientFraction' => ('突跳比例', '%'),
    'maxJumpUv' => ('最大相邻样本差值', ' µV'),
    'featurePowerUv2' => ('4–30 Hz 功率', ' µV²'),
    'slowPowerFraction' => ('低频功率占比', '%'),
    'highPowerFraction' => ('高频功率占比', '%'),
    _ => (failure.metric, ''),
  };
  final comparison = switch (failure.comparison) {
    'atLeast' => '≥ ',
    'atMost' => '≤ ',
    'lessThan' => '< ',
    _ => '',
  };
  String format(double value, {bool exact = false}) {
    final scaled = unit == '%' ? value * 100 : value;
    final text = exact
        ? scaled.toString()
        : scaled.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
    return '$text$unit';
  }

  final threshold = format(failure.threshold);
  var measured = format(failure.measured);
  if (measured == threshold && failure.measured != failure.threshold) {
    measured = format(failure.measured, exact: true);
  }
  return '$label未通过 · 实测 $measured · 合格要求 $comparison$threshold';
}

class FrontalTrendPanel extends StatelessWidget {
  const FrontalTrendPanel({super.key, required this.monitor});

  final FrontalTrendMonitor? monitor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final monitor = this.monitor;
    if (monitor == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _statusChip(
              Icons.schedule,
              '等待设备',
              scheme.surfaceContainerHighest,
              scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 8),
            const Text('选择设备并开始采集后，可监测专注与疲劳趋势。'),
          ],
        ),
      );
    }
    return ListenableBuilder(
      listenable: monitor,
      builder: (context, _) {
        final event = monitor.latest;
        final ready = event?.status == FrontalEegTrendStatus.ready;
        final lowQuality = event?.status == FrontalEegTrendStatus.lowQuality;
        final focus = event?.focus;
        final fatigue = event?.fatigue;
        final assessment = event?.assessment;
        final focusLevel = ready ? assessment?.focusLevel : null;
        final (stateIcon, stateLabel) = switch (event?.status) {
          FrontalEegTrendStatus.ready => switch (focusLevel) {
            FrontalEegTrendState.lower => (Icons.center_focus_weak, '走神倾向'),
            FrontalEegTrendState.nearBaseline => (
              Icons.horizontal_rule,
              '接近基线',
            ),
            FrontalEegTrendState.higher => (Icons.center_focus_strong, '专注'),
            null when assessment == null => (Icons.show_chart, '仅提供趋势分'),
            null => (Icons.more_horiz, '评估中'),
          },
          FrontalEegTrendStatus.calibrating => (Icons.tune, '校准中'),
          FrontalEegTrendStatus.lowQuality when focus != null => (
            Icons.show_chart,
            '参考分',
          ),
          FrontalEegTrendStatus.lowQuality
              when event!.baselineWindows < event.baselineTarget =>
            (Icons.tune, '校准中'),
          FrontalEegTrendStatus.lowQuality => (Icons.more_horiz, '评估暂缓'),
          FrontalEegTrendStatus.missingData => (Icons.link_off, '数据不连续'),
          null when monitor.stale => (Icons.schedule, '数据已过期'),
          null when monitor.error != null => (Icons.error_outline, '监测异常'),
          null when !monitor.supported => (Icons.info_outline, '暂不支持评估'),
          null when !monitor.running => (Icons.schedule, '等待开始'),
          null => (Icons.schedule, '等待数据'),
        };
        final status = switch (event?.status) {
          FrontalEegTrendStatus.calibrating =>
            '正在建立个人基线 · 已完成 ${event!.baselineWindows}/${event.baselineTarget} 个合格窗口',
          FrontalEegTrendStatus.lowQuality => null,
          FrontalEegTrendStatus.missingData => 'EEG 数据不连续。请检查设备连接，等待新数据。',
          FrontalEegTrendStatus.ready => '与本次采集的个人基线比较',
          _ when monitor.stale => '数据已过期。请检查设备连接，等待新数据。',
          _ => '正在等待 EEG 数据。',
        };
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Semantics(
              header: true,
              child: Text(
                '专注与疲劳趋势',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _statusChip(
                    stateIcon,
                    stateLabel,
                    focusLevel == null
                        ? scheme.surfaceContainerHighest
                        : scheme.primaryContainer,
                    focusLevel == null
                        ? scheme.onSurfaceVariant
                        : scheme.onPrimaryContainer,
                  ),
                  if (ready && assessment?.recovering == true)
                    _statusChip(
                      Icons.trending_up,
                      '积极回升',
                      scheme.secondaryContainer,
                      scheme.onSecondaryContainer,
                    ),
                  if (ready && assessment?.fatigueTendency == true)
                    _statusChip(
                      Icons.battery_2_bar_outlined,
                      '疲劳倾向',
                      scheme.tertiaryContainer,
                      scheme.onTertiaryContainer,
                    ),
                  if (event != null &&
                      (lowQuality ||
                          assessment?.frequentlyDisturbed == true ||
                          event.qualityFailures?.isNotEmpty == true))
                    IconButton(
                      tooltip: '查看信号质量详情',
                      icon: Icon(
                        Icons.warning_amber_rounded,
                        color: scheme.error,
                      ),
                      onPressed: () =>
                          _showQualityDetails(context, monitor, event),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (!monitor.supported)
              const Text('趋势监测需要均匀采样的 EEG 数据。')
            else if (!monitor.running) ...[
              Text(
                monitor.simulated
                    ? '请选择 1 或 3 路通道来演示个人基线校准。'
                    : '请选择实际佩戴在前额的 EEG 通道，共 1 或 3 路。',
              ),
              const SizedBox(height: 4),
              Text(
                monitor.simulated
                    ? '取得 8 个合格窗口需要至少 32 秒。'
                    : '开始后请睁眼静坐，至少采集 32 秒，取得 8 个合格窗口以建立个人基线。',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (index, channel) in monitor.channels.indexed)
                    FilterChip(
                      label: Text(
                        '${channel.label} · ${channel.frontal
                            ? '前额'
                            : channel.excluded
                            ? '非前额'
                            : '位置待确认'}${channel.scale == null ? ' · 单位未知' : ''}',
                      ),
                      selected: monitor.selected.contains(index),
                      onSelected:
                          channel.selectable &&
                              (monitor.selected.length < 3 ||
                                  monitor.selected.contains(index))
                          ? (checked) => monitor.select(index, checked)
                          : null,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed:
                      monitor.selected.length == 1 ||
                          monitor.selected.length == 3
                      ? monitor.start
                      : null,
                  child: const Text('确认前额通道并开始'),
                ),
              ),
            ] else ...[
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text(
                    monitor.selected
                        .map((i) => monitor.channels[i].label)
                        .join('、'),
                  ),
                  TextButton.icon(
                    onPressed: monitor.stop,
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('停止趋势监测'),
                  ),
                ],
              ),
              if (status != null) ...[
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  child: Row(
                    children: [
                      Icon(
                        ready ? Icons.show_chart : stateIcon,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(status)),
                    ],
                  ),
                ),
              ],
              if (event?.status == FrontalEegTrendStatus.calibrating)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: LinearProgressIndicator(
                    value: event!.baselineWindows / event.baselineTarget,
                    semanticsLabel: '个人基线校准进度',
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                '最近 2 分钟 · 相对个人基线 · 0–100 分，50 为基线',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              _trend(context, '专注', focus, scheme.primary, true),
              const SizedBox(height: 16),
              _trend(context, '疲劳', fatigue, scheme.tertiary, false),
            ],
            if (monitor.error case final error?)
              Text(error, style: TextStyle(color: scheme.error)),
          ],
        );
      },
    );
  }

  void _showQualityDetails(
    BuildContext context,
    FrontalTrendMonitor monitor,
    FrontalEegTrendEvent event,
  ) {
    final inputOrder = monitor.selected.toList()..sort();
    final selectedCount = inputOrder.length;
    final failures = event.qualityFailures;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('信号质量详情'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (event.status == FrontalEegTrendStatus.lowQuality)
              Text(event.focus == null ? '信号质量不足，暂时无法判断。' : '信号质量不足，当前分数仅供参考。'),
            if (event.assessment?.frequentlyDisturbed == true)
              const Text('近期信号频繁受扰。'),
            if (event.baselineWindows < event.baselineTarget)
              Text('校准需要 $selectedCount 路信号都合格。'),
            Text('本次有 ${event.validChannels}/$selectedCount 路信号合格。'),
            if (failures == null &&
                event.status == FrontalEegTrendStatus.lowQuality)
              const Text('当前运行库未提供具体质检数据。'),
            for (final failure
                in failures ?? const <FrontalEegQualityFailure>[])
              if (failure.channelIndex >= 0 &&
                  failure.channelIndex < selectedCount)
                Text(
                  '${monitor.channels[inputOrder[failure.channelIndex]].label} · ${_qualityDetail(failure)}',
                ),
            const SizedBox(height: 8),
            Text(monitor.simulated ? '模拟信号质量会随采集窗口变化。' : '可检查电极接触，并等待信号稳定。'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Widget _trend(
    BuildContext context,
    String title,
    FrontalEegRelativeTrend? value,
    Color color,
    bool focus,
  ) {
    final relative = switch (value?.state) {
      FrontalEegTrendState.lower => '低于基线',
      FrontalEegTrendState.nearBaseline => '接近基线',
      FrontalEegTrendState.higher => '高于基线',
      null => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value == null
              ? '$title  —'
              : '$title  ${value.score.round()} · $relative',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 88,
          width: double.infinity,
          child: CustomPaint(
            key: ValueKey(focus ? 'focusTrendChart' : 'fatigueTrendChart'),
            painter: _TrendPainter(
              history: List.of(monitor!.history),
              focus: focus,
              color: color,
              baseline: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
      ],
    );
  }
}

Chip _statusChip(
  IconData icon,
  String label,
  Color background,
  Color foreground,
) {
  return Chip(
    avatar: Icon(icon, size: 18, color: foreground),
    label: Text(label),
    labelStyle: TextStyle(color: foreground),
    backgroundColor: background,
    side: BorderSide.none,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.history,
    required this.focus,
    required this.color,
    required this.baseline,
  });

  final List<FrontalEegTrendEvent> history;
  final bool focus;
  final Color color;
  final Color baseline;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawLine(
      Offset(0, mid),
      Offset(size.width, mid),
      Paint()..color = baseline,
    );
    if (history.isEmpty) return;
    final end = history.last.timestampUs;
    final span = FrontalTrendMonitor.historySpan.inMicroseconds;
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    Offset? previous;
    int? previousTime;
    for (final event in history) {
      final value = focus ? event.focus : event.fatigue;
      if (value == null) {
        previous = null;
        previousTime = null;
        continue;
      }
      final point = Offset(
        (1 - (end - event.timestampUs) / span) * (size.width - 2),
        (1 - value.score.clamp(0, 100) / 100) * size.height,
      );
      if (previous != null &&
          event.timestampUs - previousTime! <=
              FrontalTrendMonitor.staleAfter.inMicroseconds) {
        canvas.drawLine(previous, point, stroke);
      } else {
        canvas.drawCircle(point, 1, stroke);
      }
      previous = point;
      previousTime = event.timestampUs;
    }
  }

  @override
  bool shouldRepaint(_TrendPainter oldDelegate) => true;
}
