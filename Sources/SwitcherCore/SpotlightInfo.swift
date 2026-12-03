/// 本次切换会话的范围：决定列哪些窗口，也决定顶部朱批聚焦栏第二行的模式说明。
public enum SwitcherScope: Equatable, Sendable {
    /// `⌘Tab`：当前桌面（Space）的全部窗口。
    case allApps
    /// `` ⌘` ``：只列前台应用的窗口。
    case frontApp

    /// 同应用模式在聚焦栏里用朱砂强调，提醒用户当前只在一个应用内切换。
    public var isEmphasized: Bool { self == .frontApp }
}

/// 朱批聚焦栏右侧「印章序号牌」的文字：两位起补零、等宽对齐，如 `02 / 07`。
public enum SpotlightCounter {
    /// 至少补到两位；总数位数更多时按总数位数补齐，保证分子分母等宽。
    public static let minimumDigits = 2

    /// `current` 从 1 开始计数；越界时夹到 `1...total`。`total <= 0` 时返回空串（空状态不显示序号牌）。
    public static func text(current: Int, total: Int) -> String {
        guard total > 0 else { return "" }
        let clamped = min(max(current, 1), total)
        let width = max(minimumDigits, String(total).count)
        return "\(padded(clamped, to: width)) / \(padded(total, to: width))"
    }

    static func padded(_ value: Int, to width: Int) -> String {
        let digits = String(value)
        let zeros = max(width - digits.count, 0)
        return String(repeating: "0", count: zeros) + digits
    }
}
