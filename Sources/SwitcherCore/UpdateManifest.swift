import Foundation

/// Release 上挂的 `latest.json`：有没有新版、新版去哪里下。
///
/// 示例：
/// ```json
/// {
///   "versionCode": 2,
///   "versionName": "0.0.2",
///   "changelog": "- 修复……",
///   "downloadUrl": "https://github.com/yinerx/suoying/releases/download/0.0.2/Suoying.zip",
///   "sha256": "…", "minimumSystemVersion": "26.0", "publishedAt": "2026-12-01T08:00:00Z",
///   "ui": { … }   // 可选：只换界面的 nsh 签名包，见 UIPackageRelease
/// }
/// ```
public struct UpdateManifest: Equatable, Sendable {
    /// 整数版本号（CFBundleVersion）。判断新旧只看它。
    public let versionCode: Int
    /// 给人看的版本名（CFBundleShortVersionString），不参与比较。
    public let versionName: String
    public let changelog: String
    /// 安装包地址，一定是 https。下载就用它，不自己拼地址。
    public let downloadURL: URL
    /// 可选：安装包的 SHA-256（十六进制）。
    public let sha256: String?
    public let minimumSystemVersion: String?
    public let publishedAt: String?
    /// 可选：单独发布的界面包。格式不对时为 nil，不影响 App 更新。
    public let ui: UIPackageRelease?

    public init(
        versionCode: Int, versionName: String, changelog: String, downloadURL: URL,
        sha256: String? = nil, minimumSystemVersion: String? = nil, publishedAt: String? = nil,
        ui: UIPackageRelease? = nil
    ) {
        self.versionCode = versionCode
        self.versionName = versionName
        self.changelog = changelog
        self.downloadURL = downloadURL
        self.sha256 = sha256
        self.minimumSystemVersion = minimumSystemVersion
        self.publishedAt = publishedAt
        self.ui = ui
    }
}

/// `latest.json` 哪里不对。
public enum ManifestError: Error, Equatable, Sendable {
    /// 不是 JSON，或者顶层不是对象。
    case malformedJSON
    /// 必填字段缺失或为 null。
    case missingField(String)
    /// 字段类型不对或取值不合法。
    case invalidField(String)
    /// `downloadUrl` 是空字符串。
    case emptyDownloadURL
    /// `downloadUrl` 不是 https。
    case insecureDownloadURL
}

extension UpdateManifest {
    /// 解析 `latest.json`。多余字段忽略；`versionCode` 接受整数，也接受数字字符串。
    /// 可选字段（sha256 等）类型不对时当作没有。只抛 `ManifestError`。
    public static func parse(_ data: Data) throws -> UpdateManifest {
        do {
            return try JSONDecoder().decode(ManifestPayload.self, from: data).manifest
        } catch let error as ManifestError {
            throw error
        } catch {
            throw ManifestError.malformedJSON
        }
    }
}

/// 下载地址的校验：能解析、是 https、有主机名。`field` 用于报错。
enum SecureURL {
    static func parse(_ text: String, field: String) throws -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ManifestError.emptyDownloadURL }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else {
            throw ManifestError.invalidField(field)
        }
        guard scheme == "https" else { throw ManifestError.insecureDownloadURL }
        guard let host = url.host(), !host.isEmpty else { throw ManifestError.invalidField(field) }
        return url
    }
}

private struct ManifestPayload: Decodable {
    let manifest: UpdateManifest

    enum CodingKeys: String, CodingKey {
        case versionCode, versionName, changelog, downloadUrl, sha256, minimumSystemVersion, publishedAt, ui
    }

    init(from decoder: Decoder) throws {
        let fields = ManifestFields(container: try decoder.container(keyedBy: CodingKeys.self))
        manifest = UpdateManifest(
            versionCode: try fields.versionCode(),
            versionName: try fields.nonEmptyString(.versionName),
            changelog: try fields.requiredString(.changelog),
            downloadURL: try SecureURL.parse(
                try fields.requiredString(.downloadUrl), field: CodingKeys.downloadUrl.stringValue
            ),
            sha256: fields.optionalString(.sha256),
            minimumSystemVersion: fields.optionalString(.minimumSystemVersion),
            publishedAt: fields.optionalString(.publishedAt),
            ui: fields.uiRelease()
        )
    }
}

/// 逐个字段取值，把 DecodingError 换成说得清的 `ManifestError`。
private struct ManifestFields {
    typealias Key = ManifestPayload.CodingKeys
    let container: KeyedDecodingContainer<Key>

    /// 有这个键且不是 null。
    func isPresent(_ key: Key) -> Bool {
        guard container.contains(key) else { return false }
        return (try? container.decodeNil(forKey: key)) == false
    }

    func requiredString(_ key: Key) throws -> String {
        guard isPresent(key) else { throw ManifestError.missingField(key.stringValue) }
        guard let value = try? container.decode(String.self, forKey: key) else {
            throw ManifestError.invalidField(key.stringValue)
        }
        return value
    }

    func nonEmptyString(_ key: Key) throws -> String {
        let value = try requiredString(key).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw ManifestError.invalidField(key.stringValue) }
        return value
    }

    func optionalString(_ key: Key) -> String? {
        guard isPresent(key), let value = try? container.decode(String.self, forKey: key) else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// `ui` 段：缺失、null 或任何字段不对都返回 nil。
    func uiRelease() -> UIPackageRelease? {
        guard isPresent(.ui) else { return nil }
        return (try? container.decode(UIPackageReleasePayload.self, forKey: .ui))?.release
    }

    /// 整数，或者内容是整数的字符串（容忍 `"2"`）；不接受负数和小数。
    func versionCode() throws -> Int {
        let key = Key.versionCode
        guard isPresent(key) else { throw ManifestError.missingField(key.stringValue) }
        if let number = try? container.decode(Int.self, forKey: key), number >= 0 {
            return number
        }
        if let text = try? container.decode(String.self, forKey: key),
           let number = UpdateVersion.code(fromBundleVersion: text) {
            return number
        }
        throw ManifestError.invalidField(key.stringValue)
    }
}
