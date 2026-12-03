// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AgentVigil",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "VigilCore", targets: ["VigilCore"]),
        .executable(name: "agent-vigil-hook", targets: ["AgentVigilHook"]),
        .executable(name: "AgentVigil", targets: ["AgentVigil"]),
    ],
    targets: [
        .target(
            name: "VigilCore",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "AgentVigilHook",
            dependencies: ["VigilCore"]
        ),
        .executableTarget(
            name: "AgentVigil",
            dependencies: ["VigilCore"],
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .testTarget(
            name: "VigilCoreTests",
            dependencies: ["VigilCore"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
