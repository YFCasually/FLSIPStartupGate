# IPMonitoring

用 **ipify + iOS 原生 `NWPathMonitor`** 查询和监测公网 IP。仓库包含可集成的 Swift Package 和一个 SwiftUI 示例，无第三方 Swift 依赖，也无需 API Key。

## 运行示例

使用 Xcode 16 或更新版本打开 `IPMonitoring.xcodeproj`，选中 `IPMonitoring` scheme，在 iOS 17 或更新版本的模拟器或真机运行。真机运行时，在 Xcode 里选择自己的签名团队。示例显示最近一次成功查到的地址、查询状态和最近一次 IP 变化。

## 监测机制

- App 启动或回到前台后，`NWPathMonitor` 提供初始路径，随后在网络路径更新时触发查询。连续路径事件合并到 350 毫秒后的查询。
- 每次查询完成后，默认等待 30 秒再次查询，覆盖路由器或运营商更换出口地址但 iOS 路径保持不变的情况。用户也可手动查询。
- 请求使用 `GET https://api64.ipify.org?format=json`。ipify 返回该次连接使用的一个公网 IPv4 或 IPv6 地址。VPN、代理和 NAT 都可能影响结果。双栈网络可能因选用的协议不同而看到不同地址。
- 首次查询建立基线。后续仅当有效地址变化时更新 `lastChange`，IPv6 的等价格式视为同一地址。离线或查询出错时，保留上次成功的结果和时间。
- 示例进入后台时暂停监测。iOS 挂起 App 后，查询在下一次返回前台时恢复。轮询只能检测两次采样之间仍可观测到的变化。

## 集成 Swift Package

在 Xcode 中通过 **Add Package Dependencies → Add Local** 选择本仓库，给目标添加 `IPMonitoring` library。示例使用 SwiftUI 在主 actor 管理生命周期。

```swift
import IPMonitoring
import SwiftUI

@main
struct ExampleApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var monitor = PublicIPMonitor(pollInterval: .seconds(30))

    var body: some Scene {
        WindowGroup {
            Text(monitor.address?.description ?? "等待查询")
                .onChange(of: monitor.lastChange) { _, change in
                    guard let change else { return }
                    // 在此处理 change.previous、change.current 和 change.observedAt。
                }
        }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active {
                monitor.start()
            } else if scenePhase == .background {
                monitor.stop()
            }
        }
    }
}
```

## 验证

在 macOS 14 或更新版本运行 `swift test`，用可控的路径事件和查询结果验证轮询、地址去重，以及网络切换后旧请求的结果不会覆盖新状态。要验证真机网络切换，可在前台关闭 Wi-Fi 并等待蜂窝网络接管。如果两次查询看到的公网 IP 相同，变化记录保持原样。

## 许可

本项目采用 [MIT License](LICENSE)。查询会向 [ipify](https://www.ipify.org/) 发起 HTTPS 请求，应用在内存中保存最近观测记录。

参考 [Apple `NWPathMonitor`](https://developer.apple.com/documentation/network/nwpathmonitor) 和 [ipify API](https://www.ipify.org/)。
