import XCTest
@testable import SwitcherCore

final class UpdateManifestTests: XCTestCase {
    private func parse(_ json: String) throws -> UpdateManifest {
        try UpdateManifest.parse(Data(json.utf8))
    }

    private func assertError(_ json: String, _ expected: ManifestError, line: UInt = #line) {
        XCTAssertThrowsError(try parse(json), line: line) { error in
            XCTAssertEqual(error as? ManifestError, expected, line: line)
        }
    }

    private let validURL = "https://github.com/yinerx/suoying/releases/download/0.1.1/Suoying.zip"

    func testParsesCompleteManifest() throws {
        let manifest = try parse("""
        {"versionCode": 2, "versionName": "0.1.1", "changelog": "- 修复 \\"引号\\"\\n- 第二行",
         "downloadUrl": "\(validURL)", "sha256": "ABC123", "minimumSystemVersion": "26.0",
         "publishedAt": "2026-12-01T08:00:00Z"}
        """)
        XCTAssertEqual(manifest, UpdateManifest(
            versionCode: 2, versionName: "0.1.1", changelog: "- 修复 \"引号\"\n- 第二行",
            downloadURL: URL(string: validURL)!, sha256: "ABC123", minimumSystemVersion: "26.0",
            publishedAt: "2026-12-01T08:00:00Z"
        ))
    }

    func testIgnoresUnknownFields() throws {
        let manifest = try parse("""
        {"versionCode": 3, "versionName": "0.2.0", "changelog": "", "downloadUrl": "\(validURL)",
         "channel": "stable", "extra": {"nested": [1, 2]}}
        """)
        XCTAssertEqual(manifest.versionCode, 3)
        XCTAssertEqual(manifest.changelog, "")
        XCTAssertNil(manifest.sha256)
    }

    func testAcceptsNumericStringVersionCode() throws {
        let plain = try parse(#"{"versionCode": "42", "versionName": "1", "changelog": "", "downloadUrl": "\#(validURL)"}"#)
        XCTAssertEqual(plain.versionCode, 42)
        let padded = try parse(#"{"versionCode": " 7 ", "versionName": "1", "changelog": "", "downloadUrl": "\#(validURL)"}"#)
        XCTAssertEqual(padded.versionCode, 7)
    }

    func testMissingFields() {
        assertError(#"{"versionName": "1", "changelog": "", "downloadUrl": "\#(validURL)"}"#, .missingField("versionCode"))
        assertError(#"{"versionCode": 1, "changelog": "", "downloadUrl": "\#(validURL)"}"#, .missingField("versionName"))
        assertError(#"{"versionCode": 1, "versionName": "1", "downloadUrl": "\#(validURL)"}"#, .missingField("changelog"))
        assertError(#"{"versionCode": 1, "versionName": "1", "changelog": ""}"#, .missingField("downloadUrl"))
    }

    func testNullCountsAsMissing() {
        assertError(#"{"versionCode": null, "versionName": "1", "changelog": "", "downloadUrl": "\#(validURL)"}"#,
                    .missingField("versionCode"))
        assertError(#"{"versionCode": 1, "versionName": "1", "changelog": "", "downloadUrl": null}"#,
                    .missingField("downloadUrl"))
    }

    func testWrongTypes() {
        assertError(#"{"versionCode": "abc", "versionName": "1", "changelog": "", "downloadUrl": "\#(validURL)"}"#,
                    .invalidField("versionCode"))
        assertError(#"{"versionCode": [3], "versionName": "1", "changelog": "", "downloadUrl": "\#(validURL)"}"#,
                    .invalidField("versionCode"))
        assertError(#"{"versionCode": 1.5, "versionName": "1", "changelog": "", "downloadUrl": "\#(validURL)"}"#,
                    .invalidField("versionCode"))
        assertError(#"{"versionCode": 1, "versionName": 5, "changelog": "", "downloadUrl": "\#(validURL)"}"#,
                    .invalidField("versionName"))
        assertError(#"{"versionCode": 1, "versionName": "1", "changelog": {}, "downloadUrl": "\#(validURL)"}"#,
                    .invalidField("changelog"))
        assertError(#"{"versionCode": 1, "versionName": "1", "changelog": "", "downloadUrl": 12}"#,
                    .invalidField("downloadUrl"))
    }

    func testRejectsNegativeVersionCodeAndEmptyVersionName() {
        assertError(#"{"versionCode": -1, "versionName": "1", "changelog": "", "downloadUrl": "\#(validURL)"}"#,
                    .invalidField("versionCode"))
        assertError(#"{"versionCode": "-1", "versionName": "1", "changelog": "", "downloadUrl": "\#(validURL)"}"#,
                    .invalidField("versionCode"))
        assertError(#"{"versionCode": 1, "versionName": "  ", "changelog": "", "downloadUrl": "\#(validURL)"}"#,
                    .invalidField("versionName"))
    }

    func testEmptyDownloadURL() {
        assertError(#"{"versionCode": 1, "versionName": "1", "changelog": "", "downloadUrl": ""}"#, .emptyDownloadURL)
        assertError(#"{"versionCode": 1, "versionName": "1", "changelog": "", "downloadUrl": "   "}"#, .emptyDownloadURL)
    }

    func testDownloadURLMustBeHTTPS() {
        for url in ["http://example.com/Suoying.zip", "ftp://example.com/Suoying.zip", "file:///tmp/Suoying.zip"] {
            assertError(#"{"versionCode": 1, "versionName": "1", "changelog": "", "downloadUrl": "\#(url)"}"#,
                        .insecureDownloadURL)
        }
    }

    func testDownloadURLWithoutSchemeOrHostIsInvalid() {
        assertError(#"{"versionCode": 1, "versionName": "1", "changelog": "", "downloadUrl": "Suoying.zip"}"#,
                    .invalidField("downloadUrl"))
        assertError(#"{"versionCode": 1, "versionName": "1", "changelog": "", "downloadUrl": "https://"}"#,
                    .invalidField("downloadUrl"))
    }

    func testUppercaseHTTPSSchemeAccepted() throws {
        let manifest = try parse(#"{"versionCode": 1, "versionName": "1", "changelog": "", "downloadUrl": "HTTPS://example.com/a.zip"}"#)
        XCTAssertEqual(manifest.downloadURL.host(), "example.com")
    }

    func testNotJSON() {
        assertError("<html>Not Found</html>", .malformedJSON)
        assertError("", .malformedJSON)
        assertError("[1, 2, 3]", .malformedJSON)
        assertError(#""latest""#, .malformedJSON)
    }

    func testOptionalFieldsOfWrongTypeAreIgnored() throws {
        let manifest = try parse("""
        {"versionCode": 1, "versionName": "1", "changelog": "", "downloadUrl": "\(validURL)",
         "sha256": 123, "minimumSystemVersion": null, "publishedAt": ""}
        """)
        XCTAssertNil(manifest.sha256)
        XCTAssertNil(manifest.minimumSystemVersion)
        XCTAssertNil(manifest.publishedAt)
    }
}
