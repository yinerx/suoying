/// 本次切换会话的范围：决定列哪些窗口，也决定顶部朱批聚焦栏第二行是否附带模式说明。
public enum SwitcherScope: Equatable, Sendable {
    /// `⌘Tab`：当前桌面（Space）的全部窗口。
    case allApps
    /// `` ⌘` ``：只列前台应用的窗口。
    case frontApp

    /// 聚焦栏第二行是否在窗口标题后附带模式说明；同应用模式不附带模式说明。
    public var showsScopeLabel: Bool { self == .allApps }
}
