import Foundation
import XCTest
@testable import SwitcherCore

final class UIPackageReleaseParsingTests: XCTestCase {
    private let sampleSHA256 = String(repeating: "ab", count: 32)

    private func manifest(ui: String?) throws -> UpdateManifest {
        let uiField = ui.map { #", "ui": \#($0)"# } ?? ""
        let json = #"""
        {"versionCode": 8, "versionName": "0.0.8", "changelog": "",
         "downloadUrl": "https://example.com/Suoying.zip"\#(uiField)}
        """#
        return try UpdateManifest.parse(Data(json.utf8))
    }

    private func uiJSON(
        version: String = #""0.1.2""#, build: String = "3", minHostApi: String? = "1",
        url: String = #""https://example.com/ui-3/Suoying-UI.nshpkg""#, sha256: String? = nil
    ) -> String {
        var fields = [#""version": \#(version)"#, #""build": \#(build)"#, #""downloadUrl": \#(url)"#]
        fields.append(#""sha256": "\#(sha256 ?? sampleSHA256)""#)
        if let minHostApi { fields.append(#""minHostApi": \#(minHostApi)"#) }
        return "{" + fields.joined(separator: ", ") + "}"
    }

    func testParsesUISection() throws {
        let ui = try XCTUnwrap(try manifest(ui: uiJSON()).ui)
        XCTAssertEqual(ui.version, "0.1.2")
        XCTAssertEqual(ui.build, 3)
        XCTAssertEqual(ui.minHostAPI, 1)
        XCTAssertEqual(ui.downloadURL.absoluteString, "https://example.com/ui-3/Suoying-UI.nshpkg")
        XCTAssertEqual(ui.sha256, sampleSHA256)
    }

    /// 与 .github/workflows/ui-release.yml 里 jq 写出的形状一致。
    func testParsesManifestWrittenByUIReleaseWorkflow() throws {
        let json = #"""
        {"versionCode": 8, "versionName": "0.0.8", "changelog": "- x",
         "downloadUrl": "https://github.com/yinerx/suoying/releases/download/0.0.8/Suoying.zip", "sha256": "aa",
         "ui": {"version": "0.1.0", "build": 1, "minHostApi": 1,
                "downloadUrl": "https://github.com/yinerx/suoying/releases/download/ui-1/Suoying-UI.nshpkg",
                "sha256": "ff02bd7b5e20ae96c906c0c1bfa6ecc8190c0e34a0297249e6cf925b6481ca52"}}
        """#
        let manifest = try UpdateManifest.parse(Data(json.utf8))
        XCTAssertEqual(manifest.ui?.build, 1)
        XCTAssertEqual(manifest.ui?.downloadURL.lastPathComponent, "Suoying-UI.nshpkg")
    }

    func testMissingOrNullUISectionIsNil() throws {
        XCTAssertNil(try manifest(ui: nil).ui)
        XCTAssertNil(try manifest(ui: "null").ui)
    }

    func testMinHostApiDefaultsToOne() throws {
        XCTAssertEqual(try manifest(ui: uiJSON(minHostApi: nil)).ui?.minHostAPI, 1)
    }

    func testUppercaseHashIsNormalized() throws {
        XCTAssertEqual(try manifest(ui: uiJSON(sha256: sampleSHA256.uppercased())).ui?.sha256, sampleSHA256)
    }

    func testInvalidUISectionIsIgnoredWithoutBreakingTheAppUpdate() throws {
        let broken = [
            uiJSON(url: #""http://example.com/ui.nshpkg""#),
            uiJSON(url: #""""#),
            uiJSON(build: "-1"),
            uiJSON(build: #""three""#),
            uiJSON(version: #""""#),
            uiJSON(sha256: "abc"),
            uiJSON(sha256: String(repeating: "zz", count: 32)),
            #""not an object""#,
            "42",
        ]
        for ui in broken {
            let parsed = try manifest(ui: ui)
            XCTAssertNil(parsed.ui, ui)
            XCTAssertEqual(parsed.versionCode, 8, ui)
        }
    }
}

final class UIPackageUpdatePolicyTests: XCTestCase {
    private func release(build: Int = 5, minHostAPI: Int = 1) -> UIPackageRelease {
        UIPackageRelease(
            version: "0.1.\(build)", build: build, minHostAPI: minHostAPI,
            downloadURL: URL(string: "https://example.com/ui.nshpkg")!, sha256: String(repeating: "0", count: 64)
        )
    }

    private func decide(
        _ release: UIPackageRelease?, appUpdate: Bool = false, installed: Int? = nil, bundled: Int? = 2,
        rejected: Int? = nil, hostAPI: Int = 1
    ) -> UIPackageUpdateDecision {
        UIPackageUpdatePolicy.decide(
            release: release, appUpdateAvailable: appUpdate, installedBuild: installed,
            bundledBuild: bundled, rejectedBuild: rejected, hostAPI: hostAPI
        )
    }

    func testInstallsWhenNewerThanInstalledAndBundled() {
        XCTAssertEqual(decide(release(build: 5), installed: 4, bundled: 2), .install(release(build: 5)))
        XCTAssertEqual(decide(release(build: 3), installed: nil, bundled: 2), .install(release(build: 3)))
        XCTAssertEqual(decide(release(build: 0), installed: nil, bundled: nil), .install(release(build: 0)))
    }

    func testSkipsWhenNotNewer() {
        XCTAssertEqual(decide(release(build: 4), installed: 4), .skip(.notNewer))
        XCTAssertEqual(decide(release(build: 2), installed: nil, bundled: 2), .skip(.notNewer))
        XCTAssertEqual(decide(release(build: 3), installed: 1, bundled: 6), .skip(.notNewer))
    }

    func testNoReleaseIsSkipped() {
        XCTAssertEqual(decide(nil), .skip(.noRelease))
    }

    func testAppUpdateTakesPrecedence() {
        XCTAssertEqual(decide(release(build: 9), appUpdate: true), .skip(.appUpdatePending))
    }

    func testPackageNeedingNewerHostIsSkipped() {
        XCTAssertEqual(decide(release(build: 9, minHostAPI: 2), hostAPI: 1), .skip(.needsNewerHost))
        XCTAssertEqual(decide(release(build: 9, minHostAPI: 2), hostAPI: 2), .install(release(build: 9, minHostAPI: 2)))
    }

    func testRejectedBuildIsNotRetriedButANewerOneIs() {
        XCTAssertEqual(decide(release(build: 5), rejected: 5), .skip(.previouslyRejected))
        XCTAssertEqual(decide(release(build: 6), rejected: 5), .install(release(build: 6)))
    }

    func testHostAPIMatchesProtocolVersion() {
        XCTAssertEqual(UIPackageUpdatePolicy.hostAPI, SwitcherUIState.protocolVersion)
    }
}

final class UIPackageVersionTests: XCTestCase {
    func testParsesBridgeInfoAndIgnoresExtraFields() {
        let data = Data(#"{"id":"io.github.yinerx.suoying.ui","version":"0.1.0","build":4}"#.utf8)
        XCTAssertEqual(UIPackageVersion.parse(data), UIPackageVersion(version: "0.1.0", build: 4))
    }

    func testRejectsInvalid() {
        XCTAssertNil(UIPackageVersion.parse(Data(#"{"version":"0.1.0"}"#.utf8)))
        XCTAssertNil(UIPackageVersion.parse(Data(#"{"version":"0.1.0","build":-2}"#.utf8)))
        XCTAssertNil(UIPackageVersion.parse(Data("nope".utf8)))
    }

    func testRoundTrips() throws {
        let value = UIPackageVersion(version: "1.2.3", build: 7)
        XCTAssertEqual(UIPackageVersion.parse(try JSONEncoder().encode(value)), value)
    }
}
