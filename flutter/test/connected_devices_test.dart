import 'dart:async';

import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_demo/app.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('only starts acquisition for the selected connected device', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1264, 681));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final axon = _DiscoveryHub();
    await tester.pumpWidget(
      MaterialApp(home: AxonDemoScreen(createAxon: () => axon)),
    );
    await tester.tap(find.text('力之真实数据'));
    await tester.pumpAndSettle();

    final startLabel = find.text('开始');
    FilledButton startButton() => tester.widget<FilledButton>(
      find.ancestor(
        of: startLabel,
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    final picker = find.byType(DropdownButton<String>);
    expect(find.text('暂无已连接设备'), findsOneWidget);
    expect(startButton().onPressed, isNull);

    final first = _device('AABB01');
    final second = _device('AABB02');
    axon.snapshots.add([first, second]);
    await tester.pumpAndSettle();
    expect(startButton().onPressed, isNull);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(find.text('Lychee BCI100 · AABB01'), findsWidgets);
    await tester.tap(find.text('Lychee BCI100 · AABB02').last);
    await tester.pumpAndSettle();
    expect(startButton().onPressed, isNotNull);

    await tester.tap(startLabel);
    await tester.pumpAndSettle();
    expect(axon.streamLookups, ['AABB02']);

    axon.snapshots.add([first]);
    await tester.pumpAndSettle();
    expect(find.text('选择已连接设备'), findsOneWidget);
    expect(startButton().onPressed, isNull);
  });
}

DeviceInfo _device(String serial) => DeviceInfo(
  serial: serial,
  name: 'Lychee BCI100',
  manufacturer: 'Lychee',
  firmwareVersion: '',
  hardwareVersion: '',
  supportsSignalConfig: false,
  supportsCommands: false,
);

class _DiscoveryHub extends Fake implements Axon {
  final snapshots = StreamController<List<DeviceInfo>>();
  final streamLookups = <String>[];

  @override
  void start() {}

  @override
  Stream<List<DeviceInfo>> watchDevices() => snapshots.stream;

  @override
  List<DeviceStreamInfo> deviceStreams(String serial) {
    streamLookups.add(serial);
    return const [];
  }

  @override
  void dispose() => unawaited(snapshots.close());
}
