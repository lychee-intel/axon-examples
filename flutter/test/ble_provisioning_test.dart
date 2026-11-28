import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_demo/ble_provisioning.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('provisions the selected device and allows retry after failure', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BleProvisioningDialog(
            scan: () async => const [LycheeBlePeripheral('LIZ EEG', 'device')],
            provision: (address, ssid, password, hostIp) async {
              expect(
                (address, ssid, password, hostIp),
                ('device', 'SensorNet', 'wifi-pass', '192.168.1.42'),
              );
              if (++attempts == 1) throw StateError('设备未应答');
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('扫描设备'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('LIZ EEG'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    expect(
      tester.widget<EditableText>(find.byType(EditableText).at(1)).obscureText,
      isTrue,
    );
    await tester.enterText(fields.at(0), 'SensorNet');
    await tester.enterText(fields.at(1), 'wifi-pass');
    await tester.enterText(fields.at(2), '192.168.1.42');

    final submit = find.text('开始配网');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('设备未应答'), findsOneWidget);
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('设备已确认配网指令'), findsOneWidget);
    expect(attempts, 2);
  });
}
