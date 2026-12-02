/// 把 AX 窗口和 CGWindowList 窗口一一配对。
///
/// 不用私有的 `_AXUIElementGetWindow`，改成按「同一进程 + 位置尺寸几乎相同」配对，
/// 位置一样时用标题打破平局。配上之后才知道 CGWindowID（截缩略图用）、layer、
/// 是否在当前 Space 屏幕上、z-order。
public enum WindowMatcher {
    /// 四条边偏差之和的容差（点）。
    public static let tolerance: Double = 4

    public static func match(
        probes: [AXWindowProbe], servers: [ServerWindow]
    ) -> [WindowIdentity: ServerWindow] {
        var result: [WindowIdentity: ServerWindow] = [:]
        var used = Set<UInt32>()
        // 非窗口元素（按钮、sheet 等）不参与配对，免得抢走真窗口的 CG 匹配。
        for probe in probes where probe.role == "AXWindow" {
            guard let best = bestServer(for: probe, in: servers, excluding: used) else { continue }
            used.insert(best.windowID)
            result[probe.identity] = best
        }
        return result
    }

    static func bestServer(
        for probe: AXWindowProbe, in servers: [ServerWindow], excluding used: Set<UInt32>
    ) -> ServerWindow? {
        guard let frame = probe.frame else { return nil }
        let scored = servers
            .filter { $0.pid == probe.identity.pid && !used.contains($0.windowID) }
            .map { (server: $0, score: score(frame: frame, title: probe.title, server: $0)) }
            .filter { $0.score <= tolerance + titlePenalty }
        return scored.min { lhs, rhs in
            lhs.score == rhs.score ? lhs.server.zIndex < rhs.server.zIndex : lhs.score < rhs.score
        }?.server
    }

    static let titlePenalty: Double = 0.5

    static func score(frame: WinRect, title: String?, server: ServerWindow) -> Double {
        let distance = frame.edgeDistance(to: server.bounds)
        guard distance <= tolerance else { return .infinity }
        return distance + (titlesAgree(title, server.title) ? 0 : titlePenalty)
    }

    /// 任一方没有标题（例如没有屏幕录制权限时 CG 拿不到标题）视为不冲突。
    static func titlesAgree(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs, !lhs.isEmpty, !rhs.isEmpty else { return true }
        return lhs == rhs
    }
}
