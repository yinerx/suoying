import CryptoKit
import Foundation
import OSLog
import SwitcherCore

/// 一次界面包更新的结果：手动「检查更新…」据此告诉用户界面换没换。
enum UIPackageUpdateOutcome {
    /// 没用 nsh 界面（SwiftUI 界面用不到界面包）。
    case notUsed
    /// 没有比现在更新的界面包（或这次不该装，比如有 App 新版）。
    case upToDate
    /// 下载、校验、换上都成功；切换面板收起时热重载。
    case installed(UIPackageVersion)
    /// 发现了新界面包，但没能装上（原因给人看）。下次检查会再试，被回滚过的 build 除外。
    case failed(UIPackageRelease, String)
}

/// 只换界面、不换 App：`latest.json` 的 `ui` 段比已装的新时，静默下载签名界面包 →
/// 核对 sha256 → nsh 签名校验 → 原子换上 → 通知切换面板热重载。不弹窗、不重启、不碰系统授权。
///
/// 只在用着 nsh 界面时才更新（SwiftUI 界面用不到界面包）。自动检查时失败只写日志；
/// 手动检查时 `UpdateController` 等它做完，把结果附在提示里。
@MainActor
final class UIPackageUpdater {
    private let downloader: any UpdateFileDownloading
    private let userAgent: String
    private let log = Logger(subsystem: "io.github.yinerx.suoying", category: "nsh")
    private var task: Task<UIPackageUpdateOutcome, Never>?

    init(downloader: any UpdateFileDownloading, userAgent: String) {
        self.downloader = downloader
        self.userAgent = userAgent
    }

    /// 自动检查拿到 `latest.json` 后调用：后台去做，不等结果。`appUpdateAvailable` 为真时让位给 App 更新。
    func consider(_ manifest: UpdateManifest, appUpdateAvailable: Bool) {
        Task { _ = await update(manifest, appUpdateAvailable: appUpdateAvailable) }
    }

    /// 判断并（需要时）下载换上，返回结果。已有一次在进行时等它的结果，不重复下载。
    /// `onDownload` 在决定下载时调用（手动检查用它把小窗换成「正在下载新界面…」）。
    func update(
        _ manifest: UpdateManifest, appUpdateAvailable: Bool, onDownload: ((UIPackageRelease) -> Void)? = nil
    ) async -> UIPackageUpdateOutcome {
        guard Preferences.uiEngine == .nsh else { return .notUsed }
        if let task { return await task.value }
        let decision = UIPackageUpdatePolicy.decide(
            release: manifest.ui,
            appUpdateAvailable: appUpdateAvailable,
            installedBuild: UIPackageStore.installed?.build,
            bundledBuild: UIPackageStore.bundled?.build,
            rejectedBuild: Preferences.rejectedUIBuild
        )
        switch decision {
        case .install(let release):
            onDownload?(release)
            let task = Task { await self.install(release) }
            self.task = task
            let outcome = await task.value
            self.task = nil
            return outcome
        case .skip(.previouslyRejected):
            guard let release = manifest.ui else { return .upToDate }
            return .failed(release, L10n.updateUIRejectedReason)
        case .skip(let reason):
            log.debug("UI package update skipped: \(String(describing: reason), privacy: .public)")
            return .upToDate
        }
    }

    private func install(_ release: UIPackageRelease) async -> UIPackageUpdateOutcome {
        log.info("downloading UI package \(release.version, privacy: .public) (build \(release.build))")
        do {
            let file = try await download(release)
            defer { try? FileManager.default.removeItem(at: file) }
            let version = try await Task.detached(priority: .utility) {
                try UIPackageUpdater.verifyChecksum(of: file, expected: release.sha256)
                return try UIPackageStore.install(downloaded: file, expectedBuild: release.build)
            }.value
            log.info("UI package \(version.version, privacy: .public) ready, reloading")
            NotificationCenter.default.post(name: .suoyingUIPackageInstalled, object: nil)
            return .installed(version)
        } catch {
            log.error("UI package update failed: \(error.localizedDescription, privacy: .public)")
            return .failed(release, UpdateMessages.installText(for: error))
        }
    }

    private func download(_ release: UIPackageRelease) async throws -> URL {
        let file = try await downloader.download(UpdateRequests.download(release.downloadURL, userAgent: userAgent))
        if let error = UpdateCheckError.classify(statusCode: file.statusCode) {
            try? FileManager.default.removeItem(at: file.fileURL)
            throw UpdateInstallError.download(error)
        }
        return file.fileURL
    }

    nonisolated private static func verifyChecksum(of file: URL, expected: String) throws {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard UpdateChecksum.verify(expected: expected, actualHex: actual) == .match else {
            throw UpdateInstallError.checksumMismatch
        }
    }
}
