#if DEBUG
import AppKit
import OSLog

/// Debug 构建的「界面开发」：盯着仓库里的 `ui/` 源码，一有改动就调 `tools/build-ui.sh` 重建到开发目录；
/// 正在运行的面板监视开发目录，随即换上新界面（见 `NshSwitcherHost` 的 `DevelopmentWatcher`）。
///
/// 这样改 TSX 后什么命令都不用敲：保存（或在 Linux 上经 sshfs 写进来）→ 一两秒后面板就是新的。
/// 源码位置取自编译时的 `#filePath`：Debug 版只在构建它的这台 Mac 上跑，仓库就在那里。
/// Release 构建不编译这个文件。
@MainActor
final class UIDevBuilder {
    enum Status: Equatable {
        case idle
        case building
        case succeeded(Date, TimeInterval)
        case failed(Date, String)
    }

    static let shared = UIDevBuilder()

    /// 状态变化（菜单据此刷新文字）。
    var onStatusChange: (() -> Void)?
    private(set) var status: Status = .idle {
        didSet { onStatusChange?() }
    }

    /// 仓库根目录；找不到 `tools/build-ui.sh` 与 `ui/nsh.json` 时为 nil（功能整体不可用）。
    let repositoryRoot: URL?
    var sourceDirectory: URL? { repositoryRoot?.appendingPathComponent("ui", isDirectory: true) }

    private let log = Logger(subsystem: "io.github.yinerx.suoying", category: "ui-dev")
    private var timer: Timer?
    private var fingerprint: Int?
    private var pendingBuild: DispatchWorkItem?
    private var process: Process?
    private var rebuildWhenDone = false

    private static let autoBuildKey = "uiDevAutoBuild"
    private static let pollInterval: TimeInterval = 1
    private static let settleDelay: TimeInterval = 0.4
    /// 参与「源码改了没有」判断的位置（相对 `ui/`）；测试、截图与构建产物不算。
    private static let watchedRoots = ["App.tsx", "nsh.json", "tsconfig.json", "src", "assets"]

    static var logFile: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/Suoying/ui-build.log")
    }

    private init() {
        repositoryRoot = Self.locateRepository()
        UserDefaults.standard.register(defaults: [Self.autoBuildKey: true])
    }

    var isAvailable: Bool { repositoryRoot != nil }

    /// 源码改动后自动重建（默认开）。
    var autoBuild: Bool {
        get { UserDefaults.standard.bool(forKey: Self.autoBuildKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.autoBuildKey)
            newValue ? startWatching() : stopWatching()
        }
    }

    /// 启动时调用：开着自动重建就开始盯源码；开发目录比源码旧（或没有）时先建一次。
    func start() {
        guard isAvailable, autoBuild else { return }
        startWatching()
        if developmentBundleIsStale() { build() }
    }

    /// 立即重建（菜单「立即重建界面」）。
    func build() {
        guard let root = repositoryRoot else { return }
        pendingBuild?.cancel()
        pendingBuild = nil
        guard process == nil else {
            rebuildWhenDone = true
            return
        }
        run(script: root.appendingPathComponent("tools/build-ui.sh"), in: root)
    }

    // MARK: 盯源码

    private func startWatching() {
        guard timer == nil, isAvailable else { return }
        fingerprint = currentFingerprint()
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        pendingBuild?.cancel()
        pendingBuild = nil
    }

    private func poll() {
        let now = currentFingerprint()
        guard now != fingerprint else { return }
        fingerprint = now
        // 一次保存常常连写几个文件：停下来一会儿再建。
        pendingBuild?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.build() } }
        pendingBuild = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay, execute: work)
    }

    /// 被盯的文件（路径 + 修改时间 + 大小）合成的指纹。
    private func currentFingerprint() -> Int {
        var hasher = Hasher()
        for file in watchedFiles() {
            hasher.combine(file.path)
            hasher.combine(file.modified)
            hasher.combine(file.size)
        }
        return hasher.finalize()
    }

    private func developmentBundleIsStale() -> Bool {
        let bundle = UIPaths.developmentBundle
        guard let built = (try? bundle.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        else { return true }
        let newest = watchedFiles().map(\.modified).max() ?? .distantPast
        return newest > built
    }

    private struct WatchedFile {
        let path: String
        let modified: Date
        let size: Int
    }

    private func watchedFiles() -> [WatchedFile] {
        guard let source = sourceDirectory else { return [] }
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        var files: [WatchedFile] = []
        for name in Self.watchedRoots {
            let root = source.appendingPathComponent(name)
            let urls = [root] + (FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
            )?.compactMap { $0 as? URL } ?? [])
            for url in urls {
                guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
                files.append(WatchedFile(
                    path: url.path, modified: values.contentModificationDate ?? .distantPast, size: values.fileSize ?? 0
                ))
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    // MARK: 构建

    private func run(script: URL, in root: URL) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/bash")
        task.arguments = [script.path, UIPaths.developmentDirectory.path]
        task.currentDirectoryURL = root
        let output = Pipe()
        task.standardOutput = output
        task.standardError = output
        let reader = output.fileHandleForReading
        let started = Date()
        do {
            try task.run()
        } catch {
            finish(code: -1, output: Data(error.localizedDescription.utf8), started: started)
            return
        }
        process = task
        status = .building
        log.info("rebuilding nsh UI from \(root.path, privacy: .public)")
        // 边跑边读：输出多过管道缓冲时脚本不会卡住。读到结尾（脚本关了输出）后再等它退出。
        DispatchQueue.global(qos: .userInitiated).async {
            let data = reader.readDataToEndOfFile()
            task.waitUntilExit()
            let code = task.terminationStatus
            DispatchQueue.main.async {
                MainActor.assumeIsolated { UIDevBuilder.shared.finish(code: code, output: data, started: started) }
            }
        }
    }

    private func finish(code: Int32, output: Data, started: Date) {
        process = nil
        let text = String(decoding: output, as: UTF8.self)
        writeLog(text, code: code, started: started)
        if code == 0 {
            status = .succeeded(Date(), Date().timeIntervalSince(started))
            log.info("nsh UI rebuilt")
        } else {
            status = .failed(Date(), Self.firstError(in: text))
            log.error("nsh UI rebuild failed (\(code)): \(text, privacy: .public)")
        }
        if rebuildWhenDone {
            rebuildWhenDone = false
            build()
        }
    }

    /// 菜单里只放得下一行：取第一条像错误的输出，没有就取最后一行。
    private static func firstError(in text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let error = lines.first { $0.localizedCaseInsensitiveContains("error") } ?? lines.last ?? ""
        return String(error.prefix(120))
    }

    private func writeLog(_ text: String, code: Int32, started: Date) {
        let header = "# \(started.formatted(date: .numeric, time: .standard)) · tools/build-ui.sh · exit \(code)\n\n"
        let url = Self.logFile
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data((header + text).utf8).write(to: url, options: .atomic)
    }

    // MARK: 找仓库

    /// 本文件在 `<仓库>/App/Sources/UIHost/`：往上三层就是仓库根。
    private static func locateRepository() -> URL? {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // UIHost
            .deletingLastPathComponent()   // Sources
            .deletingLastPathComponent()   // App
            .deletingLastPathComponent()
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.appendingPathComponent("tools/build-ui.sh").path),
              fm.fileExists(atPath: root.appendingPathComponent("ui/nsh.json").path)
        else { return nil }
        return root
    }
}
#endif
