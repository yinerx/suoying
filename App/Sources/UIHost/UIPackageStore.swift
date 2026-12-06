import Foundation
import OSLog
import SwitcherCore

/// 单独安装的 nsh 界面包（`Application Support/…/ui/`）：校验、原子换上、保留上一版、回滚。
///
/// 换上之后由 `NshSwitcherHost` 加载；新包画出首帧才 `sy_ui_accept_package` 记下 build。
/// 在那之前出问题（加载失败、迟迟不出首帧），`rollback()` 换回上一版：它的 build 没被新包顶掉，仍能通过校验。
enum UIPackageStore {
    enum StoreError: LocalizedError {
        case noRootKey
        case wrongBuild(expected: Int, found: Int?)
        case fileSystem(String)

        var errorDescription: String? {
            switch self {
            case .noRootKey: return "this build has no UI root public key (ui-root.pub)"
            case .wrongBuild(let expected, let found):
                return "package build \(found.map(String.init) ?? "?") does not match latest.json (\(expected))"
            case .fileSystem(let message): return message
            }
        }
    }

    private static let log = Logger(subsystem: "io.github.yinerx.suoying", category: "nsh")

    /// 已安装的签名包（没有，或 App 里没有根公钥时为 nil：那样的包反正不会加载）。
    static var installed: UIPackageVersion? {
        guard UIPaths.rootPublicKey != nil, UIPaths.exists(UIPaths.installedPackage) else { return nil }
        return read(UIPaths.installedInfo)
    }

    /// App 自带的界面（`Resources/ui/build.json`）。
    static var bundled: UIPackageVersion? {
        UIPaths.bundledInfo.flatMap(read)
    }

    /// 某个来源的界面是哪一版（开发目录读 `tools/build-ui.sh` 写的 `build.json`）。
    static func version(of source: UISource) -> UIPackageVersion? {
        switch source {
        case .development: return read(UIPaths.developmentInfo)
        case .package: return installed
        case .bundled: return bundled
        }
    }

    /// 校验下载好的包并换上；成功返回它的版本。`expectedBuild` 是 latest.json 说的 build，两者要一致。
    /// 签名校验在调用线程上做（读文件 + 解资源），调用方放到后台。
    static func install(downloaded: URL, expectedBuild: Int) throws -> UIPackageVersion {
        guard let rootKey = UIPaths.rootPublicKey else { throw StoreError.noRootKey }
        let manager = FileManager.default
        try ensureDirectory(UIPaths.installedDirectory)
        // 先挪进同一个目录：后面的换名都在同一卷上，是原子的。
        try? manager.removeItem(at: UIPaths.incomingPackage)
        try wrap { try manager.copyItem(at: downloaded, to: UIPaths.incomingPackage) }
        let info = try NshSurface.verifyPackage(
            at: UIPaths.incomingPackage, rootPublicKey: rootKey,
            trustDirectory: UIPaths.trustDirectory, assetsRoot: UIPaths.packageAssets
        )
        let version = UIPackageVersion.parse(Data(info.utf8))
        guard let version, version.build == expectedBuild else {
            try? manager.removeItem(at: UIPaths.incomingPackage)
            throw StoreError.wrongBuild(expected: expectedBuild, found: version?.build)
        }
        try promoteIncoming(version)
        log.info("UI package \(version.version, privacy: .public) (build \(version.build)) installed")
        return version
    }

    /// 把当前版挪成上一版，再把 incoming 换成当前版。
    private static func promoteIncoming(_ version: UIPackageVersion) throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: UIPaths.installedPackage.path) {
            try? manager.removeItem(at: UIPaths.previousPackage)
            try? manager.removeItem(at: UIPaths.previousInfo)
            try wrap { try manager.moveItem(at: UIPaths.installedPackage, to: UIPaths.previousPackage) }
            try? manager.moveItem(at: UIPaths.installedInfo, to: UIPaths.previousInfo)
        }
        try write(version, to: UIPaths.installedInfo)
        try wrap { try manager.moveItem(at: UIPaths.incomingPackage, to: UIPaths.installedPackage) }
    }

    /// 当前包有问题：记下它的 build（自动更新不再装它），换回上一版；没有上一版就删掉当前包（退回自带界面）。
    /// 返回是否换回了上一版。
    @discardableResult
    static func rollback() -> Bool {
        let manager = FileManager.default
        if let bad = read(UIPaths.installedInfo) { Preferences.rejectedUIBuild = bad.build }
        try? manager.removeItem(at: UIPaths.installedPackage)
        try? manager.removeItem(at: UIPaths.installedInfo)
        guard manager.fileExists(atPath: UIPaths.previousPackage.path) else {
            log.error("UI package rolled back to the bundled UI")
            return false
        }
        do {
            try manager.moveItem(at: UIPaths.previousPackage, to: UIPaths.installedPackage)
            try? manager.moveItem(at: UIPaths.previousInfo, to: UIPaths.installedInfo)
            log.error("UI package rolled back to the previous package")
            return true
        } catch {
            log.error("UI package rollback failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    // MARK: 小工具

    private static func read(_ url: URL) -> UIPackageVersion? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIPackageVersion.parse(data)
    }

    private static func write(_ version: UIPackageVersion, to url: URL) throws {
        let data = try JSONEncoder().encode(version)
        try wrap { try data.write(to: url, options: .atomic) }
    }

    private static func ensureDirectory(_ url: URL) throws {
        try wrap { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    }

    private static func wrap(_ body: () throws -> Void) throws {
        do {
            try body()
        } catch {
            throw StoreError.fileSystem(error.localizedDescription)
        }
    }
}
