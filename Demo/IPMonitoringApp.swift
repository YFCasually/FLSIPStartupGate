import IPMonitoring
import SwiftUI

@main
struct IPMonitoringApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var monitor = PublicIPMonitor()

    var body: some Scene {
        WindowGroup {
            IPDashboard(monitor: monitor)
        }
        .onChange(of: scenePhase, initial: true) {
            switch scenePhase {
            case .active:
                monitor.start()
            case .background:
                monitor.stop()
            case .inactive:
                break
            @unknown default:
                monitor.stop()
            }
        }
    }
}
