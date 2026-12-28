# FLSIPStartupGate

FLSIPStartupGate 是支持 iOS 15+ 的 Swift Package。它在应用冷启动时显示等待页，完成公网 IPv4 启动检查后等待 3 秒，再开放业务界面，并持续监听地址变化。

## 接入

1. 在 Xcode 中选择 **File → Add Package Dependencies**，输入 `https://github.com/YFCasually/FLSIPStartupGate.git`。
2. 将依赖规则设为 **Up to Next Major Version**，起始版本填 `1.0.0`。
3. 将动态库产品 **FLSIPStartupGate** 添加到 App target。在 **General → Frameworks, Libraries, and Embedded Content** 中，确认该产品为 **Embed & Sign**。

Objective-C UIKit、Swift UIKit 和 SwiftUI 只需添加这个产品。SDK 加载时通过 Objective-C `+load` 交换 `UIWindow` 的 `makeKeyAndVisible` 和 `setHidden:`，应用启动通知触发查询。宿主入口、AppDelegate、SceneDelegate 和 SwiftUI `App` 保持原样，无需导入模块或调用初始化方法。

SDK 在每个前台应用窗口场景显示等待窗口，未采用 Scene 的 UIKit 应用也支持。等待窗口接管显示、触摸和无障碍焦点，启动等待结束后将焦点还给宿主。宿主的页面创建、初始化代码和同步启动回调可照常执行。Release 链接时需保留 SDK 的动态库依赖，宿主的 `-dead_strip_dylibs` 可移除没有符号引用的动态库。

### 仅在 Debug 中接入静态 XCFramework

脚本和静态 XCFramework 都在 [StaticSDKInstaller](StaticSDKInstaller) 目录下。从仓库根目录运行以下命令。脚本需要 Ruby 和 `xcodeproj` gem。

```sh
./StaticSDKInstaller/install-static-xcframework.rb
```

输入宿主项目目录或 `.xcodeproj` 路径，再按编号选择工程和 iOS App target。选择后，脚本把包复制到 `.xcodeproj` 同级的 `Vendor` 目录，在该 target 的 Debug 配置中按 SDK 选取真机或模拟器切片，并保留安装启动 Hook 所需的静态代码。Release 及其他配置无需处理 SDK，也无需在导出 IPA 后再删除文件。归档时将 scheme 的 Archive 配置设为 Release，包括工作区级 scheme。

更新时，用新版静态包同目录中的部署脚本再次选择同一个工程和 target。脚本识别已部署的 Debug 链接配置，原位替换 `Vendor/FLSIPStartupGate.xcframework`。同一个 `Vendor` 目录下的已接入 target 共用这份静态包。

自动化调用可同时传入 `--project /path/MyApp.xcodeproj --target MyApp` 跳过选择。

从 SPM 或手动链接迁移时，先移除同一 App target 现有的 FLSIPStartupGate 依赖和相关链接设置，包括外部 `.xcconfig` 中的配置。

### 一键移除静态 XCFramework

```sh
./StaticSDKInstaller/remove-static-xcframework.rb
```

输入宿主路径，再按编号选择工程和 App target。脚本移除该 target 的 Debug 静态链接配置，保留通用 Swift 库搜索路径。若扫描到其他工程、target 或 `.xcconfig` 仍引用 SDK，脚本会保留 `Vendor` 中的静态包。项目目录外的工程也共用该包时，运行命令时加上 `--keep-files`。可同时传入 `--project` 和 `--target` 跳过选择。

## 查询和监听

- 优先使用 ipify，失败时回退到 AWS Check IP。两路都校验公网 IPv4，拒绝 IPv6、私网和保留地址。VPN、代理和 NAT 会影响探测服务观察到的出口地址。
- 离线时显示等待联网，网络恢复后自动查询。服务查询失败时可以点「重试」。所有窗口共用一次启动查询。
- `NWPathMonitor` 检测网络路径更新，默认 30 秒轮询补充同一路径上的出口地址变化。进入后台暂停监听，返回前台重新查询。同一进程首次成功后始终开放业务界面。

### IPv4 悬浮窗

SDK 随宿主启动后，会自动在每个前台 App 窗口的右下角显示「IP」按钮。它随宿主窗口层级更新，按钮和面板外的触摸交给宿主。点击可查看最近成功获取的公网 IPv4、查询时间以及查询和上报状态。

「重新获取并上报」会先查询公网 IPv4，再将结果交给已注册的上报回调，即使地址未变化也会重新上报。未配置回调时，仍可重新查询，面板会显示「未配置上报回调」。悬浮窗在 App 内显示，使用一键安装脚本时随静态库在 Debug 中启用。

### 可选上报

默认上报回调留空。有业务上报服务时，在 Swift 文件中写入 `import FLSIPStartupGate`，并在主线程通过 `IPStartupGate.shared.registerReporter` 注册一次。异步回调接收首次获取和后续变化的 IPv4，在服务确认成功时返回，失败时抛出错误。已注册回调时，从首次上报成功开始计时，3 秒后开放业务界面。回调留空时，从首次获取到有效公网 IPv4 开始计时。启动期间上报失败会保留等待页，可手动重试。业务界面开放后，上报失败时保持界面可用，下一次成功查询时重试待上报的最新地址。

业务代码也可以读取 `IPStartupGate.shared.monitor.address`，或订阅 `$lastChange` 获取地址变化记录。

## 运行示例

用 Xcode 16 或更新版本打开 `FLSIPStartupGate.xcodeproj`，选择以下任一 scheme。真机运行时，在 Xcode 中为对应 target 选择签名团队和可用的 Bundle Identifier。

| Scheme | 宿主入口 |
| --- | --- |
| `FLSIPStartupGate` | [SwiftUI App](Demo/FLSIPStartupGateApp.swift) |
| `FLSIPStartupGateSwiftUIKit` | [Swift UIKit SceneDelegate](Examples/SwiftUIKit/SceneDelegate.swift) |
| `FLSIPStartupGateObjectiveCUIKit` | [Objective-C UIKit SceneDelegate](Examples/ObjectiveCUIKit/SceneDelegate.m) |

三个示例的宿主代码均无需引用 SDK 符号。将示例切到 Release 构建后，可检查 App 包内的 `Frameworks/FLSIPStartupGate.framework` 和 App 可执行文件中的动态库依赖。

在 macOS 14 或更新版本运行 `swift test`，验证主备接口、IPv4 校验、轮询、网络恢复、首次放行、回前台和上报重试。

## 许可

本项目采用 [MIT License](LICENSE)。通过 HTTPS 连接 [ipify](https://www.ipify.org/) 和 [AWS Check IP](https://checkip.amazonaws.com/) 时，服务可看到请求的来源地址。应用在内存中保留最近观测记录。
