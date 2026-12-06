import Foundation

/// 一次 GET 请求。头部里一定有非空 User-Agent。
public struct UpdateHTTPRequest: Equatable, Sendable {
    public let url: URL
    public let headers: [String: String]

    public init(url: URL, headers: [String: String]) {
        self.url = url
        self.headers = headers
    }
}

/// 跟随跳转之后的最终响应。
public struct UpdateHTTPResponse: Equatable, Sendable {
    public let statusCode: Int
    public let body: Data

    public init(statusCode: Int, body: Data) {
        self.statusCode = statusCode
        self.body = body
    }
}

/// 网络层。App 里是 URLSession 实现，测试里是假实现。
public protocol UpdateFetching: Sendable {
    /// 发 GET 并跟随跳转，返回最终响应（任何状态码都正常返回）。
    /// 连不上、超时等传输层失败直接抛错。
    func fetch(_ request: UpdateHTTPRequest) async throws -> UpdateHTTPResponse
}

/// 更新信息从哪里读。
public struct UpdateEndpoints: Equatable, Sendable {
    /// 主源：最新发布的 `latest.json`（普通文件下载，会 302 到 CDN）。
    public let manifestURL: URL
    /// 备用：GitHub REST API 的最新发布，从 `assets` 里找 `latest.json`。
    public let releaseAPIURL: URL

    public init(manifestURL: URL, releaseAPIURL: URL) {
        self.manifestURL = manifestURL
        self.releaseAPIURL = releaseAPIURL
    }

    public static let manifestAssetName = "latest.json"

    public static let suoying = UpdateEndpoints(
        manifestURL: URL(string: "https://github.com/yinerx/suoying-release/releases/latest/download/latest.json")!,
        releaseAPIURL: URL(string: "https://api.github.com/repos/yinerx/suoying-release/releases/latest")!
    )
}

/// 请求头。
public enum UpdateRequests {
    public static let manifestAccept = "application/json, application/octet-stream;q=0.9, */*;q=0.8"
    public static let githubAPIAccept = "application/vnd.github+json"
    public static let githubAPIVersion = "2022-11-28"
    public static let downloadAccept = "application/zip, application/octet-stream;q=0.9, */*;q=0.8"

    /// `Suoying/<versionName> (macOS)`；读不到版本名时用 unknown，保证非空。
    public static func userAgent(versionName: String?) -> String {
        let trimmed = versionName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return "Suoying/\(trimmed.isEmpty ? "unknown" : trimmed) (macOS)"
    }

    public static func manifest(_ url: URL, userAgent: String) -> UpdateHTTPRequest {
        UpdateHTTPRequest(url: url, headers: ["User-Agent": userAgent, "Accept": manifestAccept])
    }

    public static func releaseAPI(_ url: URL, userAgent: String) -> UpdateHTTPRequest {
        UpdateHTTPRequest(url: url, headers: [
            "User-Agent": userAgent, "Accept": githubAPIAccept, "X-GitHub-Api-Version": githubAPIVersion
        ])
    }

    public static func download(_ url: URL, userAgent: String) -> UpdateHTTPRequest {
        UpdateHTTPRequest(url: url, headers: ["User-Agent": userAgent, "Accept": downloadAccept])
    }
}

/// 检查更新：先读主源；失败且属于可重试类（网络 / 403 / 429 / 5xx）才试备用接口。
public struct UpdateChecker: Sendable {
    private let fetcher: any UpdateFetching
    private let userAgent: String
    private let endpoints: UpdateEndpoints

    public init(fetcher: any UpdateFetching, userAgent: String, endpoints: UpdateEndpoints = .suoying) {
        self.fetcher = fetcher
        let trimmed = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        self.userAgent = trimmed.isEmpty ? UpdateRequests.userAgent(versionName: nil) : trimmed
        self.endpoints = endpoints
    }

    public func check(installedVersionCode: Int) async -> Result<UpdateCheckOutcome, UpdateCheckError> {
        let latest = await fetchLatestManifest()
        return latest.map { UpdateCheckOutcome(manifest: $0, installedVersionCode: installedVersionCode) }
    }

    public func fetchLatestManifest() async -> Result<UpdateManifest, UpdateCheckError> {
        let primary = await fetchManifest(at: endpoints.manifestURL)
        guard case .failure(let primaryError) = primary, primaryError.allowsFallback else { return primary }
        let fallback = await fetchViaReleaseAPI()
        guard case .failure(let fallbackError) = fallback else { return fallback }
        return .failure(UpdateCheckError.preferred(primary: primaryError, fallback: fallbackError))
    }

    private func fetchManifest(at url: URL) async -> Result<UpdateManifest, UpdateCheckError> {
        let body = await get(UpdateRequests.manifest(url, userAgent: userAgent))
        return body.flatMap(Self.decodeManifest)
    }

    /// 备用：API 只用来找到 `latest.json` 附件的地址，再按同样的规则读它；不看 tag_name / name。
    private func fetchViaReleaseAPI() async -> Result<UpdateManifest, UpdateCheckError> {
        let release = await get(UpdateRequests.releaseAPI(endpoints.releaseAPIURL, userAgent: userAgent))
        switch release.flatMap({ GitHubRelease.manifestAssetURL(in: $0) }) {
        case .failure(let error): return .failure(error)
        case .success(let url): return await fetchManifest(at: url)
        }
    }

    private func get(_ request: UpdateHTTPRequest) async -> Result<Data, UpdateCheckError> {
        let response: UpdateHTTPResponse
        do {
            response = try await fetcher.fetch(request)
        } catch {
            return .failure(.network)
        }
        if let error = UpdateCheckError.classify(statusCode: response.statusCode) { return .failure(error) }
        return .success(response.body)
    }

    private static func decodeManifest(_ data: Data) -> Result<UpdateManifest, UpdateCheckError> {
        do {
            return .success(try UpdateManifest.parse(data))
        } catch let error as ManifestError {
            return .failure(.malformed(error))
        } catch {
            return .failure(.malformed(.malformedJSON))
        }
    }
}

/// 备用接口 `GET /repos/{owner}/{repo}/releases/latest` 的响应。只关心 `assets`。
public enum GitHubRelease {
    private struct Payload: Decodable {
        struct Asset: Decodable {
            let name: String?
            let browserDownloadURL: String?

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }

        let assets: [Asset]
    }

    /// 找到名为 `latest.json` 的附件，返回它的 `browser_download_url`（必须是 https）。
    /// 没有这个附件：`.noManifestInRelease`（无法判断，不拿 tag 名比版本）。
    public static func manifestAssetURL(
        in data: Data, assetName: String = UpdateEndpoints.manifestAssetName
    ) -> Result<URL, UpdateCheckError> {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            return .failure(.malformed(.malformedJSON))
        }
        guard let asset = payload.assets.first(where: { $0.name == assetName }) else {
            return .failure(.noManifestInRelease)
        }
        do {
            return .success(try SecureURL.parse(asset.browserDownloadURL ?? "", field: "browser_download_url"))
        } catch let error as ManifestError {
            return .failure(.malformed(error))
        } catch {
            return .failure(.malformed(.malformedJSON))
        }
    }
}
