# FLSIPStartupGate

FLSIPStartupGate 是支持 iOS 15+ 的 Swift Package。它在应用冷启动时显示等待页，取得有效公网 IPv4 后开放业务界面，并持续监听地址变化。

## 接入

1. 在 Xcode 中选择 **File → Add Package Dependencies**，输入 `https://github.com/YFCasually/FLSIPStartupGate.git`。
2. 将依赖规则设为 **Up to Next Major Version**，起始版本填 `1.0.0`。
3. 将动态库产品 **FLSIPStartupGate** 添加到 App target。在 **General → Frameworks, Libraries, and Embedded Content** 中，确认该产品为 **Embed & Sign**。

Objective-C UIKit、Swift UIKit 和 SwiftUI 只需添加这个产品。SDK 加载时通过 Objective-C `+load` 交换 `UIWindow` 的 `makeKeyAndVisible` 和 `setHidden:`，应用启动通知触发查询。宿主入口、AppDelegate、SceneDelegate 和 SwiftUI `App` 保持原样，无需导入模块或调用初始化方法。

SDK 在每个前台应用窗口场景显示等待窗口，未采用 Scene 的 UIKit 应用也支持。等待窗口接管显示、触摸和无障碍焦点，首次成功后将焦点还给宿主。宿主的页面创建、初始化代码和同步启动回调可照常执行。Release 链接时需保留 SDK 的动态库依赖，宿主的 `-dead_strip_dylibs` 可移除没有符号引用的动态库。

## 查询和监听

- 优先使用 ipify，失败时回退到 AWS Check IP。两路都校验公网 IPv4，拒绝 IPv6、私网和保留地址。VPN、代理和 NAT 会影响探测服务观察到的出口地址。
- 离线时显示等待联网，网络恢复后自动查询。服务查询失败时可以点「重试」。所有窗口共用一次启动查询。
- `NWPathMonitor` 检测网络路径更新，默认 30 秒轮询补充同一路径上的出口地址变化。进入后台暂停监听，返回前台重新查询。同一进程首次成功后始终开放业务界面。

### 可选上报

默认上报回调留空。有业务上报服务时，在 Swift 文件中写入 `import FLSIPStartupGate`，并在主线程通过 `IPStartupGate.shared.registerReporter` 注册一次。异步回调接收首次获取和后续变化的 IPv4，在服务确认成功时返回，失败时抛出错误。首次查询成功即可开放界面。上报失败时保留业务界面，下一次成功查询时重试待上报的最新地址。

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
