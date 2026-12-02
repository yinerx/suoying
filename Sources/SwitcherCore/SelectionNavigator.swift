public enum MoveDirection: Equatable, Sendable {
    case forward
    case backward
}

/// 选中项的移动规则：前后循环、空列表、单项。
public enum SelectionNavigator {
    /// 呼出时的初始选中：正向选第 2 项（第 1 项通常是当前窗口，快速点按即切回上一个窗口），
    /// 反向选最后一项。
    public static func initial(count: Int, direction: MoveDirection) -> Int? {
        guard count > 0 else { return nil }
        guard count > 1 else { return 0 }
        return direction == .forward ? 1 : count - 1
    }

    public static func step(from current: Int?, count: Int, direction: MoveDirection) -> Int? {
        guard count > 0 else { return nil }
        guard let current, (0..<count).contains(current) else {
            return direction == .forward ? 0 : count - 1
        }
        let delta = direction == .forward ? 1 : -1
        return (current + delta + count) % count
    }

    /// 列表在会话中途被刷新时，尽量保持选中同一扇窗口；它没了就停在原位置（夹在范围内）。
    public static func reconcile<ID: Equatable>(
        selectedID: ID?, previousIndex: Int?, newIDs: [ID]
    ) -> Int? {
        guard !newIDs.isEmpty else { return nil }
        if let selectedID, let index = newIDs.firstIndex(of: selectedID) { return index }
        guard let previousIndex else { return nil }
        return min(max(previousIndex, 0), newIDs.count - 1)
    }
}
