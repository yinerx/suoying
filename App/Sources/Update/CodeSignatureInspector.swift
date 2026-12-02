import Foundation
import Security
import SwitcherCore

/// 用 Security.framework 的公开 API 读签名信息，交给 SwitcherCore 的 `SignatureComparison` 判断。
enum CodeSignatureInspector {
    /// `kSecCodeSignatureAdhoc`（SecCodeSignatureFlags 里的 0x0002），直接写数值，免得依赖导入后的名字。
    private static let adHocFlag: UInt32 = 0x0002

    /// 新包与当前运行的 App 是否同一签名身份。
    static func compareWithRunningApp(candidate appURL: URL) -> SignatureVerdict {
        guard let current = runningStaticCode() else { return .unverifiable }
        guard let candidate = staticCode(at: appURL) else { return .mismatch(.candidateUnsigned) }
        return SignatureComparison.verdict(
            current: summary(of: current),
            candidate: summary(of: candidate),
            candidateSatisfiesCurrentRequirement: satisfiesDesignatedRequirement(candidate: candidate, of: current)
        )
    }

    private static func runningStaticCode() -> SecStaticCode? {
        var code: SecCode?
        guard SecCodeCopySelf(SecCSFlags(), &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, SecCSFlags(), &staticCode) == errSecSuccess else { return nil }
        return staticCode
    }

    private static func staticCode(at url: URL) -> SecStaticCode? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &staticCode) == errSecSuccess else { return nil }
        return staticCode
    }

    private static func summary(of code: SecStaticCode) -> CodeSigningSummary {
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: UInt32(kSecCSSigningInformation))
        guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess,
              let dict = info as? [String: Any],
              let identifier = dict[kSecCodeInfoIdentifier as String] as? String else { return .unsigned }
        let codeFlags = (dict[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        return CodeSigningSummary(
            identifier: identifier,
            teamIdentifier: dict[kSecCodeInfoTeamIdentifier as String] as? String,
            isAdHoc: codeFlags & adHocFlag != 0
        )
    }

    /// 新包签名完整有效（含嵌套的 SwitcherCore.framework），且满足当前 App 的 designated requirement。
    private static func satisfiesDesignatedRequirement(candidate: SecStaticCode, of current: SecStaticCode) -> Bool {
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(current, SecCSFlags(), &requirement) == errSecSuccess,
              let requirement else { return false }
        let flags = SecCSFlags(rawValue: UInt32(kSecCSCheckAllArchitectures)
            | UInt32(kSecCSCheckNestedCode) | UInt32(kSecCSStrictValidate))
        return SecStaticCodeCheckValidity(candidate, flags, requirement) == errSecSuccess
    }
}
