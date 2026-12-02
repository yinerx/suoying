import XCTest
@testable import SwitcherCore

/// 假网络层：按 URL 返回预设响应，并记下所有请求。不发真实网络请求。
private final class FakeFetcher: UpdateFetching, @unchecked Sendable {
    enum Reply {
        case http(Int, String)
        case offline
    }

    struct Offline: Error {}

    private let lock = NSLock()
    private let replies: [URL: Reply]
    private var recorded: [UpdateHTTPRequest] = []

    init(_ replies: [URL: Reply]) {
        self.replies = replies
    }

    var requests: [UpdateHTTPRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func fetch(_ request: UpdateHTTPRequest) async throws -> UpdateHTTPResponse {
        switch record(request) {
        case .http(let status, let body)?: return UpdateHTTPResponse(statusCode: status, body: Data(body.utf8))
        case .offline?, nil: throw Offline()
        }
    }

    private func record(_ request: UpdateHTTPRequest) -> Reply? {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(request)
        return replies[request.url]
    }
}

final class UpdateCheckerTests: XCTestCase {
    private let endpoints = UpdateEndpoints(
        manifestURL: URL(string: "https://example.com/latest/download/latest.json")!,
        releaseAPIURL: URL(string: "https://api.example.com/releases/latest")!
    )
    private let assetURL = URL(string: "https://example.com/download/0.2.0/latest.json")!

    private func manifestJSON(code: Int) -> String {
        #"{"versionCode": \#(code), "versionName": "0.2.0", "changelog": "- 新功能", "downloadUrl": "https://example.com/download/0.2.0/Suoying.zip"}"#
    }

    private var releaseJSON: String {
        #"{"tag_name": "9.9.9", "assets": [{"name": "Suoying.zip", "browser_download_url": "https://example.com/x.zip"}, {"name": "latest.json", "browser_download_url": "\#(assetURL.absoluteString)"}]}"#
    }

    private func checker(_ fetcher: FakeFetcher) -> UpdateChecker {
        UpdateChecker(fetcher: fetcher, userAgent: "Suoying/0.1.0 (macOS)", endpoints: endpoints)
    }

    func testPrimarySuccessFindsUpdateWithoutTouchingFallback() async {
        let fetcher = FakeFetcher([endpoints.manifestURL: .http(200, manifestJSON(code: 2))])
        let result = await checker(fetcher).check(installedVersionCode: 1)
        guard case .success(.updateAvailable(let manifest)) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(manifest.versionCode, 2)
        XCTAssertEqual(fetcher.requests.map(\.url), [endpoints.manifestURL])
    }

    func testPrimarySuccessUpToDate() async {
        let fetcher = FakeFetcher([endpoints.manifestURL: .http(200, manifestJSON(code: 2))])
        let result = await checker(fetcher).check(installedVersionCode: 2)
        guard case .success(.upToDate) = result else { return XCTFail("\(result)") }
    }

    func testEveryRequestCarriesUserAgentAndAccept() async {
        let fetcher = FakeFetcher([
            endpoints.manifestURL: .offline,
            endpoints.releaseAPIURL: .http(200, releaseJSON),
            assetURL: .http(200, manifestJSON(code: 2))
        ])
        _ = await checker(fetcher).check(installedVersionCode: 1)
        XCTAssertEqual(fetcher.requests.count, 3)
        for request in fetcher.requests {
            XCTAssertEqual(request.headers["User-Agent"], "Suoying/0.1.0 (macOS)")
            XCTAssertFalse(request.headers["Accept"]?.isEmpty ?? true)
        }
        XCTAssertEqual(fetcher.requests[1].headers["Accept"], UpdateRequests.githubAPIAccept)
    }

    func testFallbackAfterNetworkErrorReadsLatestJSONAsset() async {
        let fetcher = FakeFetcher([
            endpoints.manifestURL: .offline,
            endpoints.releaseAPIURL: .http(200, releaseJSON),
            assetURL: .http(200, manifestJSON(code: 2))
        ])
        let result = await checker(fetcher).check(installedVersionCode: 1)
        guard case .success(.updateAvailable(let manifest)) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(manifest.versionName, "0.2.0")
        XCTAssertEqual(fetcher.requests.map(\.url), [endpoints.manifestURL, endpoints.releaseAPIURL, assetURL])
    }

    func testFallbackAfterRateLimitAndServerError() async {
        for status in [403, 429, 500, 503] {
            let fetcher = FakeFetcher([
                endpoints.manifestURL: .http(status, "busy"),
                endpoints.releaseAPIURL: .http(200, releaseJSON),
                assetURL: .http(200, manifestJSON(code: 1))
            ])
            let result = await checker(fetcher).check(installedVersionCode: 1)
            guard case .success(.upToDate) = result else { return XCTFail("\(status): \(result)") }
        }
    }

    func testNoFallbackFor404OrMalformedJSON() async {
        let notFound = FakeFetcher([endpoints.manifestURL: .http(404, "Not Found")])
        let result404 = await checker(notFound).check(installedVersionCode: 1)
        XCTAssertEqual(result404, .failure(.notPublished))
        XCTAssertEqual(notFound.requests.count, 1)

        let garbage = FakeFetcher([endpoints.manifestURL: .http(200, "<html></html>")])
        let resultGarbage = await checker(garbage).check(installedVersionCode: 1)
        XCTAssertEqual(resultGarbage, .failure(.malformed(.malformedJSON)))
        XCTAssertEqual(garbage.requests.count, 1)
    }

    func testBothSourcesRateLimitedReportsRateLimit() async {
        let fetcher = FakeFetcher([
            endpoints.manifestURL: .http(429, ""),
            endpoints.releaseAPIURL: .http(403, #"{"message": "API rate limit exceeded"}"#)
        ])
        let result = await checker(fetcher).check(installedVersionCode: 1)
        XCTAssertEqual(result, .failure(.rateLimited(statusCode: 429)))
    }

    func testFallbackWithoutManifestAssetCannotDecide() async {
        let fetcher = FakeFetcher([
            endpoints.manifestURL: .offline,
            endpoints.releaseAPIURL: .http(200, #"{"tag_name": "99.0.0", "name": "99.0.0", "assets": []}"#)
        ])
        let result = await checker(fetcher).check(installedVersionCode: 1)
        XCTAssertEqual(result, .failure(.noManifestInRelease))
    }

    func testOfflineEverywhere() async {
        let fetcher = FakeFetcher([:])
        let result = await checker(fetcher).check(installedVersionCode: 1)
        XCTAssertEqual(result, .failure(.network))
        XCTAssertEqual(fetcher.requests.count, 2)
    }

    func testEmptyUserAgentFallsBackToNonEmpty() async {
        let fetcher = FakeFetcher([endpoints.manifestURL: .http(200, manifestJSON(code: 2))])
        let blankChecker = UpdateChecker(fetcher: fetcher, userAgent: "   ", endpoints: endpoints)
        _ = await blankChecker.check(installedVersionCode: 1)
        XCTAssertEqual(fetcher.requests.first?.headers["User-Agent"], "Suoying/unknown (macOS)")
    }
}
