import XCTest
@testable import SwitcherCore

final class UpdateInstallerTests: XCTestCase {
    private let appID = "io.github.yinerx.suoying"

    // MARK: 自动替换决策

    func testMatchWithMatchingBundleIDAndWritableDirAllowsReplace() {
        let decision = UpdateInstallPolicy.decide(
            signature: .match,
            currentBundleIdentifier: appID,
            candidateBundleIdentifier: appID,
            isTargetDirectoryWritable: true
        )
        XCTAssertEqual(decision, .replaceAndRelaunch)
    }

    func testUnverifiableAdHocWithMatchingBundleIDAndWritableDirAllowsReplace() {
        let decision = UpdateInstallPolicy.decide(
            signature: .unverifiable,
            currentBundleIdentifier: appID,
            candidateBundleIdentifier: appID,
            isTargetDirectoryWritable: true
        )
        XCTAssertEqual(decision, .replaceAndRelaunch)
    }

    func testSignatureMismatchIsRejected() {
        let mismatches: [SignatureMismatch] = [
            .candidateUnsigned,
            .differentIdentifier,
            .differentTeam,
            .requirementNotSatisfied
        ]
        for mismatch in mismatches {
            let decision = UpdateInstallPolicy.decide(
                signature: .mismatch(mismatch),
                currentBundleIdentifier: appID,
                candidateBundleIdentifier: appID,
                isTargetDirectoryWritable: true
            )
            XCTAssertEqual(decision, .reject(.signatureMismatch(mismatch)))
        }
    }

    func testSignatureMismatchTakesPrecedenceWhenDirectoryNotWritable() {
        let decision = UpdateInstallPolicy.decide(
            signature: .mismatch(.differentTeam),
            currentBundleIdentifier: appID,
            candidateBundleIdentifier: appID,
            isTargetDirectoryWritable: false
        )
        XCTAssertEqual(decision, .reject(.signatureMismatch(.differentTeam)))
    }

    func testBundleIdentifierMismatchIsRejected() {
        XCTAssertEqual(
            UpdateInstallPolicy.decide(
                signature: .match,
                currentBundleIdentifier: appID,
                candidateBundleIdentifier: "com.example.other",
                isTargetDirectoryWritable: true
            ),
            .reject(.bundleIdentifierMismatch)
        )
        XCTAssertEqual(
            UpdateInstallPolicy.decide(
                signature: .unverifiable,
                currentBundleIdentifier: appID,
                candidateBundleIdentifier: "com.example.other",
                isTargetDirectoryWritable: true
            ),
            .reject(.bundleIdentifierMismatch)
        )
        XCTAssertEqual(
            UpdateInstallPolicy.decide(
                signature: .unverifiable,
                currentBundleIdentifier: appID,
                candidateBundleIdentifier: "com.example.other",
                isTargetDirectoryWritable: false
            ),
            .reject(.bundleIdentifierMismatch)
        )
    }

    func testMissingOrEmptyBundleIdentifierIsRejected() {
        XCTAssertEqual(
            UpdateInstallPolicy.decide(
                signature: .unverifiable,
                currentBundleIdentifier: appID,
                candidateBundleIdentifier: nil,
                isTargetDirectoryWritable: true
            ),
            .reject(.bundleIdentifierMismatch)
        )
        XCTAssertEqual(
            UpdateInstallPolicy.decide(
                signature: .match,
                currentBundleIdentifier: appID,
                candidateBundleIdentifier: "   ",
                isTargetDirectoryWritable: true
            ),
            .reject(.bundleIdentifierMismatch)
        )
        XCTAssertEqual(
            UpdateInstallPolicy.decide(
                signature: .match,
                currentBundleIdentifier: nil,
                candidateBundleIdentifier: appID,
                isTargetDirectoryWritable: true
            ),
            .reject(.bundleIdentifierMismatch)
        )
    }

    func testUnwritableTargetDirectoryFallsBackToManualInstall() {
        XCTAssertEqual(
            UpdateInstallPolicy.decide(
                signature: .match,
                currentBundleIdentifier: appID,
                candidateBundleIdentifier: appID,
                isTargetDirectoryWritable: false
            ),
            .fallbackToManualInstall(.targetDirectoryNotWritable)
        )
        XCTAssertEqual(
            UpdateInstallPolicy.decide(
                signature: .unverifiable,
                currentBundleIdentifier: appID,
                candidateBundleIdentifier: appID,
                isTargetDirectoryWritable: false
            ),
            .fallbackToManualInstall(.targetDirectoryNotWritable)
        )
    }

    // MARK: 路径转义与安装脚本生成

    func testShellQuoteEscapesSingleQuotesAndMetacharacters() {
        XCTAssertEqual(
            UpdateInstallScript.shellQuote("/Applications/Suoying.app"),
            "'/Applications/Suoying.app'"
        )
        XCTAssertEqual(
            UpdateInstallScript.shellQuote("/Users/o'neil/Apps/Suoying.app"),
            "'/Users/o'\\''neil/Apps/Suoying.app'"
        )
        XCTAssertEqual(
            UpdateInstallScript.shellQuote("/Users/a'b 'c/$(whoami)/Suoying.app"),
            "'/Users/a'\\''b '\\''c/$(whoami)/Suoying.app'"
        )
    }

    func testInstallScriptIncludesQuotingBackupRollbackQuarantineAndOpen() {
        let script = UpdateInstallScript.make(
            pid: 4242,
            targetAppPath: "/Users/o'neil/My Apps/Suoying.app/",
            stagedAppPath: "/Users/o'neil/Library/Caches/Updates/5/extracted/Suoying.app",
            workDirectoryPath: "/Users/o'neil/Library/Caches/Updates/5/"
        )

        XCTAssertTrue(script.hasPrefix("#!/bin/bash\n"))
        XCTAssertTrue(script.hasSuffix("\n"))
        XCTAssertTrue(script.contains("PID=4242\n"))
        XCTAssertTrue(script.contains("TARGET='/Users/o'\\''neil/My Apps/Suoying.app'\n"))
        XCTAssertTrue(script.contains("BACKUP=\"${TARGET}.old\"\n"))
        XCTAssertTrue(script.contains("NEW='/Users/o'\\''neil/Library/Caches/Updates/5/extracted/Suoying.app'\n"))
        XCTAssertTrue(script.contains("WORK='/Users/o'\\''neil/Library/Caches/Updates/5'\n"))
        XCTAssertTrue(script.contains("kill -0 \"$PID\""))
        XCTAssertTrue(script.contains("mv \"$TARGET\" \"$BACKUP\""))
        XCTAssertTrue(script.contains("/usr/bin/ditto \"$NEW\" \"$TARGET\""))
        XCTAssertTrue(script.contains("mv \"$BACKUP\" \"$TARGET\""))
        XCTAssertTrue(script.contains("rm -rf \"$BACKUP\""))
        XCTAssertTrue(script.contains("/usr/bin/xattr -dr com.apple.quarantine \"$TARGET\""))
        XCTAssertTrue(script.contains("/usr/bin/open \"$TARGET\""))
        XCTAssertTrue(script.contains("rm -rf \"$WORK\""))
    }
}
