import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_demo/frontal_trends.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'recognizes forehead labels without treating generic labels as sites',
    () {
      expect(isFrontalElectrode('Fp1'), isTrue);
      expect(isFrontalElectrode(' AF8 '), isTrue);
      expect(isFrontalElectrode('CH1'), isFalse);
      expect(isFrontalElectrode('F3'), isFalse);
      expect(isFrontalElectrode('O1'), isFalse);
      expect(isOtherElectrode('O1'), isTrue);
      expect(isOtherElectrode('CH1'), isFalse);
    },
  );

  test('extracts three interleaved channels in microvolts', () {
    final block = SampleBlock(
      startTimestamp: 0,
      sampleRateHz: 250,
      numChannels: 4,
      frameCount: 2,
      data: Float32List.fromList([1, 100, 2, 3, 4, 200, 5, 6]),
    );
    expect(selectedSamplesUv(block, [(0, 1.0), (2, 1.0), (3, 1000.0)]), [
      1,
      2,
      3000,
      4,
      5,
      6000,
    ]);
    expect(microvoltScale(' μV '), 1.0);
    expect(microvoltScale('mV'), 1000.0);
    expect(microvoltScale('counts'), isNull);
  });

  testWidgets('requires explicit selection for an unlabeled EEG site', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FrontalTrendPanel(monitor: null))),
    );
    expect(find.widgetWithText(Chip, '等待设备'), findsOneWidget);

    final monitor = FrontalTrendMonitor(
      samples: const Stream.empty(),
      stream: const DeviceStreamInfo(
        id: 'eeg',
        displayName: 'EEG',
        kind: StreamKind.eeg,
        availability: StreamAvailability.active,
        sampleRateHz: 250,
        numChannels: 4,
      ),
      channels: [
        for (final label in ['CH1', 'CH2', 'CH3', 'O1'])
          FrontalTrendChannel(
            label,
            DeviceStreamChannelInfo(
              name: '',
              label: label,
              unit: 'uV',
              gain: 1,
            ),
          ),
      ],
      simulated: false,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: FrontalTrendPanel(monitor: monitor)),
      ),
    );
    final start = find.widgetWithText(FilledButton, '确认前额通道并开始');
    expect(find.widgetWithText(Chip, '等待开始'), findsOneWidget);
    bool startEnabled() => tester.widget<FilledButton>(start).onPressed != null;
    expect(startEnabled(), isFalse);
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'O1 · 非前额'))
          .onSelected,
      isNull,
    );
    for (var index = 1; index <= 3; index++) {
      await tester.tap(find.text('CH$index · 位置待确认'));
      await tester.pump();
      expect(startEnabled(), index != 2);
    }
    expect(monitor.selected, {0, 1, 2});
    await tester.pumpWidget(const SizedBox.shrink());
    monitor.dispose();
  });

  testWidgets(
    'renders three-channel trends through poor windows and expires scores',
    (tester) async {
      final samples = StreamController<SampleBlock>.broadcast(sync: true);
      var waveformBlocks = 0;
      final waveform = samples.stream.listen((_) => waveformBlocks++);
      final monitor = FrontalTrendMonitor(
        samples: samples.stream,
        stream: const DeviceStreamInfo(
          id: 'eeg',
          displayName: 'EEG',
          kind: StreamKind.eeg,
          availability: StreamAvailability.active,
          sampleRateHz: 250,
          numChannels: 4,
        ),
        channels: [
          for (final label in ['Fp1', 'O1', 'Fp2', 'Fpz'])
            FrontalTrendChannel(
              label,
              DeviceStreamChannelInfo(
                name: '',
                label: label,
                unit: 'uV',
                gain: 1,
              ),
            ),
        ],
        simulated: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FrontalTrendPanel(monitor: monitor)),
        ),
      );
      expect(monitor.selected, {0, 2, 3});
      await tester.tap(find.text('确认前额通道并开始'));
      await tester.pump();
      expect(monitor.error, isNull);
      expect(monitor.running, isTrue);

      final clean = Float32List(4000);
      final elevated = Float32List(4000);
      final focusOnly = Float32List(4000);
      final fatigueOnly = Float32List(4000);
      for (var frame = 0; frame < 1000; frame++) {
        final t = frame * 2 * pi / 250;
        final sample = 5 * sin(6 * t) + 10 * sin(10 * t) + 5 * sin(18 * t);
        final changed = 9 * sin(6 * t) + 5 * sin(10 * t) + 9 * sin(18 * t);
        for (final channel in [0, 2, 3]) {
          clean[frame * 4 + channel] = sample;
          elevated[frame * 4 + channel] = changed;
          focusOnly[frame * 4 + channel] = sample + 5 * sin(18 * t);
          fatigueOnly[frame * 4 + channel] = sample + 5 * sin(6 * t);
        }
      }
      final dirty = Float32List.fromList(clean);
      for (var frame = 0; frame < 1000; frame++) {
        dirty[frame * 4] = 0;
        dirty[frame * 4 + 2] = 0;
      }
      var timestamp = 0;
      Future<void> send(Float32List data) async {
        samples.add(
          SampleBlock(
            startTimestamp: timestamp,
            sampleRateHz: 250,
            numChannels: 4,
            frameCount: data.length ~/ 4,
            data: data,
          ),
        );
        timestamp += 4000000;
        await tester.pump();
      }

      expect(find.text('正在等待 EEG 数据。'), findsOneWidget);
      expect(find.widgetWithText(Chip, '等待数据'), findsOneWidget);
      final qualityWarning = find.byTooltip('查看信号质量详情');
      Future<void> openQualityDetails() async {
        await tester.tap(qualityWarning);
        await tester.pumpAndSettle();
        expect(find.text('信号质量详情'), findsOneWidget);
      }

      Future<void> closeQualityDetails() async {
        await tester.tap(find.widgetWithText(TextButton, '关闭'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
      }

      expect(qualityWarning, findsNothing);
      await send(dirty);
      expect(qualityWarning, findsOneWidget);
      expect(find.textContaining('校准需要 3 路'), findsNothing);
      expect(find.textContaining('平线比例未通过'), findsNothing);
      expect(
        find.byKey(const ValueKey('fatigueTrendChart')).hitTestable(),
        findsOneWidget,
      );
      await openQualityDetails();
      expect(find.textContaining('校准需要 3 路'), findsOneWidget);
      if (monitor.latest!.qualityFailures != null) {
        final failures = monitor.latest!.qualityFailures!;
        expect(failures.map((failure) => failure.channelIndex), [0, 0, 1, 1]);
        expect(
          find.textContaining('平线比例未通过 · 实测 100% · 合格要求 < 35%'),
          findsNWidgets(2),
        );
        expect(find.textContaining('Fp2 · 平线比例未通过'), findsOneWidget);
        expect(find.textContaining('Fpz · 平线比例未通过'), findsNothing);
        expect(
          find.textContaining('峰峰值未通过 · 实测 0 µV · 合格要求 ≥ 0.5 µV'),
          findsNWidgets(2),
        );
      } else {
        expect(find.text('当前运行库未提供具体质检数据。'), findsOneWidget);
      }
      await closeQualityDetails();
      final largeSwing = Float32List.fromList(clean)
        ..[0] = 125
        ..[4] = -125;
      await send(largeSwing);
      expect(monitor.latest?.baselineWindows, 0);
      if (monitor.latest!.qualityFailures != null) {
        await openQualityDetails();
        expect(
          find.textContaining('Fp1 · 峰峰值未通过 · 实测 250 µV · 合格要求 ≤ 200 µV'),
          findsOneWidget,
        );
        await closeQualityDetails();
      }
      for (var i = 0; i < 8; i++) {
        await send(clean);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          (i + 1) / 8,
        );
      }
      expect(
        find.textContaining('8/8'),
        findsOneWidget,
        reason:
            'monitor: ${monitor.error}; status: ${monitor.latest?.status}; '
            'windows: ${monitor.latest?.baselineWindows}',
      );
      expect(find.widgetWithText(Chip, '校准中'), findsOneWidget);
      await send(clean);
      expect(find.text('专注  50 · 接近基线'), findsOneWidget);
      expect(find.text('疲劳  50 · 接近基线'), findsOneWidget);
      expect(qualityWarning, findsNothing);
      expect(
        find.widgetWithText(
          Chip,
          monitor.latest?.assessment == null ? '仅提供趋势分' : '评估中',
        ),
        findsOneWidget,
      );
      expect(find.text('可能较专注'), findsNothing);
      expect(find.text('可能出现疲劳'), findsNothing);
      await send(clean);
      final supportsAssessment = monitor.latest!.assessment != null;
      if (supportsAssessment) {
        expect(find.text('接近基线'), findsOneWidget);
      }
      await send(focusOnly);
      expect(find.text('可能较专注'), findsNothing);
      expect(find.text('可能出现疲劳'), findsNothing);
      expect(find.widgetWithText(Chip, '专注'), findsNothing);
      await send(fatigueOnly);
      expect(find.text('可能较专注'), findsNothing);
      expect(find.text('可能出现疲劳'), findsNothing);
      expect(find.text('疲劳倾向'), findsNothing);
      await send(fatigueOnly);
      if (supportsAssessment) {
        expect(find.widgetWithText(Chip, '走神倾向'), findsOneWidget);
      }
      await send(clean);
      await send(focusOnly);
      if (supportsAssessment) {
        expect(find.widgetWithText(Chip, '积极回升'), findsOneWidget);
        expect(find.widgetWithIcon(Chip, Icons.trending_up), findsOneWidget);
      }
      for (var i = 0; i < 3; i++) {
        await send(elevated);
      }
      if (supportsAssessment) {
        expect(find.widgetWithText(Chip, '专注'), findsOneWidget);
        expect(find.text('疲劳倾向'), findsOneWidget);
        expect(
          find.widgetWithIcon(Chip, Icons.battery_2_bar_outlined),
          findsOneWidget,
        );
      }
      timestamp += 4000000;
      await send(Float32List.sublistView(elevated, 0, 2000));
      expect(find.textContaining('EEG 数据不连续'), findsOneWidget);
      expect(find.widgetWithText(Chip, '数据不连续'), findsOneWidget);
      expect(find.widgetWithText(Chip, '专注'), findsNothing);
      expect(find.text('疲劳倾向'), findsNothing);
      timestamp += 4000000;
      final dirtyFocus = Float32List.fromList(focusOnly);
      for (var frame = 0; frame < 1000; frame++) {
        dirtyFocus[frame * 4] = 0;
        dirtyFocus[frame * 4 + 2] = 0;
        dirtyFocus[frame * 4 + 3] *= 10;
      }
      await send(dirtyFocus);
      expect(monitor.latest?.validChannels, 0);
      expect(monitor.latest?.focus?.score, allOf(isNotNull, greaterThan(60)));
      expect(find.textContaining(RegExp(r'^专注  \d')), findsOneWidget);
      expect(find.textContaining(RegExp(r'^疲劳  \d')), findsOneWidget);
      expect(find.widgetWithText(Chip, '参考分'), findsOneWidget);
      expect(find.textContaining('当前分数仅供参考'), findsNothing);
      expect(find.textContaining('专注相关信号'), findsNothing);
      expect(find.textContaining('疲劳相关信号'), findsNothing);
      expect(find.textContaining('电极接触'), findsNothing);
      await openQualityDetails();
      expect(find.textContaining('当前分数仅供参考'), findsOneWidget);
      expect(find.textContaining('电极接触'), findsOneWidget);
      await closeQualityDetails();
      expect(find.widgetWithText(Chip, '专注'), findsNothing);
      expect(find.text('疲劳倾向'), findsNothing);
      await send(dirty);
      await send(dirty);
      await send(elevated);
      expect(find.widgetWithText(Chip, '专注'), findsNothing);
      await send(elevated);
      if (supportsAssessment) {
        expect(find.widgetWithText(Chip, '专注'), findsOneWidget);
        expect(qualityWarning, findsOneWidget);
        await openQualityDetails();
        expect(find.text('近期信号频繁受扰。'), findsOneWidget);
        await closeQualityDetails();
      }

      await send(Float32List(clean.length));
      expect(find.text('专注  —'), findsOneWidget);
      expect(find.text('疲劳  —'), findsOneWidget);
      await send(elevated);
      expect(find.textContaining(RegExp(r'^专注  \d')), findsOneWidget);

      await tester.pump(FrontalTrendMonitor.staleAfter);
      expect(find.text('数据已过期。请检查设备连接，等待新数据。'), findsOneWidget);
      expect(find.widgetWithText(Chip, '数据已过期'), findsOneWidget);
      expect(find.text('专注  —'), findsOneWidget);
      expect(find.text('疲劳  —'), findsOneWidget);
      expect(find.widgetWithText(Chip, '专注'), findsNothing);
      expect(find.text('疲劳倾向'), findsNothing);
      expect(qualityWarning, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      monitor.dispose();
      final blocksBeforeDispose = waveformBlocks;
      await send(clean);
      expect(waveformBlocks, blocksBeforeDispose + 1);
      unawaited(waveform.cancel());
      unawaited(samples.close());
    },
    skip: !Platform.environment.containsKey('AXON_LIB_PATH'),
  );
}
