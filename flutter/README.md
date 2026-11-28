# Flutter EEG 示例

桌面波形、频谱和信号分析，使用 0.10.3 绑定和匹配的原生 ABI 0.10.x。
Flutter SDK 有两种交付方式：访问自建 Pub 仓库，或使用 SDK 压缩包。
本仓库默认的相邻源码依赖用于 SDK 联调，见后文的源码开发说明。

默认创建 Lychee BCI100 厂商模拟器（3 通道、250 Hz）。使用真实设备时，切换到「力之真实数据」，从实时更新的列表中按名称和序列号选择设备，再点击「开始」。
流、采样率、通道数和标签从设备描述读取。此示例选择均匀采样 EEG，
Motion 等不规则流不适用于这里的滤波和波形时间轴。
频谱消息每条只包含一个通道，画布按 `channelIndex` 选择显示通道。
停止只释放订阅、pipeline、设备 Session 和模拟器，设备发现持续到窗口关闭。

## 蓝牙配网（Windows）

1. 开启电脑蓝牙，让 Lychee 设备进入配网模式。在示例工具栏点击“蓝牙配网”，扫描并选择设备。
2. 填写设备要连接的 Wi-Fi 名称、密码和接收数据的电脑局域网 IPv4 地址。Wi-Fi 名称和密码最多各 32 个 ASCII 字符。电脑需能通过该网络接收设备数据，示例使用默认 TCP 控制端口 `31200` 和 UDP 数据端口 `31300`。
3. 点击“开始配网”并等待设备应答。设备接入 Wi-Fi 后，在主界面切换到「力之真实数据」，从已连接设备列表中选中它，再点击「开始」。

配网入口在停止采集时可用。当前 Flutter 入口支持 Windows，使用源码绑定和重新构建的原生库。现有已发布的 SDK 包不包含配网入口。

如果提示 DLL 缺少 `axon_lychee_ble_scan_json` 或 `axon_lychee_ble_provision`，请用下方的源码开发命令构建并指定 Debug DLL，再完整重启应用。未指定 `AXON_LIB_PATH` 时，示例会优先查找可执行文件旁的 DLL，其次查找 `outputs/native/windows/release/axon.dll`，最后查找 Debug DLL。直接启动时请更新实际加载的那一份。

## 注意力分数视图（本轮预览）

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
不包含这些新增接口，需重新发布后才能使用。
源码开发时执行
`pwsh ../../axon/scripts/build-native.ps1 -Profile debug`，并确保没有旧 SDK 的
`pubspec_overrides.yaml` 覆盖源码绑定；`AXON_LIB_PATH` 指向此次构建的动态库。
绑定与原生库必须同时更新，缺少通知接口的旧原生库无法运行当前示例。

本轮只提供 Flutter 预览，Python 和 C# 示例将在效果确认后同步。
预览正常分数曲线可选择“EEG 分数模拟器”（SDK 自定义模拟器，3 通道、250 Hz）。
原有 BCI100 协议模拟器保留；其当前信号会触发评分的幅值伪迹判定，可能持续
显示伪迹保持状态。评分规则和真实设备输入均未作缩放或替换。

## 选择接入方式

| 方式 | Dart 绑定来源 | 原生库来源 |
| --- | --- | --- |
| 自建 Pub 仓库 | 从 Gitea 的 LycheePublic 拉取 `axon_dart 0.10.3` | 包内自带 Windows x64 Release 原生库，Flutter 自动部署 |
| SDK 压缩包 | 解压后通过 `path` 引用 `axon_dart/` | 同一 ZIP 内的 `native/<rid>/` |

两种方式均无需检出 Axon 源码或安装 Rust。一体化 Pub 包目前仅支持 Windows x64，其他桌面平台使用 SDK ZIP。下面两种依赖配置选择一种，不要同时创建。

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

然后在 `flutter/` 执行以下命令即可，无需单独准备 DLL；`Axon()` 自动加载构建输出中的运行库。如之前设置了 `AXON_LIB_PATH`，先移除旧值，避免覆盖包内运行库：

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
