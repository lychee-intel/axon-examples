# Flutter EEG 示例

Flutter 示例使用 `axon_dart` 显示实时 EEG 波形、频谱和频段功率，也可以用前额 EEG 观察本次活动中的专注与疲劳相关趋势。

应用启动后会发现已接入 Axon 的力之设备。在 Windows 和 Android 上连接 BCS100 蓝牙真机时，点击“连接蓝牙设备”，从扫描结果中按广播名称和地址选择设备。收到设备数据后，在采集设备列表中选择 BCS100，点击“进入数据采集”，再点击“开始采集”。收到第一批 EEG 数据后，状态会从“等待 EEG 数据”变为“正在采集”。BCS100 显示一个 `CH1` 通道。

点击“停止采集”结束本次采集，返回设备选择页后点击“断开蓝牙设备”释放蓝牙连接。连接失败或掉线时，界面会显示原因，可重新扫描并连接。BLE 采集需要下文重新构建的原生库。macOS 暂不支持此 BLE 连接方式。

没有真机时，点击“使用模拟器”，选择 BCS100（1 通道）、自定义 EEG（19 通道）、Lychee BCI100（3 通道）或 EEG 分数模拟器（3 通道）。连接后可在同一设备列表中按名称和序列号选择。

BCS100 模拟器生成 250 Hz 单通道前额 EEG。波形包含缓慢漂移、背景噪声、轻微的 50 Hz 工频干扰，以及间隔和幅度变化的模拟眨眼。启动约 40 秒后，θ 和 β 频段的强度会交替增强，用于观察趋势页的变化。

自定义 EEG 模拟器生成 250 Hz、19 通道的 EEG。各通道共享部分节律，同时有各自的振幅、相位和噪声。模拟眨眼会同时出现在多个通道，幅度因通道而异。

要演示趋势出分，可选择 BCS100 模拟器并开始采集，在“趋势”页勾选 `CH1`，点击“确认前额通道并开始”。从这一步起连续采集约 36 秒可看到第一组分数。模拟波形由 Axon 原生库生成。更新已有示例时，请退出旧进程，按下文步骤构建并加载当前原生库后再启动。

示例从设备描述读取流、采样率、通道数和标签，并选择可用的均匀采样 EEG 流。频谱页按通道显示。停止采集后，模拟器和设备发现仍保持运行，便于再次开始采集。

## 蓝牙配网（Windows）

1. 开启电脑蓝牙，让 Lychee 设备进入配网模式。在设备选择页工具栏点击“蓝牙配网”，扫描并选择设备。
2. 填写设备要连接的 Wi-Fi 名称、密码和接收数据的电脑局域网 IPv4 地址。Wi-Fi 名称和密码最多各 32 个 ASCII 字符。电脑需能通过该网络接收设备数据，示例使用默认 TCP 控制端口 `31200` 和 UDP 数据端口 `31300`。
3. 点击“开始配网”并等待设备应答。设备接入 Wi-Fi 后，从设备列表中选中它，再点击「进入数据采集」和「开始采集」。

停止采集后可返回设备选择页进行配网。当前 Flutter 入口支持 Windows，使用源码绑定和重新构建的原生库。现有已发布的 SDK 包不包含配网入口。

如果提示 DLL 缺少 `axon_lychee_ble_scan_json` 或 `axon_lychee_ble_provision`，请用下方的源码开发命令构建并指定 Debug DLL，再完整重启应用。未指定 `AXON_LIB_PATH` 时，示例会优先查找可执行文件旁的 DLL，其次查找 `outputs/native/windows/release/axon.dll`，最后查找 Debug DLL。直接启动时请更新实际加载的那一份。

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

## 注意力分数视图

选择“注意力分数”可查看当前分数与趋势曲线：纵轴固定为 0–100，横轴为
相对时间，保留最近 200 个结果。鼠标移到曲线上可查看对应分数与时间。
每个完整的 2 秒窗口更新一次；开始时显示等待状态，伪迹保持点以橙色标记。
伪迹窗口尚未产生有效分数时不会把初始零值显示为有效读数。

注意力由 SDK 的 `AttentionScore` 计算，汇总全部 EEG 通道，使用独立的
未滤波处理分支；通道选择和波形滤波设置不影响它。切换视图继续收集历史，
停止后保留本轮曲线；再次开始或更换数据源时清空。断开、恢复或计算错误会
清除失效的读数并显示状态。该分数与“信号”页已有的 Focus/Calm/SQI 指标不同。

注意力事件通过 `attentionScoreStream.listen(...)` 接收，由原生队列唤醒，
不使用定时 poll；停止时取消监听并释放评分分支。

设备列表通过 `watchDevices()` 更新，订阅生命周期通过 `diagnostics` 接收；
两者均由原生通知驱动。当前源码同时包含异步 AXF 与类型化状态等不兼容 API 改造。
当前示例需要配套的新版源码绑定和重建后的原生库；此前发布的 0.10.3 Pub 包
不包含这些新增接口，运行当前示例请使用下文的相邻源码构建方式。
源码开发时执行
`pwsh ../../axon/scripts/build-native.ps1 -Profile debug`，并确保没有旧 SDK 的
`pubspec_overrides.yaml` 覆盖源码绑定；`AXON_LIB_PATH` 指向此次构建的动态库。
绑定与原生库必须同时更新，缺少通知接口的旧原生库无法运行当前示例。

预览正常分数曲线可选择“EEG 分数模拟器”（SDK 自定义模拟器，3 通道、250 Hz）。
原有 BCI100 协议模拟器保留；其当前信号会触发评分的幅值伪迹判定，可能持续
显示伪迹保持状态。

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

## 选择接入方式

| 方式 | Dart 绑定来源 | 原生库来源 |
| --- | --- | --- |
| 自建 Pub 仓库 | 从 Gitea 的 LycheePublic 拉取 `axon_dart 0.10.3` | 包内自带 Windows x64 Release 原生库，Flutter 自动部署 |
| SDK 压缩包 | 解压后通过 `path` 引用 `axon_dart/` | 同一 ZIP 内的 `native/<rid>/` |

以下两种方式用于接入已发布 SDK。运行当前示例需要包含前额趋势、BLE 和原生事件通知接口的配套版本。此前发布的 0.10.3 包可用于已有 SDK 应用。一体化 Pub 包目前仅支持 Windows x64，其他桌面平台使用 SDK ZIP。下面两种依赖配置选择一种，不要同时创建。

## 方式一：访问自建 Pub 仓库

当前自建（私有部署）Pub 仓库地址：

```text
http://192.168.1.250:30000/api/packages/LycheePublic/pub/
```

这里“私有”指自建包仓库；`LycheePublic` 中的包允许匿名读取，不需要 Token。若其他仓库要求认证，需要使用 HTTPS 并通过 `dart pub token add <仓库地址>` 配置凭据；Dart 不支持向此类内网 HTTP 地址配置认证。不要把 Token 写入 YAML 或 URL。

独立 Flutter 项目的 `pubspec.yaml` 可以声明：

```yaml
dependencies:
  axon_dart:
    hosted: http://192.168.1.250:30000/api/packages/LycheePublic/pub/
    version: 0.10.3
```

在本示例仓库中，创建 `flutter/pubspec_overrides.yaml` 覆盖默认源码依赖：

```yaml
dependency_overrides:
  axon_dart:
    hosted: http://192.168.1.250:30000/api/packages/LycheePublic/pub/
    version: 0.10.3
```

接入兼容 SDK 的应用时，用以下命令启动，无需单独准备 DLL；`Axon()` 自动加载构建输出中的运行库。如之前设置了 `AXON_LIB_PATH`，先移除旧值，避免覆盖包内运行库：

```powershell
flutter pub get
Remove-Item Env:AXON_LIB_PATH -ErrorAction SilentlyContinue
flutter run -d windows
```

执行 `flutter build windows --release` 后，DLL 和 LSL 许可证自动放入应用目录，分发整个 `build/windows/x64/runner/Release/`。原生 ABI 为 0.10.0，Dart 发布包补丁号为 0.10.3。Gitea 的 `latest` 字段可能仍返回旧版本，需显式指定 0.10.3；当前 `archive_url` 使用可访问的 `192.168.1.250:30000` 地址。

## 方式二：使用 SDK 压缩包

从 SDK 提供方获取与系统、CPU 架构匹配的 `axon-flutter-sdk-<version>-<rid>-release.zip`。包同时包含 Dart 绑定、原生库、LSL 许可证和 `sdk.json`；保持整包版本一致。只需 Flutter/Dart 环境，无需 Rust 工具链。

在 axon-examples 根目录解压，将 ZIP 中的顶层目录重命名为 `axon-sdk` 并放入 `vendor/`：

```text
axon-examples/
├─ vendor/axon-sdk/
│  ├─ axon_dart/pubspec.yaml
│  ├─ axon_dart/lib/
│  ├─ native/win-x64/axon.dll
│  ├─ native/win-x64/lsl.dll
│  └─ native/win-x64/LSL-*.txt
└─ flutter/
   ├─ pubspec.yaml
   └─ pubspec_overrides.yaml
```

创建 `flutter/pubspec_overrides.yaml`，覆盖本仓库默认的相邻源码依赖：

```yaml
dependency_overrides:
  axon_dart:
    path: ../vendor/axon-sdk/axon_dart
```

在 `flutter/` 目录执行（Windows x64）：

```powershell
flutter pub get
$env:AXON_LIB_PATH = (Resolve-Path ../vendor/axon-sdk/native/win-x64/axon.dll).Path
flutter run -d windows
```

`vendor/` 和覆盖文件已被 Git 忽略，不提交本机 SDK。`pub get` 会更新锁文件中的本地路径；仅为本机切换包来源时不要提交该路径变化。恢复源码模式时移除覆盖文件，再执行 `flutter pub get`。包版本应与本仓库支持的 ABI 一致，不能只替换 Dart 文件或 DLL。

Linux 对应 `native/linux-x64/libaxon.so`（ARM64 替换 RID）；macOS 对应 `native/osx-arm64/libaxon.dylib` 或 `osx-x64`，沙盒应用仍需下文的嵌入与签名。

## SDK ZIP / 源码模式的应用部署

SDK ZIP / 源码模式不会自动部署运行库（0.10.3 Windows 一体化 Pub 包会自动部署）。Windows 执行 `flutter build windows --release` 后，将 `native/win-x64/` 的运行库和许可证一起复制到 `build/windows/x64/runner/Release/`，分发整个应用目录。新版绑定的 `Axon()` 自动从 exe 旁加载 Windows DLL。

当前示例的 `Axon()` 使用 `AXON_LIB_PATH` 加载；打包独立应用时，可改成相对可执行文件加载，避免依赖开发机绝对路径：

```dart
import 'dart:ffi';
import 'dart:io';
import 'package:axon_dart/axon.dart';

final directory = File(Platform.resolvedExecutable).parent.path;
final axon = Axon(
  library: DynamicLibrary.open(
    '$directory${Platform.pathSeparator}axon.dll',
  ),
);
```

Linux 使用 `libaxon.so`，同样保留 liblsl 及其版本别名；macOS 采用下文的 Frameworks 布局。原生库不放入 Flutter assets，也不要将开发机的 `AXON_LIB_PATH` 通过 `--dart-define` 固化进分发应用。

## 相邻源码开发（Windows）

在本目录执行，需安装 Flutter、Rust、Python 和 PowerShell（`pwsh`）：

```powershell
pwsh ../../axon/scripts/build-native.ps1 -Profile debug
flutter pub get
$env:AXON_LIB_PATH = (Resolve-Path ../../axon/outputs/native/windows/debug/axon.dll).Path
flutter run -d windows
```

Release 使用 `-Profile release` 和对应的 `outputs/native/windows/release/axon.dll`。
部署时保留原生包中的 `axon.dll`、`lsl.dll` 和 `LSL-*.txt`，并让
`AXON_LIB_PATH` 指向完整路径；也可使用 `--dart-define=AXON_LIB_PATH=...`。

## macOS

用同一脚本构建 macOS 原生包，产物在 `outputs/native/macos/<profile>/`。
将 `libaxon.dylib`、`liblsl.dylib` 和许可证嵌入应用的 `Contents/Frameworks`，
在 Xcode 中为动态库启用 Copy Files / Code Sign On Copy；绑定会从该位置加载。
沙盒应用需要签名并嵌入运行库，指向相邻仓库的路径不能替代此步骤。
原生构建和应用架构须一致。

## 检查

```sh
flutter analyze
flutter test
flutter build windows --debug
```

独立文件、录制、健康状态、离线 EEG PSD 和频带峰值的 SDK 示例见
[Dart 接口参考](../docs/api/dart.md)。

为测试进程设置 AXON_LIB_PATH 后，flutter test 还会启动 BCS100 和自定义 EEG 原生模拟器，验证单通道和三通道校准、连续出分及趋势曲线。
