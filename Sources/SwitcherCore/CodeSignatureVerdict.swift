/// 代码签名的摘要。App 层用 Security.framework 读出来，这里只做判断。
public struct CodeSigningSummary: Equatable, Sendable {
    /// 签名标识（通常等于 Bundle ID）；没签名为 nil。
    public let identifier: String?
    /// Team ID；ad-hoc / 未签名 / 自签名证书为 nil。
    public let teamIdentifier: String?
    /// ad-hoc 签名（`codesign -s -`）：没有证书，每次构建身份都不同。
    public let isAdHoc: Bool

    public init(identifier: String?, teamIdentifier: String?, isAdHoc: Bool) {
        self.identifier = identifier
        self.teamIdentifier = teamIdentifier
        self.isAdHoc = isAdHoc
    }

    public static let unsigned = CodeSigningSummary(identifier: nil, teamIdentifier: nil, isAdHoc: false)

    var isSigned: Bool { !(identifier ?? "").isEmpty }
    var hasTeam: Bool { !(teamIdentifier ?? "").isEmpty }
    /// 用证书签名（Developer ID / Apple Development / 自签名「Suoying Signing」）的稳定身份：
    /// designated requirement 绑定证书而不是 cdhash，重新构建后身份不变。自签名证书没有 Team ID。
    var hasStableIdentity: Bool { isSigned && !isAdHoc }
}

/// 新包为什么和当前 App 的签名对不上。
public enum SignatureMismatch: Equatable, Sendable {
    case candidateUnsigned
    case differentIdentifier
    case differentTeam
    /// 新包签名无效（被改过），或不满足当前 App 的指定要求（designated requirement）。
    case requirementNotSatisfied
}

public enum SignatureVerdict: Equatable, Sendable {
    /// 与当前运行的 App 是同一签名身份，可以覆盖安装。
    case match
    /// 当前 App 是 ad-hoc 签名或未签名的构建，没有稳定身份可比。
    case unverifiable
    case mismatch(SignatureMismatch)
}

public enum SignatureComparison {
    /// 当前 App 有 Team ID 时，新包必须是同一个 Team；当前 App 是自签名证书（没有 Team ID）时不比 Team，
    /// 由 designated requirement（绑定同一张证书）把关。
    ///
    /// - Parameter candidateSatisfiesCurrentRequirement: 新包签名有效，且满足当前 App 的 designated requirement。
    public static func verdict(
        current: CodeSigningSummary,
        candidate: CodeSigningSummary,
        candidateSatisfiesCurrentRequirement: @autoclosure () -> Bool
    ) -> SignatureVerdict {
        guard current.hasStableIdentity else { return .unverifiable }
        guard candidate.isSigned, !candidate.isAdHoc else { return .mismatch(.candidateUnsigned) }
        guard candidate.identifier == current.identifier else { return .mismatch(.differentIdentifier) }
        guard !current.hasTeam || candidate.teamIdentifier == current.teamIdentifier else {
            return .mismatch(.differentTeam)
        }
        guard candidateSatisfiesCurrentRequirement() else { return .mismatch(.requirementNotSatisfied) }
        return .match
    }
}
