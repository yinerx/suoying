import Foundation
import SwitcherCore

/// 下载到本地临时文件的结果。
struct DownloadedFile: Sendable {
    let fileURL: URL
    let statusCode: Int
}

/// 把文件下载到本地。单独一个协议，方便以后替换 / 测试。
protocol UpdateFileDownloading: Sendable {
    func download(_ request: UpdateHTTPRequest) async throws -> DownloadedFile
}

/// 基于 URLSession 的网络层。没有设置 delegate，URLSession 默认自动跟随跳转
/// （`releases/latest/download/latest.json` 会 302 到 release-assets 的 CDN）。
struct URLSessionUpdateFetcher: UpdateFetching, UpdateFileDownloading {
    /// 两次收到数据之间最长等多久。
    static let requestTimeout: TimeInterval = 15
    /// 整个下载最长多久（安装包几 MB，留足余量）。
    static let resourceTimeout: TimeInterval = 10 * 60

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = Self.requestTimeout
        configuration.timeoutIntervalForResource = Self.resourceTimeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    func fetch(_ request: UpdateHTTPRequest) async throws -> UpdateHTTPResponse {
        let (data, response) = try await session.data(for: Self.urlRequest(request))
        return UpdateHTTPResponse(statusCode: try Self.statusCode(of: response), body: data)
    }

    /// 返回的临时文件要由调用方立刻移走。
    func download(_ request: UpdateHTTPRequest) async throws -> DownloadedFile {
        let (fileURL, response) = try await session.download(for: Self.urlRequest(request))
        do {
            return DownloadedFile(fileURL: fileURL, statusCode: try Self.statusCode(of: response))
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }
    }

    private static func urlRequest(_ request: UpdateHTTPRequest) -> URLRequest {
        var urlRequest = URLRequest(
            url: request.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout
        )
        urlRequest.httpMethod = "GET"
        for (field, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: field)
        }
        return urlRequest
    }

    private static func statusCode(of response: URLResponse) throws -> Int {
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return http.statusCode
    }
}
