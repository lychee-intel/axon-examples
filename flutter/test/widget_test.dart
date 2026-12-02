import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_demo/app.dart';
import 'package:flutter_demo/frontal_trends.dart';
import 'package:flutter_demo/signal_canvas.dart';
import 'package:flutter_demo/spectrum_canvas.dart';
import 'package:flutter_demo/waveform.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Chinese button labels inherit the app font fallback', (
    tester,
  ) async {
    await tester.pumpWidget(const AxonDemoApp());

    final label = find.descendant(
      of: find.text('进入数据采集'),
      matching: find.byType(RichText),
    );
    expect(
      tester.widget<RichText>(label).text.style?.fontFamilyFallback,
      contains('Microsoft YaHei UI'),
    );
  });

  testWidgets('device setup fits a narrow window with larger text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(340, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const AxonDemoApp());

    expect(find.text('选择采集设备'), findsOneWidget);
    expect(find.text('使用模拟器'), findsOneWidget);
    final next = find.widgetWithText(FilledButton, '进入数据采集');
    await tester.ensureVisible(next);
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  for (final (simulator, channelCount, selectedChannels, readyWindows) in [
    ('BCS100', 1, ['CH1'], 2),
    ('自定义 EEG', 19, ['EEG 1', 'EEG 2', 'EEG 13'], 3),
  ]) {
    testWidgets(
      'collect and render calibrated trends from a $simulator simulator',
      (tester) async {
        await tester.pumpWidget(const AxonDemoApp());
        await tester.pump();
        if (Platform.isWindows || Platform.isLinux) {
          expect(find.text('连接蓝牙设备'), findsOneWidget);
        }
        final next = find.widgetWithText(FilledButton, '进入数据采集');
        final start = find.ancestor(
          of: find.text('开始采集'),
          matching: find.byWidgetPredicate((widget) => widget is FilledButton),
        );
        expect(tester.widget<FilledButton>(next).onPressed, isNull);
        expect(start, findsNothing);

        Future<void> addSimulator(String option) async {
          await tester.tap(find.text('使用模拟器'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(option));
          await tester.pumpAndSettle();
        }

        await addSimulator('自定义 EEG（19 通道）');
        await addSimulator('BCS100（1 通道）');

        final devices = find.byType(RadioListTile<String>);
        int deviceCount() => devices.evaluate().length;
        await _pumpUntil(tester, () => deviceCount() == 2);
        expect(deviceCount(), 2);
        for (final device in tester.widgetList<RadioListTile<String>>(devices)) {
          expect((device.subtitle as Text).data, device.value);
        }
        expect(tester.widget<FilledButton>(next).onPressed, isNull);
        expect(start, findsNothing);
        expect(
          find.widgetWithText(RadioListTile<String>, '自定义 EEG'),
          findsOneWidget,
        );
        await tester.tap(find.widgetWithText(RadioListTile<String>, simulator));
        await tester.pumpAndSettle();
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(devices, findsNothing);
        expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
        if (channelCount == 19) {
          tester.view.physicalSize = const Size(340, 640);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 1.5;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await tester.pump();
        }
        await tester.runAsync(() => tester.tap(start));
        await tester.pump();
        expect(
          find.byType(SnackBar),
          findsNothing,
          reason: tester
              .widgetList<Text>(
                find.descendant(
                  of: find.byType(SnackBar),
                  matching: find.byType(Text),
                ),
              )
              .map((text) => text.data)
              .join('\n'),
        );

        final waveform = tester.widget<WaveformCanvas>(
          find.byType(WaveformCanvas),
        );
        expect(waveform.numChannels, channelCount);
        expect(waveform.channelLabels, containsAll(selectedChannels));
        final block = await tester.runAsync(
          () => waveform.stream.first.timeout(const Duration(seconds: 5)),
        );
        expect(block?.numChannels, channelCount);
        expect(block?.sampleRateHz, greaterThan(0));
        if (channelCount == 1) expect(block?.sampleRateHz, 250);
        expect(block?.frameCount, greaterThan(0));
        await _pumpUntil(tester, () => find.text('正在采集').evaluate().isNotEmpty);
        expect(find.textContaining('Hz'), findsWidgets);
        expect(find.text('停止采集').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (channelCount == 19) {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
          await tester.pump();
        }

        await tester.tap(find.text('频谱'));
        await tester.pump();
        final spectrum = tester.state(find.byType(SpectrumCanvas));
        await tester.tap(find.text('信号'));
        await tester.pump();
        final signal = tester.state(find.byType(SignalCanvas));
        await tester.tap(find.text('频谱'));
        await tester.pump();
        expect(tester.state(find.byType(SpectrumCanvas)), same(spectrum));
        await tester.tap(find.text('信号'));
        await tester.pump();
        expect(tester.state(find.byType(SignalCanvas)), same(signal));

        await tester.tap(find.text('趋势'));
        await tester.pump();
        expect(find.text('模拟 EEG · 仅用于演示'), findsNothing);
        for (final channel in selectedChannels) {
          final chip = find.widgetWithText(FilterChip, '$channel · 位置待确认');
          await tester.ensureVisible(chip);
          await tester.tap(chip);
          await tester.pump();
          expect(tester.widget<FilterChip>(chip).selected, isTrue);
        }
        final startTrends = find.widgetWithText(FilledButton, '确认前额通道并开始');
        await tester.ensureVisible(startTrends);
        // Attach the native receiver in the real event loop while the simulator runs.
        await tester.runAsync(() => tester.tap(startTrends));
        await tester.pump();
        final monitor = tester
            .widget<FrontalTrendPanel>(find.byType(FrontalTrendPanel))
            .monitor!;
        expect(monitor.samples, same(waveform.stream));
        expect(monitor.error, isNull);
        expect(monitor.running, isTrue);
        expect(find.text('停止趋势监测'), findsOneWidget);
        // The eight calibration windows and plotted windows each need four seconds of live EEG.
        final trendClock = Stopwatch()..start();
        final rendered = <int>{};
        var sawCalibration = false;
        await _pumpUntil(tester, () {
          if (monitor.error != null) return true;
          final event = monitor.latest;
          if (event?.status == FrontalEegTrendStatus.calibrating &&
              event!.baselineWindows == 8) {
            expect(find.textContaining('8/8'), findsOneWidget);
            sawCalibration = true;
          }
          if (event?.status == FrontalEegTrendStatus.ready &&
              event!.validChannels == selectedChannels.length &&
              rendered.add(event.timestampUs)) {
            _expectRenderedTrends(event);
            if (channelCount == 19) {
              final timestamp = DateTime.fromMicrosecondsSinceEpoch(
                event.timestampUs,
                isUtc: true,
              );
              debugPrint(
                '$simulator ${timestamp.toIso8601String()} '
                'valid=${event.validChannels}/${selectedChannels.length} '
                'focus=${event.focus!.score} (${event.focus!.state.name}) '
                'fatigue=${event.fatigue!.score} (${event.fatigue!.state.name})',
              );
            }
          }
          return monitor.history.reversed
                  .take(readyWindows)
                  .where(
                    (event) =>
                        event.status == FrontalEegTrendStatus.ready &&
                        event.validChannels == selectedChannels.length &&
                        rendered.contains(event.timestampUs),
                  )
                  .length ==
              readyWindows;
        }, timeout: const Duration(seconds: 65));
        expect(monitor.error, isNull);
        final trends = monitor.latest;
        expect(
          trends?.status,
          FrontalEegTrendStatus.ready,
          reason:
              'Calibration progress: ${trends?.baselineWindows}/'
              '${trends?.baselineTarget}. Valid channels: ${trends?.validChannels}. Wall clock: ${trendClock.elapsed}. '
              'Events: ${monitor.history.map((event) => '${event.status.name}(${event.baselineWindows})@${event.timestampUs}').join(', ')}',
        );
        expect(sawCalibration, isTrue);
        final lastWindows = monitor.history.reversed
            .take(readyWindows)
            .toList();
        expect(lastWindows, hasLength(readyWindows));
        for (final event in lastWindows) {
          expect(event.status, FrontalEegTrendStatus.ready);
          expect(event.validChannels, selectedChannels.length);
          expect(event.baselineWindows, event.baselineTarget);
          expect(rendered, contains(event.timestampUs));
        }
        if (channelCount == 19) {
          final focusScores = lastWindows.map((event) => event.focus!.score);
          expect(
            focusScores.any((score) => (score - focusScores.first).abs() > 0.1),
            isTrue,
          );
        }
        for (final key in ['focusTrendChart', 'fatigueTrendChart']) {
          final chart = find.byKey(ValueKey(key));
          expect(chart, findsOneWidget);
          expect(
            chart,
            paints
              ..line()
              ..line(strokeWidth: 2),
          );
        }
        expect(find.text('停止趋势监测'), findsOneWidget);
        await tester.tap(find.text('波形'));
        await tester.pump();
        await tester.tap(find.text('趋势'));
        await tester.pump();
        expect(find.text('停止趋势监测'), findsOneWidget);

        await tester.tap(find.text('停止采集'));
        await tester.pump();
        expect(find.text('已停止'), findsOneWidget);
        expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
        await tester.tap(find.byTooltip('返回选择设备'));
        await tester.pumpAndSettle();
        expect(deviceCount(), 2);
        expect(
          tester
              .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
              .groupValue,
          isNotNull,
        );
        expect(find.text('趋势'), findsNothing);
        expect(find.text('停止趋势监测'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
      skip: !Platform.environment.containsKey('AXON_LIB_PATH'),
    );
  }

  testWidgets('waveform paints when data arrives', (tester) async {
    final controller = StreamController<SampleBlock>.broadcast();
    // 关闭 debug 横幅：MaterialApp 的 CheckedModeBanner 自带一个 CustomPaint，
    // 会让 find.byType(CustomPaint) 命中 2 个，干扰对画布的断言。
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: WaveformCanvas(stream: controller.stream, numChannels: 1),
      ),
    );
    controller.add(
      SampleBlock(
        startTimestamp: 0,
        sampleRateHz: 250,
        numChannels: 1,
        frameCount: 100,
        data: Float32List(100),
      ),
    );
    await tester.pump();
    expect(find.byType(CustomPaint), findsOneWidget);
    controller.close();
  });

  testWidgets('19 waveform axes remain readable in a short viewport', (
    tester,
  ) async {
    final controller = StreamController<SampleBlock>.broadcast();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 400,
            height: 240,
            child: WaveformCanvas(
              stream: controller.stream,
              numChannels: 19,
              channelUnits: List.filled(19, 'µV'),
            ),
          ),
        ),
      ),
    );
    controller.add(
      SampleBlock(
        startTimestamp: 0,
        sampleRateHz: 250,
        numChannels: 19,
        frameCount: 2,
        data: Float32List.fromList([
          ...List.filled(19, -7.0),
          ...List.filled(19, 7.0),
        ]),
      ),
    );
    await tester.pump();
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    expect(scroll.maxScrollExtent, greaterThan(0));
    final chart = find.descendant(
      of: find.byType(WaveformCanvas),
      matching: find.byType(CustomPaint),
    );
    // 首通道自动取 ±10 量程。56 像素行高内，上下刻度与零线相隔 20 像素。
    expect(
      chart,
      paints
        ..line(p1: const Offset(108, 30), p2: const Offset(384, 30))
        ..line(p1: const Offset(108, 50), p2: const Offset(108, 10))
        ..line(p1: const Offset(104, 50), p2: const Offset(108, 50))
        ..line(p1: const Offset(104, 30), p2: const Offset(108, 30))
        ..line(p1: const Offset(104, 10), p2: const Offset(108, 10)),
    );
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pump();
    expect(scroll.extentAfter, 0);
    await controller.close();
  });
}

void _expectRenderedTrends(FrontalEegTrendEvent event) {
  for (final (label, trend) in [('专注', event.focus), ('疲劳', event.fatigue)]) {
    expect(trend?.score, inInclusiveRange(0, 100));
    final stateText = switch (trend!.state) {
      FrontalEegTrendState.lower => '低于基线',
      FrontalEegTrendState.nearBaseline => '接近基线',
      FrontalEegTrendState.higher => '高于基线',
    };
    expect(
      find.text('$label  ${trend.score.round()} · $stateText'),
      findsOneWidget,
    );
  }
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() ready, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final clock = Stopwatch()..start();
  while (!ready() && clock.elapsed < timeout) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
}
