import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_demo/app.dart';
import 'package:flutter_demo/waveform.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'select and collect from a BCS100 simulator',
    (tester) async {
      await tester.pumpWidget(const AxonDemoApp());
      await tester.pump();
      if (Platform.isWindows || Platform.isLinux) {
        expect(find.text('连接蓝牙设备'), findsOneWidget);
      }
      final start = find.ancestor(
        of: find.text('开始'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );
      expect(tester.widget<FilledButton>(start).onPressed, isNull);

      Future<void> addSimulator(String option) async {
        await tester.tap(find.text('添加模拟器'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(option));
        await tester.pumpAndSettle();
      }

      await addSimulator('自定义 EEG（19 通道）');
      await addSimulator('BCS100（1 通道）');

      final devices = find.byType(DropdownButton<String>);
      int deviceCount() =>
          tester.widget<DropdownButton<String>>(devices).items!.length;
      await _pumpUntil(tester, () => deviceCount() == 2);
      expect(deviceCount(), 2);
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      await tester.tap(devices);
      await tester.pumpAndSettle();
      expect(find.textContaining('模拟 · 自定义 EEG'), findsOneWidget);
      await tester.tap(find.textContaining('模拟 · BCS100').last);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
      await tester.runAsync(() async {
        tester.widget<FilledButton>(start).onPressed!();
      });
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
      expect(waveform.numChannels, 1);
      expect(waveform.channelLabels, ['CH1']);
      final block = await tester.runAsync(
        () => waveform.stream.first.timeout(const Duration(seconds: 5)),
      );
      expect(block?.numChannels, 1);
      expect(block?.sampleRateHz, 250);
      expect(block?.frameCount, greaterThan(0));

      await tester.tap(find.text('停止'));
      await tester.pump();
      expect(deviceCount(), 2);
      expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.environment.containsKey('AXON_LIB_PATH'),
  );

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
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 50 && !ready(); attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
}
