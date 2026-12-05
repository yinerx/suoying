import Foundation

/// `latest.json` 里可选的 `ui` 段：只换界面、不换 App 的 nsh 签名包（`.nshpkg`）。
///
/// ```json
/// "ui": {
///   "version": "0.1.2", "build": 3, "minHostApi": 1,
///   "downloadUrl": "https://github.com/yinerx/suoying/releases/download/ui-3/Suoying-UI.nshpkg",
///   "sha256": "…"
/// }
/// ```
///
/// 包本身还要过 nsh 的签名校验（内置根公钥、防回滚）；sha256 只防下载出错，所以这里是必填。
public struct UIPackageRelease: Equatable, Sendable {
    /// 给人看的版本名，不参与比较。
    public let version: String
    /// 包的 build（`ui/nsh.json` 的 `build`），判断新旧只看它。
    public let build: Int
    /// 包需要的宿主协议版本（`SwitcherUIState.protocolVersion`）至少是多少。
    public let minHostAPI: Int
    public let downloadURL: URL
    public let sha256: String

    public init(version: String, build: Int, minHostAPI: Int, downloadURL: URL, sha256: String) {
        self.version = version
        self.build = build
        self.minHostAPI = minHostAPI
        self.downloadURL = downloadURL
        self.sha256 = sha256
    }
}

/// 已安装或 App 自带的界面包是哪一版（`current.json` / `Resources/ui/build.json`）。
public struct UIPackageVersion: Codable, Equatable, Sendable {
    public let version: String
    public let build: Int

    public init(version: String, build: Int) {
        self.version = version
        self.build = build
    }

    /// 读 `{"version": "…", "build": N}`（多余字段忽略，如 bridge 返回的 `id`）；不合法返回 nil。
    public static func parse(_ data: Data) -> UIPackageVersion? {
        guard let value = try? JSONDecoder().decode(UIPackageVersion.self, from: data), value.build >= 0 else {
            return nil
        }
        return value
    }
}

/// 要不要下载 `latest.json` 里的界面包。
public enum UIPackageUpdateDecision: Equatable, Sendable {
    case install(UIPackageRelease)
    case skip(UIPackageSkipReason)
}

public enum UIPackageSkipReason: Equatable, Sendable {
    /// `latest.json` 没有 `ui` 段（或格式不对）。
    case noRelease
    /// 有 App 新版：等用户更新 App（新版 App 自带新界面），不单独换界面。
    case appUpdatePending
    /// 不比已安装的、也不比 App 自带的新。
    case notNewer
    /// 这个包需要更新的宿主（先更新 App）。
    case needsNewerHost
    /// 这个 build 装过、但没能正常画出来，被回滚了：不再自动装它。
    case previouslyRejected
}

public enum UIPackageUpdatePolicy {
    /// 宿主说的协议版本：界面包的 `minHostApi` 不能超过它。
    public static let hostAPI = SwitcherUIState.protocolVersion

    public static func decide(
        release: UIPackageRelease?,
        appUpdateAvailable: Bool,
        installedBuild: Int?,
        bundledBuild: Int?,
        rejectedBuild: Int?,
        hostAPI: Int = hostAPI
    ) -> UIPackageUpdateDecision {
        guard let release else { return .skip(.noRelease) }
        if appUpdateAvailable { return .skip(.appUpdatePending) }
        guard release.minHostAPI <= hostAPI else { return .skip(.needsNewerHost) }
        let current = max(installedBuild ?? -1, bundledBuild ?? -1)
        guard release.build > current else { return .skip(.notNewer) }
        guard release.build != rejectedBuild else { return .skip(.previouslyRejected) }
        return .install(release)
    }
}

// MARK: - 解析

/// `ui` 段的解析：任何一处不对都当作没有（不影响 App 本身的更新）。
struct UIPackageReleasePayload: Decodable {
    let release: UIPackageRelease

    enum CodingKeys: String, CodingKey {
        case version, build, minHostApi, downloadUrl, sha256
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(String.self, forKey: .version).trimmingCharacters(in: .whitespaces)
        let build = try container.decode(Int.self, forKey: .build)
        let minHostAPI = try container.decodeIfPresent(Int.self, forKey: .minHostApi) ?? 1
        let sha256 = try container.decode(String.self, forKey: .sha256)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !version.isEmpty, build >= 0, minHostAPI >= 0, Self.isSHA256(sha256) else {
            throw ManifestError.invalidField("ui")
        }
        let url = try SecureURL.parse(try container.decode(String.self, forKey: .downloadUrl), field: "ui.downloadUrl")
        release = UIPackageRelease(
            version: version, build: build, minHostAPI: minHostAPI, downloadURL: url, sha256: sha256
        )
    }

    private static func isSHA256(_ text: String) -> Bool {
        text.count == 64 && text.allSatisfy(\.isHexDigit)
    }
}
