import Foundation
import SwitcherCore

/// 切换面板与权限引导页共用的界面来源选择与加载（优先级见 `UISourcePolicy`）。
@MainActor
enum UISourceLoader {
    #if DEBUG
    static let isDebugBuild = true
    #else
    static let isDebugBuild = false
    #endif

    /// 按优先级列出这台机器上能试的来源。
    static func candidates() -> [UISource] {
        UISourcePolicy.candidates(
            isDebugBuild: isDebugBuild,
            hasDevelopmentBundle: UIPaths.exists(UIPaths.developmentBundle),
            packageBuild: UIPackageStore.installed?.build,
            hasBundled: UIPaths.exists(UIPaths.bundledBundle),
            bundledBuild: UIPackageStore.bundled?.build
        )
    }

    /// 把一个来源加载进界面。签名包返回包信息（`{"id","version","build"}`），其余返回 nil。
    @discardableResult
    static func load(_ candidate: UISource, into surface: NshSurface) throws -> String? {
        switch candidate {
        case .development:
            try surface.loadDevelopment(bundleJS: UIPaths.developmentBundle)
            return nil
        case .package:
            return try surface.loadPackage(
                at: UIPaths.installedPackage,
                rootPublicKey: UIPaths.rootPublicKey ?? "",
                trustDirectory: UIPaths.trustDirectory,
                assetsRoot: UIPaths.packageAssets
            )
        case .bundled:
            guard let bundle = UIPaths.bundledBundle else { throw NshSurface.BridgeError(message: "no bundled UI") }
            try surface.loadBundled(bundle: bundle)
            return nil
        }
    }

    /// 启动参数：哪一页 + 宿主协议版本。
    static func launchParams(route: String) -> String {
        #"{"route":"\#(route)","protocol":\#(SwitcherUIState.protocolVersion)}"#
    }
}
