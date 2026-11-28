import 'dart:io';

import 'package:axon_dart/axon.dart';
import 'package:flutter/material.dart';

enum _Operation { idle, scanning, provisioning }

typedef BleScan = Future<List<LycheeBlePeripheral>> Function();
typedef BleProvision =
    Future<void> Function(
      String address,
      String ssid,
      String password,
      String hostIpv4,
    );

class BleProvisioningDialog extends StatefulWidget {
  const BleProvisioningDialog({
    super.key,
    this.scan = LycheeBleProvisioning.scan,
    this.provision = _provision,
  });

  final BleScan scan;
  final BleProvision provision;

  static Future<void> _provision(
    String address,
    String ssid,
    String password,
    String hostIpv4,
  ) => LycheeBleProvisioning.provision(
    address: address,
    ssid: ssid,
    password: password,
    hostIpv4: hostIpv4,
  );

  @override
  State<BleProvisioningDialog> createState() => _BleProvisioningDialogState();
}

class _BleProvisioningDialogState extends State<BleProvisioningDialog> {
  final _form = GlobalKey<FormState>();
  final _ssid = TextEditingController();
  final _password = TextEditingController();
  final _host = TextEditingController();
  List<LycheeBlePeripheral> _devices = const [];
  String? _address;
  String? _notice;
  String? _error;
  _Operation _operation = _Operation.idle;

  bool get _busy => _operation != _Operation.idle;

  Future<void> _run(
    _Operation operation,
    Future<void> Function() action,
  ) async {
    if (_busy) return;
    setState(() {
      _operation = operation;
      _error = null;
      _notice = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        final message = error is AxonException
            ? error.message
            : error.toString();
        setState(() => _error = message);
      }
    } finally {
      if (mounted) setState(() => _operation = _Operation.idle);
    }
  }

  Future<void> _scan() => _run(_Operation.scanning, () async {
    setState(() {
      _devices = const [];
      _address = null;
    });
    final results = await widget.scan();
    if (!mounted) return;
    // Use the same advertised-name filter as the Axon Studio provisioning page.
    final lycheeName = RegExp('EEG|LIZ|BCI|BCR', caseSensitive: false);
    final devices = {
      for (final device in results)
        if (lycheeName.hasMatch(device.name)) device.address: device,
    }.values.toList()..sort((a, b) => a.name.compareTo(b.name));
    setState(() {
      _devices = devices;
      if (devices.isEmpty) _notice = '未发现设备。请确认蓝牙已开启，设备已进入配网模式，再重新扫描。';
    });
  });

  Future<void> _provision() async {
    final address = _address;
    if (address == null || !_form.currentState!.validate()) return;
    await _run(_Operation.provisioning, () async {
      await widget.provision(
        address,
        _ssid.text,
        _password.text,
        _host.text.trim(),
      );
      if (!mounted) return;
      _password.clear();
      setState(() => _notice = '设备已确认配网指令。等设备连上 Wi-Fi 后，选择“力之真实数据”开始采集。');
    });
  }

  String? _validateWifi(String? value) {
    if (value == null) return null;
    if (value.length > 32 ||
        value.codeUnits.any((unit) => unit == 0 || unit > 127)) {
      return '最多 32 个 ASCII 字符';
    }
    return null;
  }

  String? _validateHost(String? value) {
    final address = InternetAddress.tryParse(value?.trim() ?? '');
    if (address == null ||
        address.type != InternetAddressType.IPv4 ||
        address.isLoopback ||
        address.isMulticast ||
        address.address == '0.0.0.0' ||
        address.address == '255.255.255.255') {
      return '请输入电脑的局域网 IPv4 地址';
    }
    return null;
  }

  @override
  void dispose() {
    _ssid.dispose();
    _password.dispose();
    _host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = switch (_operation) {
      _Operation.scanning => '正在扫描附近的蓝牙设备…',
      _Operation.provisioning => '正在发送配置并等待设备应答…',
      _Operation.idle => _error ?? _notice,
    };
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('蓝牙配网'),
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('让设备进入配网模式，再扫描并选择设备。'),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _scan,
                    icon: const Icon(Icons.bluetooth_searching),
                    label: const Text('扫描设备'),
                  ),
                ),
                if (_devices.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 144),
                    child: SingleChildScrollView(
                      primary: false,
                      child: Column(
                        children: [
                          for (final device in _devices)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(device.name),
                              subtitle: Text(device.address),
                              trailing: _address == device.address
                                  ? const Icon(Icons.check)
                                  : null,
                              selected: _address == device.address,
                              enabled: !_busy,
                              onTap: _busy
                                  ? null
                                  : () => setState(() {
                                      _address = device.address;
                                      _error = null;
                                      _notice = null;
                                    }),
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _ssid,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Wi-Fi 名称 (SSID)',
                  ),
                  validator: (value) => (value?.trim().isEmpty ?? true)
                      ? '请输入 Wi-Fi 名称'
                      : _validateWifi(value),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _password,
                  enabled: !_busy,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(labelText: 'Wi-Fi 密码'),
                  validator: _validateWifi,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _host,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: '电脑的局域网 IPv4 地址',
                    hintText: '例如 192.168.1.42',
                  ),
                  validator: _validateHost,
                ),
                if (status != null) ...[
                  const SizedBox(height: 16),
                  if (_busy) const LinearProgressIndicator(),
                  if (_busy) const SizedBox(height: 8),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      status,
                      style: TextStyle(
                        color: _error == null
                            ? null
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: _address == null || _busy ? null : _provision,
            child: const Text('开始配网'),
          ),
        ],
      ),
    );
  }
}
