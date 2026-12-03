import Foundation

/// 拒绝安装新包的原因。
public enum UpdateInstallRejection: Equatable, Sendable {
    case signatureMismatch(SignatureMismatch)
    case bundleIdentifierMismatch
}

/// 无法自动替换、需要退回访达手动安装的原因。
public enum ManualInstallReason: Equatable, Sendable {
    case targetDirectoryNotWritable
    case launcherFailed
}

/// 下载并校验新包后的安装决策。
public enum UpdateInstallDecision: Equatable, Sendable {
    /// 直接用安装脚本替换当前运行的 App 并重新打开。
    case replaceAndRelaunch
    /// 无法自动替换，退回访达显示新包由用户手动安装。
    case fallbackToManualInstall(ManualInstallReason)
    /// 校验未通过，拒绝安装并删除临时文件。
    case reject(UpdateInstallRejection)
}

/// 结合代码签名结论、Bundle Identifier 与目标目录可写性，决定是否自动替换。
public enum UpdateInstallPolicy {
    public static func decide(
        signature: SignatureVerdict,
        currentBundleIdentifier: String?,
        candidateBundleIdentifier: String?,
        isTargetDirectoryWritable: Bool
    ) -> UpdateInstallDecision {
        if case .mismatch(let mismatch) = signature {
            return .reject(.signatureMismatch(mismatch))
        }
        guard bundleIdentifiersMatch(current: currentBundleIdentifier, candidate: candidateBundleIdentifier) else {
            return .reject(.bundleIdentifierMismatch)
        }
        guard isTargetDirectoryWritable else {
            return .fallbackToManualInstall(.targetDirectoryNotWritable)
        }
        return .replaceAndRelaunch
    }

    public static func bundleIdentifiersMatch(current: String?, candidate: String?) -> Bool {
        guard let currentID = normalizedIdentifier(current),
              let candidateID = normalizedIdentifier(candidate) else {
            return false
        }
        return currentID == candidateID
    }

    private static func normalizedIdentifier(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// 生成「退出后替换 App 并重新打开」的 bash 脚本内容（纯逻辑，不执行进程）。
public enum UpdateInstallScript {
    /// 用单引号安全转义路径，避免空格、单引号、美元符或反引号被 bash 展开。
    public static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// 生成替换并重启脚本正文。
    /// - Parameters:
    ///   - pid: 当前运行进程的 PID，脚本等待它退出后再替换。
    ///   - targetAppPath: 正在运行的 App 路径。
    ///   - stagedAppPath: 已解压校验好的新版 App 路径。
    ///   - workDirectoryPath: 本次更新的工作目录，完成后删除。
    public static func make(
        pid: Int32,
        targetAppPath: String,
        stagedAppPath: String,
        workDirectoryPath: String
    ) -> String {
        let target = stripTrailingSlashes(targetAppPath)
        let staged = stripTrailingSlashes(stagedAppPath)
        let work = stripTrailingSlashes(workDirectoryPath)
        return """
        #!/bin/bash
        trap '' HUP
        PID=\(pid)
        TARGET=\(shellQuote(target))
        BACKUP="${TARGET}.old"
        NEW=\(shellQuote(staged))
        WORK=\(shellQuote(work))
        for ((i = 0; i < 150; i++)); do
          kill -0 "$PID" 2>/dev/null || break
          sleep 0.2
        done
        rm -rf "$BACKUP"
        if mv "$TARGET" "$BACKUP"; then
          if /usr/bin/ditto "$NEW" "$TARGET"; then
            rm -rf "$BACKUP"
            /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
          else
            rm -rf "$TARGET"
            mv "$BACKUP" "$TARGET"
          fi
        fi
        /usr/bin/open "$TARGET"
        rm -rf "$WORK"

        """
    }

    private static func stripTrailingSlashes(_ path: String) -> String {
        var result = path
        while result.count > 1, result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }
}
