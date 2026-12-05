import CryptoKit
import Foundation
import OSLog
import SwitcherCore

/// 只换界面、不换 App：`latest.json` 的 `ui` 段比已装的新时，静默下载签名界面包 →
/// 核对 sha256 → nsh 签名校验 → 原子换上 → 通知切换面板热重载。不弹窗、不重启、不碰系统授权。
///
/// 只在用着 nsh 界面时才更新（SwiftUI 界面用不到界面包）。失败只写日志，下次检查再试。
@MainActor
final class UIPackageUpdater {
    private let downloader: any UpdateFileDownloading
    private let userAgent: String
    private let log = Logger(subsystem: "io.github.yinerx.suoying", category: "nsh")
    private var task: Task<Void, Never>?

    init(downloader: any UpdateFileDownloading, userAgent: String) {
        self.downloader = downloader
        self.userAgent = userAgent
    }

    /// 检查更新拿到 `latest.json` 后调用。`appUpdateAvailable` 为真时让位给 App 更新。
    func consider(_ manifest: UpdateManifest, appUpdateAvailable: Bool) {
        guard Preferences.uiEngine == .nsh, task == nil else { return }
        let decision = UIPackageUpdatePolicy.decide(
            release: manifest.ui,
            appUpdateAvailable: appUpdateAvailable,
            installedBuild: UIPackageStore.installed?.build,
            bundledBuild: UIPackageStore.bundled?.build,
            rejectedBuild: Preferences.rejectedUIBuild
        )
        guard case .install(let release) = decision else {
            log.debug("UI package update skipped: \(String(describing: decision), privacy: .public)")
            return
        }
        task = Task { [weak self] in
            await self?.install(release)
            self?.task = nil
        }
    }

    private func install(_ release: UIPackageRelease) async {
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
        } catch {
            log.error("UI package update failed: \(error.localizedDescription, privacy: .public)")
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
