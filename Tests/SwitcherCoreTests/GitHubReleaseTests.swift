import XCTest
@testable import SwitcherCore

final class GitHubReleaseTests: XCTestCase {
    private func assetURL(_ json: String) -> Result<URL, UpdateCheckError> {
        GitHubRelease.manifestAssetURL(in: Data(json.utf8))
    }

    func testFindsLatestJSONAmongAssets() {
        let json = """
        {"tag_name": "0.2.0", "name": "梭影 0.2.0", "draft": false, "assets": [
          {"name": "Suoying.zip", "browser_download_url": "https://github.com/yinerx/suoying/releases/download/0.2.0/Suoying.zip"},
          {"name": "latest.json", "size": 321, "browser_download_url": "https://github.com/yinerx/suoying/releases/download/0.2.0/latest.json"}
        ]}
        """
        XCTAssertEqual(assetURL(json),
                       .success(URL(string: "https://github.com/yinerx/suoying/releases/download/0.2.0/latest.json")!))
    }

    func testMissingAssetCannotDecideEvenWithNewerTag() {
        let json = #"{"tag_name": "99.0.0", "name": "99.0.0", "assets": [{"name": "Suoying.zip", "browser_download_url": "https://example.com/Suoying.zip"}]}"#
        XCTAssertEqual(assetURL(json), .failure(.noManifestInRelease))
        XCTAssertEqual(assetURL(#"{"assets": []}"#), .failure(.noManifestInRelease))
    }

    func testAssetNameMustMatchExactly() {
        let json = #"{"assets": [{"name": "latest.json.sig", "browser_download_url": "https://example.com/a"}, {"name": "Latest.JSON", "browser_download_url": "https://example.com/b"}]}"#
        XCTAssertEqual(assetURL(json), .failure(.noManifestInRelease))
    }

    func testToleratesIncompleteOtherAssets() {
        let json = #"{"assets": [{"id": 1}, {"name": "latest.json", "browser_download_url": "https://example.com/latest.json"}]}"#
        XCTAssertEqual(assetURL(json), .success(URL(string: "https://example.com/latest.json")!))
    }

    func testInsecureOrEmptyAssetURL() {
        XCTAssertEqual(assetURL(#"{"assets": [{"name": "latest.json", "browser_download_url": "http://example.com/latest.json"}]}"#),
                       .failure(.malformed(.insecureDownloadURL)))
        XCTAssertEqual(assetURL(#"{"assets": [{"name": "latest.json"}]}"#),
                       .failure(.malformed(.emptyDownloadURL)))
    }

    func testMalformedReleaseJSON() {
        XCTAssertEqual(assetURL("not json"), .failure(.malformed(.malformedJSON)))
        XCTAssertEqual(assetURL(#"{"message": "Not Found"}"#), .failure(.malformed(.malformedJSON)))
        XCTAssertEqual(assetURL(#"{"assets": "none"}"#), .failure(.malformed(.malformedJSON)))
    }
}
