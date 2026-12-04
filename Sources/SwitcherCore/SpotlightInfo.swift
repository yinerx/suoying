/// 本次切换会话的范围：决定列哪些窗口，也决定顶部朱批聚焦栏第二行的模式说明。
public enum SwitcherScope: Equatable, Sendable {
    /// `⌘Tab`：当前桌面（Space）的全部窗口。
    case allApps
    /// `` ⌘` ``：只列前台应用的窗口。
    case frontApp

    /// 同应用模式在聚焦栏里用朱砂强调，提醒用户当前只在一个应用内切换。
    public var isEmphasized: Bool { self == .frontApp }
}
