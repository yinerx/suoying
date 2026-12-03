/// 屏幕坐标里的一个点（pt）。只用于比较鼠标是否真的动过。
public struct PointerLocation: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: PointerLocation) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// 鼠标悬停选中的防误触闸门。
///
/// 面板出现在屏幕中央，静止的指针很可能正好停在某张卡片上；SwiftUI 会立刻报一次悬停，
/// 如果直接采纳就会抢走键盘的初始选中项。所以：
/// 1. 面板出现时用 `reset(at:)` 记下指针位置；
/// 2. 指针离开该位置至少 `armingDistance` 之前，悬停一律不采纳；
/// 3. 解锁之后，每次悬停也要求指针相对上一次读数真的动过——
///    键盘切换导致网格滚动、卡片从静止指针下面滑过时，同样不会改写选中项。
public struct PointerHoverGate: Equatable, Sendable {
    /// 解锁需要的最小位移，过滤触控板轻触带来的细微抖动。
    public static let armingDistance = 4.0
    /// 解锁后判定「真的动过」的最小位移。
    public static let jitterTolerance = 0.5

    private var origin: PointerLocation?
    private var last: PointerLocation?
    public private(set) var isArmed = false

    public init() {}

    /// 面板（重新）出现时调用：以当前指针位置为基准重新上锁。
    public mutating func reset(at pointer: PointerLocation) {
        origin = pointer
        last = pointer
        isArmed = false
    }

    /// 会话结束时调用：之后的悬停一律不采纳，直到下一次 `reset(at:)`。
    public mutating func disarm() {
        origin = nil
        last = nil
        isArmed = false
    }

    /// 收到一次悬停时调用，返回这次悬停是否可以改写选中项。
    public mutating func accepts(_ pointer: PointerLocation) -> Bool {
        guard let origin, let last else { return false }
        if isArmed {
            // 只在累计位移超过容差时才推进锚点，避免慢速滑动每帧 ≤ jitterTolerance 被吞掉。
            guard pointer.distance(to: last) > Self.jitterTolerance else { return false }
            self.last = pointer
            return true
        }
        guard pointer.distance(to: origin) >= Self.armingDistance else { return false }
        isArmed = true
        self.last = pointer
        return true
    }
}
