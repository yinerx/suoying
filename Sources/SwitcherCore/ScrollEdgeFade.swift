/// 纵向滚动时网格上下边缘的渐隐决策。
///
/// 只在「那一侧确实还有被滚出视口的内容」时渐隐：滚到最顶时顶边不渐隐，
/// 第一行选中卡片的抬起与朱砂描边不会被蒙版吃掉；滚到最底时底边同理。
public struct ScrollEdgeFade: Equatable, Sendable {
    /// 渐隐带高度（pt）。
    public static let defaultLength = 14.0
    /// 判定「已经到边」的容差，吸收浮点误差与回弹。
    public static let edgeTolerance = 1.0

    public let fadesTop: Bool
    public let fadesBottom: Bool

    public init(fadesTop: Bool, fadesBottom: Bool) {
        self.fadesTop = fadesTop
        self.fadesBottom = fadesBottom
    }

    /// 不滚动时两边都不渐隐。
    public static let unfaded = ScrollEdgeFade(fadesTop: false, fadesBottom: false)
    /// 可滚动且位于顶部：只渐隐底边。
    public static let atTop = ScrollEdgeFade(fadesTop: false, fadesBottom: true)

    /// - Parameters:
    ///   - offset: 内容顶端相对视口顶端向上滚过的距离（pt，可为负，表示顶部回弹）。
    ///   - contentHeight: 网格内容总高度。
    ///   - viewportHeight: 滚动视口高度。
    public static func resolve(offset: Double, contentHeight: Double, viewportHeight: Double) -> ScrollEdgeFade {
        let overflow = contentHeight - viewportHeight
        guard overflow > edgeTolerance else { return .unfaded }
        return ScrollEdgeFade(
            fadesTop: offset > edgeTolerance,
            fadesBottom: offset < overflow - edgeTolerance
        )
    }
}
