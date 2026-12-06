import Foundation

/// 检查更新失败的分类。面向用户的说明文字在 App 层（L10n），这里只分类。
public enum UpdateCheckError: Error, Equatable, Sendable {
    /// 网络不通、超时、连接被重置等传输层失败。
    case network
    /// HTTP 403 / 429：被限流或被拒，提示「换个网络或稍后再试」。
    case rateLimited(statusCode: Int)
    /// HTTP 404：还没有发布（或最新发布里没有该文件）。
    case notPublished
    /// 其他非 2xx 状态码。
    case httpStatus(Int)
    /// 返回的 JSON 格式不对。
    case malformed(ManifestError)
    /// 备用接口：最新发布里没有 `latest.json` 附件，无法判断有没有新版。
    case noManifestInRelease
    /// 读不出当前 App 的整数版本号（CFBundleVersion），无法比较。
    case unknownInstalledVersion

    /// HTTP 状态码 → 分类；2xx 返回 nil。
    public static func classify(statusCode: Int) -> UpdateCheckError? {
        switch statusCode {
        case 200...299: return nil
        case 403, 429: return .rateLimited(statusCode: statusCode)
        case 404: return .notPublished
        default: return .httpStatus(statusCode)
        }
    }

    /// 主源失败后值不值得再试备用接口：只有网络错误、403/429、5xx 才试。
    public var allowsFallback: Bool {
        switch self {
        case .network, .rateLimited: return true
        case .httpStatus(let code): return (500...599).contains(code)
        default: return false
        }
    }

    /// 主源、备用都失败时给用户看哪一个：备用拿到了确定答案（404、没有附件、格式不对……）就用备用的，
    /// 否则备用也只是暂时失败，用主源的。
    static func preferred(primary: UpdateCheckError, fallback: UpdateCheckError) -> UpdateCheckError {
        fallback.allowsFallback ? primary : fallback
    }
}

/// 版本号：只比 `versionCode` 整数，`versionName` 不参与。
public enum UpdateVersion {
    /// CFBundleVersion 字符串 → 整数；不是非负整数（如 "1.2"）返回 nil。
    public static func code(fromBundleVersion text: String?) -> Int? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              let code = Int(trimmed), code >= 0 else { return nil }
        return code
    }

    /// 更大才是新版；相等或更小都不是。
    public static func isNewer(_ manifest: UpdateManifest, thanInstalled installedVersionCode: Int) -> Bool {
        manifest.versionCode > installedVersionCode
    }
}

/// 一次检查的结论。
public enum UpdateCheckOutcome: Equatable, Sendable {
    case upToDate(UpdateManifest)
    case updateAvailable(UpdateManifest)

    public init(manifest: UpdateManifest, installedVersionCode: Int) {
        self = UpdateVersion.isNewer(manifest, thanInstalled: installedVersionCode)
            ? .updateAvailable(manifest)
            : .upToDate(manifest)
    }
}

/// 自动检查的频率。
///
/// 每次启动都查一次（重启就能拿到新版，尤其是静默安装的界面包）；运行中距上次检查满 `automaticInterval` 再查。
/// 不怕查得勤：主源 `latest.json` 走 GitHub 的下载 CDN；App 新版的弹窗另由 `UpdatePromptPolicy` 管，同一版本只弹一次。
public enum UpdateSchedule {
    /// 这次检查是怎么触发的。
    public enum Trigger: Sendable {
        /// App 刚启动（等片刻后）。
        case launch
        /// 运行中的定时检查。
        case periodic
    }

    /// 运行中距上次检查至少这么久才再查。
    public static let automaticInterval: TimeInterval = 6 * 60 * 60

    /// 启动时总是该查；运行中从没查过、已过间隔，或者系统时钟被往回拨过（上次时间在未来），都算该查了。
    public static func isDue(
        _ trigger: Trigger = .periodic, lastCheck: Date?, now: Date, interval: TimeInterval = automaticInterval
    ) -> Bool {
        if trigger == .launch { return true }
        guard let lastCheck else { return true }
        let elapsed = now.timeIntervalSince(lastCheck)
        return elapsed < 0 || elapsed >= interval
    }
}

/// 自动检查发现新版时要不要弹窗：同一版本（或更旧的）用户已经见过、点过「以后再说」，就不再弹。
public enum UpdatePromptPolicy {
    public static func shouldPromptAutomatically(for manifest: UpdateManifest, dismissedVersionCode: Int?) -> Bool {
        guard let dismissedVersionCode else { return true }
        return manifest.versionCode > dismissedVersionCode
    }
}

/// 安装包 SHA-256 校验结论。
public enum ChecksumVerdict: Equatable, Sendable {
    /// `latest.json` 没给 sha256，跳过。
    case notProvided
    case match
    case mismatch
}

public enum UpdateChecksum {
    /// 十六进制比较，忽略大小写和首尾空白。
    public static func verify(expected: String?, actualHex: String) -> ChecksumVerdict {
        let wanted = expected?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        guard !wanted.isEmpty else { return .notProvided }
        let actual = actualHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return wanted == actual ? .match : .mismatch
    }
}
