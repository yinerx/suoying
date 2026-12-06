import XCTest
@testable import SwitcherCore

final class UpdatePolicyTests: XCTestCase {
    private func manifest(code: Int, name: String = "1.0.0") -> UpdateManifest {
        UpdateManifest(
            versionCode: code, versionName: name, changelog: "",
            downloadURL: URL(string: "https://example.com/Suoying.zip")!
        )
    }

    // MARK: 版本比较

    func testOnlyLargerVersionCodeIsNewer() {
        XCTAssertTrue(UpdateVersion.isNewer(manifest(code: 5), thanInstalled: 4))
        XCTAssertFalse(UpdateVersion.isNewer(manifest(code: 4), thanInstalled: 4))
        XCTAssertFalse(UpdateVersion.isNewer(manifest(code: 3), thanInstalled: 4))
    }

    func testVersionNameDoesNotParticipate() {
        // versionName 更大但 versionCode 更小：不是新版。
        XCTAssertEqual(UpdateCheckOutcome(manifest: manifest(code: 1, name: "9.9.9"), installedVersionCode: 2),
                       .upToDate(manifest(code: 1, name: "9.9.9")))
        // versionName 更小但 versionCode 更大：是新版。
        XCTAssertEqual(UpdateCheckOutcome(manifest: manifest(code: 3, name: "0.0.1"), installedVersionCode: 2),
                       .updateAvailable(manifest(code: 3, name: "0.0.1")))
    }

    func testBundleVersionParsing() {
        XCTAssertEqual(UpdateVersion.code(fromBundleVersion: "1"), 1)
        XCTAssertEqual(UpdateVersion.code(fromBundleVersion: " 12\n"), 12)
        XCTAssertNil(UpdateVersion.code(fromBundleVersion: "1.2"))
        XCTAssertNil(UpdateVersion.code(fromBundleVersion: "-3"))
        XCTAssertNil(UpdateVersion.code(fromBundleVersion: ""))
        XCTAssertNil(UpdateVersion.code(fromBundleVersion: nil))
    }

    // MARK: 错误分类

    func testStatusCodeClassification() {
        XCTAssertNil(UpdateCheckError.classify(statusCode: 200))
        XCTAssertNil(UpdateCheckError.classify(statusCode: 204))
        XCTAssertEqual(UpdateCheckError.classify(statusCode: 403), .rateLimited(statusCode: 403))
        XCTAssertEqual(UpdateCheckError.classify(statusCode: 429), .rateLimited(statusCode: 429))
        XCTAssertEqual(UpdateCheckError.classify(statusCode: 404), .notPublished)
        XCTAssertEqual(UpdateCheckError.classify(statusCode: 500), .httpStatus(500))
        XCTAssertEqual(UpdateCheckError.classify(statusCode: 401), .httpStatus(401))
        XCTAssertEqual(UpdateCheckError.classify(statusCode: 304), .httpStatus(304))
    }

    func testOnlyTransientErrorsAllowFallback() {
        XCTAssertTrue(UpdateCheckError.network.allowsFallback)
        XCTAssertTrue(UpdateCheckError.rateLimited(statusCode: 403).allowsFallback)
        XCTAssertTrue(UpdateCheckError.rateLimited(statusCode: 429).allowsFallback)
        XCTAssertTrue(UpdateCheckError.httpStatus(502).allowsFallback)
        XCTAssertFalse(UpdateCheckError.httpStatus(400).allowsFallback)
        XCTAssertFalse(UpdateCheckError.notPublished.allowsFallback)
        XCTAssertFalse(UpdateCheckError.malformed(.malformedJSON).allowsFallback)
        XCTAssertFalse(UpdateCheckError.noManifestInRelease.allowsFallback)
    }

    func testPreferredErrorWhenBothSourcesFail() {
        XCTAssertEqual(UpdateCheckError.preferred(primary: .network, fallback: .network), .network)
        XCTAssertEqual(UpdateCheckError.preferred(primary: .httpStatus(503), fallback: .rateLimited(statusCode: 403)),
                       .httpStatus(503))
        XCTAssertEqual(UpdateCheckError.preferred(primary: .network, fallback: .noManifestInRelease), .noManifestInRelease)
        XCTAssertEqual(UpdateCheckError.preferred(primary: .rateLimited(statusCode: 429), fallback: .notPublished),
                       .notPublished)
    }

    // MARK: 频率

    func testScheduleIsDue() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(UpdateSchedule.isDue(lastCheck: nil, now: now))
        XCTAssertFalse(UpdateSchedule.isDue(lastCheck: now, now: now))
        XCTAssertFalse(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-5 * 3600), now: now))
        XCTAssertTrue(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-6 * 3600), now: now))
        XCTAssertTrue(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-30 * 24 * 3600), now: now))
    }

    /// 启动时不看上次检查的时间：重启就会查（刚查过也查）。
    func testScheduleLaunchIsAlwaysDue() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(UpdateSchedule.isDue(.launch, lastCheck: now, now: now))
        XCTAssertTrue(UpdateSchedule.isDue(.launch, lastCheck: now.addingTimeInterval(-60), now: now))
        XCTAssertTrue(UpdateSchedule.isDue(.launch, lastCheck: nil, now: now))
        XCTAssertFalse(UpdateSchedule.isDue(.periodic, lastCheck: now.addingTimeInterval(-60), now: now))
    }

    func testScheduleClockMovedBackwardsIsDue() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(3600), now: now))
    }

    func testScheduleCustomInterval() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-61), now: now, interval: 60))
        XCTAssertFalse(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-59), now: now, interval: 60))
    }

    // MARK: 自动提示只弹一次

    func testPromptPolicy() {
        XCTAssertTrue(UpdatePromptPolicy.shouldPromptAutomatically(for: manifest(code: 5), dismissedVersionCode: nil))
        XCTAssertFalse(UpdatePromptPolicy.shouldPromptAutomatically(for: manifest(code: 5), dismissedVersionCode: 5))
        XCTAssertFalse(UpdatePromptPolicy.shouldPromptAutomatically(for: manifest(code: 4), dismissedVersionCode: 5))
        XCTAssertTrue(UpdatePromptPolicy.shouldPromptAutomatically(for: manifest(code: 6), dismissedVersionCode: 5))
    }

    // MARK: 校验和 / User-Agent

    func testChecksum() {
        XCTAssertEqual(UpdateChecksum.verify(expected: nil, actualHex: "ab"), .notProvided)
        XCTAssertEqual(UpdateChecksum.verify(expected: "  ", actualHex: "ab"), .notProvided)
        XCTAssertEqual(UpdateChecksum.verify(expected: "AB12", actualHex: "ab12"), .match)
        XCTAssertEqual(UpdateChecksum.verify(expected: "ab12", actualHex: "ab13"), .mismatch)
    }

    func testUserAgentIsNeverEmpty() {
        XCTAssertEqual(UpdateRequests.userAgent(versionName: "0.0.2"), "Suoying/0.0.2 (macOS)")
        XCTAssertEqual(UpdateRequests.userAgent(versionName: nil), "Suoying/unknown (macOS)")
        XCTAssertEqual(UpdateRequests.userAgent(versionName: " "), "Suoying/unknown (macOS)")
    }

    func testDownloadRequestCarriesHeadersAndDefaultEndpointsMatchSpec() {
        let downloadURL = URL(string: "https://github.com/yinerx/suoying/releases/download/0.0.2/Suoying.zip")!
        let request = UpdateRequests.download(downloadURL, userAgent: "Suoying/0.0.2 (macOS)")
        XCTAssertEqual(request.url, downloadURL)
        XCTAssertEqual(request.headers["User-Agent"], "Suoying/0.0.2 (macOS)")
        XCTAssertEqual(request.headers["Accept"], UpdateRequests.downloadAccept)

        XCTAssertEqual(
            UpdateEndpoints.suoying.manifestURL.absoluteString,
            "https://github.com/yinerx/suoying-release/releases/latest/download/latest.json"
        )
        XCTAssertEqual(
            UpdateEndpoints.suoying.releaseAPIURL.absoluteString,
            "https://api.github.com/repos/yinerx/suoying-release/releases/latest"
        )
    }
}
