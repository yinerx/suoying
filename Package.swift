// swift-tools-version:5.9
// SwiftPM 只描述纯逻辑模块 SwitcherCore（不依赖 AppKit），方便 `swift test` 单独跑单测。
// App 本体由 XcodeGen 的 project.yml 生成 Xcode 工程。
import PackageDescription

let package = Package(
    name: "SwitcherCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "SwitcherCore", targets: ["SwitcherCore"])
    ],
    targets: [
        .target(
            name: "SwitcherCore",
            path: "Sources/SwitcherCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(
            name: "SwitcherCoreTests",
            dependencies: ["SwitcherCore"],
            path: "Tests/SwitcherCoreTests"
        )
    ]
)
