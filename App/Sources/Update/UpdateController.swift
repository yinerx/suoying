import AppKit
import SwitcherCore

/// 检查更新：菜单「检查更新…」手动检查 + 启动后自动检查。
/// 网络请求、解析、版本比较、该不该查、该不该弹都在 SwitcherCore；这里只管时机和界面。
@MainActor
final class UpdateController {
    /// 启动后等一会儿再查，不和权限引导、窗口枚举抢启动时间。
    private static let launchDelay: Duration = .seconds(30)
    /// 菜单栏 App 常常一开几周：每小时判断一次「距上次成功检查是否满 6 小时」（见 `UpdateSchedule`）。
    /// 失败不记检查时间，所以出错后约一小时会再试。
    private static let recheckDelay: Duration = .seconds(60 * 60)

    private let checker: UpdateChecker
    private let preparer: UpdatePackagePreparer
    /// 只换界面的签名包（nsh 界面）：App 已是最新时静默更新。
    private let uiUpdater: UIPackageUpdater
    private let bundleURL: URL
    private let bundleIdentifier: String?
    private let installedVersionCode: Int?
    private let installedVersionName: String
    private let progress = UpdateProgressWindow()
    private var busy = false
    private var automaticTask: Task<Void, Never>?
    private var downloadTask: Task<Void, Never>?

    init(bundle: Bundle = .main) {
        let info = bundle.infoDictionary
        let versionName = info?["CFBundleShortVersionString"] as? String
        let userAgent = UpdateRequests.userAgent(versionName: versionName)
        let fetcher = URLSessionUpdateFetcher()
        checker = UpdateChecker(fetcher: fetcher, userAgent: userAgent)
        preparer = UpdatePackagePreparer(downloader: fetcher, userAgent: userAgent)
        uiUpdater = UIPackageUpdater(downloader: fetcher, userAgent: userAgent)
        bundleURL = bundle.bundleURL
        bundleIdentifier = bundle.bundleIdentifier
        installedVersionCode = UpdateVersion.code(fromBundleVersion: info?["CFBundleVersion"] as? String)
        installedVersionName = versionName ?? "?"
    }

    // MARK: 自动检查

    func startAutomaticChecks() {
        automaticTask?.cancel()
        automaticTask = Task { [weak self] in
            try? await Task.sleep(for: Self.launchDelay)
            var trigger = UpdateSchedule.Trigger.launch
            while !Task.isCancelled {
                guard let self else { break }
                await self.automaticCheckIfDue(trigger)
                trigger = .periodic
                try? await Task.sleep(for: Self.recheckDelay)
            }
        }
    }

    /// 失败静默；只有发现用户没见过的新版才弹一次。
    private func automaticCheckIfDue(_ trigger: UpdateSchedule.Trigger) async {
        guard let installed = dueInstalledVersionForAutomaticCheck(trigger) else { return }
        busy = true
        let manifest = await automaticCheck(installed: installed)
        if let manifest,
           UpdatePromptPolicy.shouldPromptAutomatically(
               for: manifest, dismissedVersionCode: Preferences.dismissedUpdateVersionCode
           ) {
            presentOffer(manifest)
        }
        if downloadTask == nil { busy = false }
    }

    private func dueInstalledVersionForAutomaticCheck(_ trigger: UpdateSchedule.Trigger) -> Int? {
        guard Preferences.automaticallyCheckForUpdates, !busy,
              UpdateSchedule.isDue(trigger, lastCheck: Preferences.lastUpdateCheck, now: Date()) else { return nil }
        return installedVersionCode
    }

    /// 有新版返回新版，其余（已是最新、出错）返回 nil。
    private func automaticCheck(installed: Int) async -> UpdateManifest? {
        guard case .success(let outcome) = await checker.check(installedVersionCode: installed) else { return nil }
        Preferences.lastUpdateCheck = Date()
        considerUIPackage(outcome)
        guard case .updateAvailable(let manifest) = outcome else { return nil }
        return manifest
    }

    // MARK: 手动检查

    func checkManually() {
        guard !busy else {
            progress.bringToFront()
            NSApp.activate()
            return
        }
        guard let installed = installedVersionCode else {
            showAlert(L10n.updateFailedTitle, UpdateMessages.text(for: .unknownInstalledVersion), style: .warning)
            return
        }
        busy = true
        progress.show(message: L10n.updateChecking)
        Task {
            let result = await checker.check(installedVersionCode: installed)
            // App 已是最新时，顺带把界面更新做完（通常几秒），再一起告诉用户结果。
            var uiOutcome: UIPackageUpdateOutcome?
            if case .success(.upToDate(let manifest)) = result {
                uiOutcome = await uiUpdater.update(manifest, appUpdateAvailable: false) { [progress] release in
                    progress.show(message: L10n.updateDownloadingUI(release.version))
                }
            }
            progress.close()
            handleManualResult(result, ui: uiOutcome)
            if downloadTask == nil { busy = false }
        }
    }

    private func handleManualResult(_ result: Result<UpdateCheckOutcome, UpdateCheckError>, ui: UIPackageUpdateOutcome?) {
        switch result {
        case .success(.upToDate):
            Preferences.lastUpdateCheck = Date()
            let message = [L10n.updateUpToDateMessage(installedVersionName), ui.flatMap { UIUpdateMessages.text(for: $0) }]
                .compactMap { $0 }
                .joined(separator: "\n\n")
            showAlert(L10n.updateUpToDateTitle, message, style: .informational)
        case .success(.updateAvailable(let manifest)):
            Preferences.lastUpdateCheck = Date()
            presentOffer(manifest)
        case .failure(let error):
            showAlert(L10n.updateFailedTitle, UpdateMessages.text(for: error), style: .warning)
        }
    }

    /// App 已是最新时，看看 `latest.json` 里有没有更新的界面包（静默，不弹窗）。
    private func considerUIPackage(_ outcome: UpdateCheckOutcome) {
        switch outcome {
        case .upToDate(let manifest): uiUpdater.consider(manifest, appUpdateAvailable: false)
        case .updateAvailable(let manifest): uiUpdater.consider(manifest, appUpdateAvailable: true)
        }
    }

    // MARK: 发现新版 → 下载

    /// 展示版本名与更新说明。弹过就记下这个版本，自动检查不再为它弹窗（手动检查照常显示）。
    private func presentOffer(_ manifest: UpdateManifest) {
        Preferences.dismissedUpdateVersionCode = max(Preferences.dismissedUpdateVersionCode ?? 0, manifest.versionCode)
        let alert = NSAlert()
        alert.messageText = L10n.updateAvailableTitle(manifest.versionName)
        alert.informativeText = L10n.updateAvailableMessage(installedVersionName)
        alert.accessoryView = Self.changelogView(manifest.changelog)
        alert.addButton(withTitle: L10n.updateAndRelaunch)
        alert.addButton(withTitle: L10n.updateLater)
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        startDownload(manifest)
    }

    private func startDownload(_ manifest: UpdateManifest) {
        busy = true
        progress.show(message: L10n.updateDownloading(manifest.versionName)) { [weak self] in
            self?.downloadTask?.cancel()
        }
        downloadTask = Task {
            let result: Result<PreparedUpdate, Error>
            do {
                result = .success(try await preparer.prepare(manifest))
            } catch {
                result = .failure(error)
            }
            let cancelled = Task.isCancelled
            progress.close()
            downloadTask = nil
            if cancelled {
                Self.cleanupWorkFolder(in: result)
            } else {
                handlePrepared(result, manifest: manifest)
            }
            busy = false
        }
    }

    private static func cleanupWorkFolder(in result: Result<PreparedUpdate, Error>) {
        if case .success(let prepared) = result {
            try? FileManager.default.removeItem(at: prepared.workFolder)
        }
    }

    private func handlePrepared(_ result: Result<PreparedUpdate, Error>, manifest: UpdateManifest) {
        switch result {
        case .failure(let error):
            showAlert(L10n.updateDownloadFailedTitle, UpdateMessages.installText(for: error), style: .warning)
        case .success(let prepared):
            presentInstall(prepared, manifest: manifest)
        }
    }

    // MARK: 安装：替换当前 App 并重启，必要时退回访达手动安装

    private func presentInstall(_ prepared: PreparedUpdate, manifest: UpdateManifest) {
        let decision = UpdateInstallPolicy.decide(
            signature: prepared.signature,
            currentBundleIdentifier: bundleIdentifier,
            candidateBundleIdentifier: prepared.bundleIdentifier,
            isTargetDirectoryWritable: isTargetDirectoryWritable()
        )
        switch decision {
        case .replaceAndRelaunch:
            performReplaceAndRelaunch(prepared, versionName: manifest.versionName)
        case .fallbackToManualInstall(let reason):
            offerManualInstall(prepared.appURL, versionName: manifest.versionName, reason: reason)
        case .reject(let reason):
            rejectInstall(prepared, reason: reason)
        }
    }

    private func isTargetDirectoryWritable() -> Bool {
        let parent = bundleURL.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: parent.path)
    }

    private func performReplaceAndRelaunch(_ prepared: PreparedUpdate, versionName: String) {
        do {
            try UpdateReplacer.scheduleReplaceAndRelaunch(
                replacing: bundleURL,
                with: prepared.appURL,
                workFolder: prepared.workFolder
            )
            NSApp.terminate(nil)
        } catch {
            offerManualInstall(prepared.appURL, versionName: versionName, reason: .launcherFailed)
        }
    }

    private func rejectInstall(_ prepared: PreparedUpdate, reason: UpdateInstallRejection) {
        try? FileManager.default.removeItem(at: prepared.workFolder)
        switch reason {
        case .signatureMismatch:
            showAlert(L10n.updateSignatureMismatchTitle, L10n.updateSignatureMismatchMessage, style: .critical)
        case .bundleIdentifierMismatch:
            showAlert(L10n.updateBundleIDMismatchTitle, L10n.updateBundleIDMismatchMessage, style: .critical)
        }
    }

    private func offerManualInstall(_ appURL: URL, versionName: String, reason: ManualInstallReason) {
        let message: String
        switch reason {
        case .targetDirectoryNotWritable:
            message = L10n.updateManualInstallNotWritableMessage(bundleURL.deletingLastPathComponent().path)
        case .launcherFailed:
            message = L10n.updateManualInstallLaunchFailedMessage
        }
        offerReveal(
            appURL,
            title: L10n.updateManualInstallTitle(versionName),
            message: message,
            style: .warning
        )
    }

    private func offerReveal(_ appURL: URL, title: String, message: String, style: NSAlert.Style) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.updateRevealAndQuit)
        alert.addButton(withTitle: L10n.updateReveal)
        alert.addButton(withTitle: L10n.updateCancel)
        NSApp.activate()
        let response = alert.runModal()
        guard response != .alertThirdButtonReturn else { return }
        NSWorkspace.shared.activateFileViewerSelecting([appURL])
        if response == .alertFirstButtonReturn { NSApp.terminate(nil) }
    }

    // MARK: 界面小件

    private func showAlert(_ title: String, _ message: String, style: NSAlert.Style) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.updateOK)
        NSApp.activate()
        alert.runModal()
    }

    private static func changelogView(_ changelog: String) -> NSView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.frame = NSRect(x: 0, y: 0, width: 380, height: 160)
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            textView.string = changelog.isEmpty ? L10n.updateNoChangelog : changelog
        }
        return scrollView
    }
}

/// 错误分类 → 给用户看的中文说明。
enum UpdateMessages {
    static func text(for error: UpdateCheckError) -> String {
        switch error {
        case .network: return L10n.updateErrorNetwork
        case .rateLimited: return L10n.updateErrorRateLimited
        case .notPublished: return L10n.updateErrorNotPublished
        case .httpStatus(let code): return L10n.updateErrorHTTP(code)
        case .malformed: return L10n.updateErrorMalformed
        case .noManifestInRelease: return L10n.updateErrorNoManifest
        case .unknownInstalledVersion: return L10n.updateErrorUnknownVersion
        }
    }

    static func installText(for error: Error) -> String {
        guard let error = error as? UpdateInstallError else { return L10n.updateErrorFileSystem }
        switch error {
        case .download(let inner): return text(for: inner)
        case .checksumMismatch: return L10n.updateErrorChecksum
        case .unzipFailed, .appNotFound: return L10n.updateErrorUnzip
        case .versionMismatch: return L10n.updateErrorVersionMismatch
        case .fileSystem: return L10n.updateErrorFileSystem
        }
    }
}

/// 手动「检查更新…」时，界面包这一项的结果说明（附在「已是最新」后面）。没用 nsh 界面时不说。
@MainActor
enum UIUpdateMessages {
    static func text(for outcome: UIPackageUpdateOutcome) -> String? {
        switch outcome {
        case .notUsed:
            return nil
        case .installed(let version) where UIRuntimeStatus.loadedSource == .development:
            // Debug 版优先用开发目录：签名包装好了，但面板不会换。
            return L10n.updateUIInstalledButDevelopment(version.version, version.build)
        case .installed(let version):
            return L10n.updateUIInstalled(version.version, version.build)
        case .failed(let release, let reason):
            return L10n.updateUIFailed(release.version, reason)
        case .upToDate:
            return UIRuntimeStatus.loadedVersion.map { L10n.updateUIUpToDate($0.version, $0.build) }
        }
    }
}
