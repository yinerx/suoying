// swift-tools-version:5.9
// SwiftPM 只描述纯逻辑模块 SwitcherCore（不依赖 AppKit），方便 `swift test` 单独跑单测；
// 另有一个开发工具 suoying-ui-fixtures，为 nsh 界面的 Linux 截图测试生成状态（tools/ui-snapshots.sh）。
// App 本体由 XcodeGen 的 project.yml 生成 Xcode 工程。
import PackageDescription

let package = Package(
    name: "SwitcherCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "SwitcherCore", targets: ["SwitcherCore"])
    ],
    targets: [
        .target(name: "SwitcherCore", path: "Sources/SwitcherCore"),
        .executableTarget(
            name: "suoying-ui-fixtures",
            dependencies: ["SwitcherCore"],
            path: "tools/ui-fixtures"
        ),
        .testTarget(
            name: "SwitcherCoreTests",
            dependencies: ["SwitcherCore"],
            path: "Tests/SwitcherCoreTests"
        )
    ]
)
