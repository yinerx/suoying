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

    /// 多行网格里的行间上下移动：保持当前列，循环翻行，末行不足时落到末行最后一项。
    /// 单行时保持当前位置不变，不干扰左右顺序循环。
    public static func stepRow(
        from current: Int?, count: Int, columns: Int, direction: MoveDirection
    ) -> Int? {
        guard count > 0 else { return nil }
        guard let current, (0..<count).contains(current) else {
            return direction == .forward ? 0 : count - 1
        }
        let stride = max(columns, 1)
        let rowCount = (count + stride - 1) / stride
        guard rowCount > 1 else { return current }
        let row = current / stride
        let column = current % stride
        let delta = direction == .forward ? 1 : -1
        let nextRow = (row + delta + rowCount) % rowCount
        return min(nextRow * stride + column, count - 1)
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
