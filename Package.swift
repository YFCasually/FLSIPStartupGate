// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IPMonitoring",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "IPMonitoring", targets: ["IPMonitoring"])],
    targets: [
        .target(name: "IPMonitoring"),
        .testTarget(name: "IPMonitoringTests", dependencies: ["IPMonitoring"])
    ]
)
