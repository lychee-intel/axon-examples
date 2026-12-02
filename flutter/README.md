# flutter_demo

Flutter 示例使用 `axon_dart` 显示实时 EEG 波形、频谱和频段功率，也可以用前额 EEG 观察本次活动中的专注与疲劳相关趋势。

应用启动后会发现已接入 Axon 的力之设备。在 Windows 和 Android 上连接 BCS100 蓝牙真机时，点击“连接蓝牙设备”，从扫描结果中按广播名称和地址选择设备。收到设备数据后，在采集设备列表中选择 BCS100，点击“进入数据采集”，再点击“开始采集”。收到第一批 EEG 数据后，状态会从“等待 EEG 数据”变为“正在采集”。BCS100 显示一个 `CH1` 通道。

点击“停止采集”结束本次采集，返回设备选择页后点击“断开蓝牙设备”释放蓝牙连接。连接失败或掉线时，界面会显示原因，可重新扫描并连接。BLE 采集需要下文重新构建的原生库。macOS 暂不支持此 BLE 连接方式。

没有真机时，点击“使用模拟器”，选择 BCS100（1 通道）或自定义 EEG（19 通道）。连接后可在同一设备列表中按名称和序列号选择。

BCS100 模拟器生成 250 Hz 单通道前额 EEG。波形包含缓慢漂移、背景噪声、轻微的 50 Hz 工频干扰，以及间隔和幅度变化的模拟眨眼。启动约 40 秒后，θ 和 β 频段的强度会交替增强，用于观察趋势页的变化。

自定义 EEG 模拟器生成 250 Hz、19 通道的 EEG。各通道共享部分节律，同时有各自的振幅、相位和噪声。模拟眨眼会同时出现在多个通道，幅度因通道而异。

要演示趋势出分，可选择 BCS100 模拟器并开始采集，在“趋势”页勾选 `CH1`，点击“确认前额通道并开始”。从这一步起连续采集约 36 秒可看到第一组分数。模拟波形由 Axon 原生库生成。更新已有示例时，请退出旧进程，按下文步骤构建并加载当前原生库后再启动。

## BCS100 蓝牙原始包日志

排查 CH1 恒定或满量程时，在 PowerShell 中启动启用了原始包日志的示例。以下命令在 `axon-examples/flutter` 目录运行：

```powershell
$env:AXON_BCS100_BLE_RAW_LOG = '1'
$env:AXON_LIB_PATH = (Resolve-Path ../../axon/outputs/native/windows/release/axon.dll).Path
flutter run -d windows
```

连接 BCS100 真机并采集几秒后，在另一个 PowerShell 窗口查看最近的 EEG 包：

```powershell
Select-String -LiteralPath "$env:TEMP\axon-bcs100-ble.log" -SimpleMatch 'BCS100 BLE EEG raw' | Select-Object -Last 5
```

示例会将 SDK 日志追加到此文件。每个包内每两个 CH1 字节对应一个解码值，顺序一致。若连续多包都是 `7F FF`，且对应值均为 `3276.7` µV，则收到的 CH1 字段已经是正满码。保留同一行的包序号与 `detach_mask` 以便对照。结束采集后退出示例，在启动它的终端执行 `Remove-Item Env:AXON_BCS100_BLE_RAW_LOG`，下次启动即恢复默认设置。

## 前额 EEG 趋势

1. 开始采集后，进入趋势页，按实际佩戴位置选择 **1 或 3 个前额通道**。例如，BCS100 的 `CH1` 仅表示设备通道编号，需确认电极确实位于前额。模拟器可用于熟悉界面。
2. 让孩子睁眼安静坐好，保持与后续活动相同的佩戴方式，建立本次个人基线。校准需要 8 个合格的 4 秒窗口，最快 32 秒。校准时所选通道都须合格。校准完成后，下一个可计算的窗口会显示第一组分数。出现信号质量提示时，检查电极接触并减少大幅动作。
3. 在活动中观察两项 0–100 趋势分。专注相关分反映 β 功率相对于 θ 与 α 功率之和的变化，疲劳相关分反映 θ 在 θ、α、β 总功率中占比的变化。50 对应各自的个人基线，40–60 表示接近基线，区间外分别表示偏低或偏高。使用当前原生库时，质量不足的窗口只要仍可计算，就会继续更新分数和曲线，并提示当前分数仅供参考。

**家长怎样看提示？** 页面按 SDK 对一段时间内合格窗口的判读，显示「走神倾向」「接近基线」或「专注」。数据还不足以确认专注趋势时，页面显示「评估中」。SDK 有相应依据时，页面还会显示「积极回升」或「疲劳倾向」。曲线及分数反映单个窗口的频谱变化，可能先于状态提示发生变化。请结合孩子当时的活动与实际表现一起观察。旧版原生库若只提供原始趋势分，页面仍可显示分数和曲线。

**什么时候没有当前分数？** 校准期间、采样中断、连续 5 秒没有收到新的 EEG 数据，或当前窗口无可计算的通道时，页面暂停显示当前分数。当前窗口质量不足或近期信号频繁受扰时，点状态标签旁的警告图标可查看合格通道数、实测值和合格阈值等详情。

这些分数是频谱变化的实验性指标，尚未经儿童行为标注验证。请结合当时的任务与实际表现解读，仅用于观察同一儿童在本次活动中的变化。年龄和睁闭眼状态都会影响儿童前额 EEG。[儿童单通道前额 EEG 研究](https://pubmed.ncbi.nlm.nih.gov/32735462/)

## Android 运行

支持 Android 7.0（API 24）及以上的 arm64 真机和 x86_64 模拟器。安装 Flutter、Android SDK / NDK、PowerShell 7 和仓库要求的 Rust 工具链。将 `axon` 与 `axon-examples` 放在同一个父目录下，然后在 `axon-examples/flutter` 运行以下命令。

```sh
rustup target add aarch64-linux-android x86_64-linux-android
cargo install cargo-ndk --version 4.1.2 --locked
pwsh -File ./build-android-native.ps1
flutter devices
flutter run -d <Android 设备 ID>
```

脚本构建两种架构的 `libaxon.so`，并从 Cargo 锁定的 btleplug 版本准备匹配的 Java 源码。Gradle 将这些产物打进 APK，应用自动加载原生库。更新 Axon 源码或执行 `flutter clean` 后重新运行脚本。要生成 APK，执行 `flutter build apk --target-platform android-arm64,android-x64`。

连接 BCS100 时先打开系统蓝牙。Android 12 及以上首次扫描时允许“附近设备”权限。Android 7–11 需要允许位置权限并打开系统定位。Android 模拟器上可使用示例内的“使用模拟器”验证 EEG 采集流程。

## 桌面运行

1. 在相邻的 `axon` 仓库根目录构建当前源码对应的原生库。前额趋势功能需要本次新增的原生算法接口。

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

测试进程设置 `AXON_LIB_PATH` 后，`flutter test` 还会通过原生库启动 BCS100 和自定义 EEG 模拟器，在趋势页验证单通道和三通道校准、连续出分及曲线显示。
