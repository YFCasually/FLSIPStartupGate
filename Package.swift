// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FLSIPStartupGate",
    platforms: [.iOS(.v15), .macOS(.v14)],
    products: [.library(name: "FLSIPStartupGate", type: .dynamic, targets: ["FLSIPStartupGate"])],
    targets: [
        .target(
            name: "FLSIPStartupGate",
            dependencies: [.target(name: "FLSIPStartupGateHooks", condition: .when(platforms: [.iOS]))]
        ),
        .target(name: "FLSIPStartupGateHooks"),
        .testTarget(name: "FLSIPStartupGateTests", dependencies: ["FLSIPStartupGate"])
    ]
)
