import 'dart:io';

import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';

import 'app.dart';

void main() {
  if (Platform.environment['AXON_BCS100_BLE_RAW_LOG'] == '1') {
    final logFile = File.fromUri(
      Directory.systemTemp.uri.resolve('axon-bcs100-ble.log'),
    );
    Axon.logInit(LogLevel.trace, logPath: logFile.path);
  }
  runApp(const AxonDemoApp());
}
