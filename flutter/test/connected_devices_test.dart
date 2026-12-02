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
    final next = find.widgetWithText(FilledButton, '进入数据采集');
    Finder deviceRow(String serial) => find.byWidgetPredicate(
      (widget) => widget is RadioListTile<String> && widget.value == serial,
    );
    expect(find.text('暂无可选设备'), findsOneWidget);
    expect(tester.widget<FilledButton>(next).onPressed, isNull);

    final first = _device('AABB01');
    final second = _device('AABB02');
    axon.snapshots.add([first, second]);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    expect(deviceRow('AABB01'), findsOneWidget);
    await tester.tap(deviceRow('AABB02'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(next).onPressed, isNotNull);

    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(axon.streamLookups, isEmpty);
    await tester.tap(find.text('开始采集'));
    await tester.pumpAndSettle();
    expect(axon.streamLookups, ['AABB02']);

    axon.snapshots.add([first]);
    await tester.pumpAndSettle();
    expect(find.text('选择采集设备'), findsOneWidget);
    expect(deviceRow('AABB02'), findsNothing);
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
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
