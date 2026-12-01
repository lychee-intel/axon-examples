# flutter_demo

Flutter 桌面示例使用 `axon_dart` 显示实时 EEG 波形、频谱和频段功率。

应用启动后会发现已接入 Axon 的力之设备。Windows 上连接 BCS100 蓝牙真机时，点击“连接蓝牙设备”，从扫描结果中按广播名称和地址选择设备。收到设备数据后，在采集设备列表中选择 BCS100，再点击“开始”。BCS100 显示一个 `CH1` 通道。

点击“停止”结束本次采集，点击“断开蓝牙设备”释放蓝牙连接。连接失败或掉线时，界面会显示原因，可重新扫描并连接。BLE 采集需要下文重新构建的原生库。macOS 暂不支持此 BLE 连接方式。

没有真机时，点击“添加模拟器”，选择 BCS100（1 通道）或自定义 EEG（19 通道）。模拟器连接后会出现在同一设备列表中，并标记为“模拟”。

## 运行

1. 构建原生库：

   ```sh
   cargo build -p axon-ffi
   ```

2. 在 `axon-examples/flutter` 目录指定原生库路径并运行：

   Windows PowerShell

   ```powershell
   $env:AXON_LIB_PATH = (Resolve-Path ../../axon/target/debug/axon.dll).Path
   flutter run -d windows
   ```

   macOS

   ```sh
   flutter run -d macos --dart-define=AXON_LIB_PATH="$PWD/../../axon/target/debug/libaxon.dylib"
   ```

## 测试

```sh
flutter test
```

测试进程设置 `AXON_LIB_PATH` 后，`flutter test` 也会运行 BCS100 模拟器的设备选择与收样测试。
