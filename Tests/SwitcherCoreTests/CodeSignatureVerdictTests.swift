import XCTest
@testable import SwitcherCore

final class CodeSignatureVerdictTests: XCTestCase {
    private let developerID = CodeSigningSummary(
        identifier: "io.github.yinerx.suoying", teamIdentifier: "TEAM123456", isAdHoc: false
    )
    private let adHoc = CodeSigningSummary(identifier: "io.github.yinerx.suoying", teamIdentifier: nil, isAdHoc: true)
    /// 自签名「Suoying Signing」证书：有证书、没有 Team ID。
    private let selfSigned = CodeSigningSummary(
        identifier: "io.github.yinerx.suoying", teamIdentifier: nil, isAdHoc: false
    )

    private func verdict(
        current: CodeSigningSummary, candidate: CodeSigningSummary, satisfies: Bool = true
    ) -> SignatureVerdict {
        SignatureComparison.verdict(current: current, candidate: candidate, candidateSatisfiesCurrentRequirement: satisfies)
    }

    func testSameIdentityMatches() {
        XCTAssertEqual(verdict(current: developerID, candidate: developerID), .match)
    }

    func testAdHocCurrentBuildIsUnverifiable() {
        XCTAssertEqual(verdict(current: adHoc, candidate: developerID), .unverifiable)
        XCTAssertEqual(verdict(current: adHoc, candidate: adHoc), .unverifiable)
        XCTAssertEqual(verdict(current: .unsigned, candidate: developerID), .unverifiable)
    }

    func testSelfSignedSameCertificateMatches() {
        XCTAssertEqual(verdict(current: selfSigned, candidate: selfSigned), .match)
    }

    func testSelfSignedDifferentCertificateIsRejectedByRequirement() {
        XCTAssertEqual(verdict(current: selfSigned, candidate: selfSigned, satisfies: false),
                       .mismatch(.requirementNotSatisfied))
    }

    func testSelfSignedCurrentRejectsAdHocOrUnsignedCandidate() {
        XCTAssertEqual(verdict(current: selfSigned, candidate: adHoc), .mismatch(.candidateUnsigned))
        XCTAssertEqual(verdict(current: selfSigned, candidate: .unsigned), .mismatch(.candidateUnsigned))
    }

    func testSelfSignedCurrentLeavesTeamToRequirement() {
        // 当前没有 Team ID 时不比 Team；换成别人的证书由 designated requirement 拒绝。
        XCTAssertEqual(verdict(current: selfSigned, candidate: developerID, satisfies: false),
                       .mismatch(.requirementNotSatisfied))
    }

    func testTeamCurrentRejectsCandidateWithoutTeam() {
        XCTAssertEqual(verdict(current: developerID, candidate: selfSigned), .mismatch(.differentTeam))
    }

    func testUnsignedOrAdHocCandidateIsRejected() {
        XCTAssertEqual(verdict(current: developerID, candidate: .unsigned), .mismatch(.candidateUnsigned))
        XCTAssertEqual(verdict(current: developerID, candidate: adHoc), .mismatch(.candidateUnsigned))
    }

    func testDifferentIdentifierOrTeamIsRejected() {
        let otherApp = CodeSigningSummary(identifier: "com.example.other", teamIdentifier: "TEAM123456", isAdHoc: false)
        XCTAssertEqual(verdict(current: developerID, candidate: otherApp), .mismatch(.differentIdentifier))
        let otherTeam = CodeSigningSummary(identifier: "io.github.yinerx.suoying", teamIdentifier: "EVIL000000", isAdHoc: false)
        XCTAssertEqual(verdict(current: developerID, candidate: otherTeam), .mismatch(.differentTeam))
    }

    func testRequirementFailureIsRejectedEvenIfSummaryMatches() {
        XCTAssertEqual(verdict(current: developerID, candidate: developerID, satisfies: false),
                       .mismatch(.requirementNotSatisfied))
    }

    func testEmptyIdentifierOrTeamTreatedAsMissing() {
        let emptyTeam = CodeSigningSummary(identifier: "io.github.yinerx.suoying", teamIdentifier: "", isAdHoc: false)
        XCTAssertEqual(verdict(current: emptyTeam, candidate: selfSigned), .match)
        XCTAssertEqual(verdict(current: developerID, candidate: emptyTeam), .mismatch(.differentTeam))
        let emptyID = CodeSigningSummary(identifier: "", teamIdentifier: "TEAM123456", isAdHoc: false)
        XCTAssertEqual(verdict(current: developerID, candidate: emptyID), .mismatch(.candidateUnsigned))
    }

    func testRequirementClosureSkippedWhenUnverifiable() {
        var called = false
        func evaluateRequirement() -> Bool {
            called = true
            return false
        }
        let result = SignatureComparison.verdict(
            current: adHoc,
            candidate: developerID,
            candidateSatisfiesCurrentRequirement: evaluateRequirement()
        )
        XCTAssertEqual(result, .unverifiable)
        XCTAssertFalse(called)
    }
}
