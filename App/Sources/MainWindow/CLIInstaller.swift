import AppKit
import Combine

/// 「安装命令行工具」：在 `~/.local/bin/suoying` 建符号链接，指向 App 包里的 `Contents/Helpers/suoying`。
/// 链接指向包内文件，App 更新后命令自动是新版本。不需要管理员权限。
@MainActor
final class CLIInstaller: ObservableObject {
    enum State: Equatable {
        case notInstalled
        /// 已链接到当前这份 App。
        case installed(link: String)
        /// 链接存在但指向别处（比如旧位置的 App）。
        case stale(link: String, target: String)
        /// 同名文件不是我们建的链接，不覆盖。
        case occupied(path: String)
    }

    @Published private(set) var state: State = .notInstalled
    @Published private(set) var lastError: String?

    let linkURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/bin", isDirectory: true)
        .appendingPathComponent("suoying")

    var helperURL: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/suoying")
    }

    var helperExists: Bool { FileManager.default.isExecutableFile(atPath: helperURL.path) }

    /// `~/.local/bin` 是否在 PATH 里（只看登录 shell 常见配置，读不到时按不在处理并给出提示）。
    var linkDirectoryInPath: Bool {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return path.split(separator: ":").contains { $0 == linkURL.deletingLastPathComponent().path }
    }

    init() { refresh() }

    func refresh() {
        let fm = FileManager.default
        let path = linkURL.path
        if let destination = try? fm.destinationOfSymbolicLink(atPath: path) {
            let resolved = URL(fileURLWithPath: destination, relativeTo: linkURL.deletingLastPathComponent())
                .standardizedFileURL.path
            state = resolved == helperURL.standardizedFileURL.path
                ? .installed(link: path)
                : .stale(link: path, target: resolved)
        } else if fm.fileExists(atPath: path) {
            state = .occupied(path: path)
        } else {
            state = .notInstalled
        }
    }

    func install() {
        lastError = nil
        let fm = FileManager.default
        do {
            guard helperExists else { throw CLIError.helperMissing(helperURL.path) }
            try fm.createDirectory(at: linkURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? fm.destinationOfSymbolicLink(atPath: linkURL.path)) != nil {
                try fm.removeItem(at: linkURL)
            } else if fm.fileExists(atPath: linkURL.path) {
                throw CLIError.occupied(linkURL.path)
            }
            try fm.createSymbolicLink(at: linkURL, withDestinationURL: helperURL)
        } catch {
            lastError = (error as? CLIError)?.message ?? error.localizedDescription
        }
        refresh()
    }

    /// 只移除我们自己建的符号链接。
    func uninstall() {
        lastError = nil
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: linkURL.path)) != nil {
            do { try FileManager.default.removeItem(at: linkURL) } catch { lastError = error.localizedDescription }
        }
        refresh()
    }

    enum CLIError: Error {
        case helperMissing(String)
        case occupied(String)

        var message: String {
            switch self {
            case .helperMissing(let path): return "App 包里没有找到命令行工具：\(path)"
            case .occupied(let path): return "\(path) 已存在且不是梭影建立的链接，没有覆盖。"
            }
        }
    }

    /// 「复制给 Agent 的说明」。
    static let agentPrompt = """
    本机装有梭影（macOS 窗口切换器）的命令行工具 suoying，可以只读查询我的窗口切换统计（数据只在本机）。
    非终端调用时默认输出 JSON（schema_version = 1，时间带本地时区偏移）。常用命令：
      suoying stats --period week --top 10 --json      # 本周总次数、日均、较上周、Top App
      suoying stats --period day --by hour --json       # 今天每小时分布
      suoying stats --period month --app com.google.Chrome --json   # 某个 App 本月详情
      suoying apps --period week --json                 # 出现过的 App 与次数
    stats 的 JSON 里 directed_pairs 是分方向的 App 对（A→B、B→A 各自计数），dwell 是每个 App 在前台的停留时长（秒）。
    切换次数包括所有方式的前台切换（梭影、系统 ⌘Tab、Dock、快捷键、首次打开 App 等）与同一个 App 内的窗口切换（A → A），不经梭影的 trigger / confirm 为 other；
    status 的 all_switches_since 之前的日子只记了经梭影的切换。
      suoying status --json                             # 梭影是否在运行、数据库位置、是否暂停记录
    退出码：0 成功，2 参数错误，3 数据库不存在或无法读取，4 指定的 --app 没有数据。
    """
}
