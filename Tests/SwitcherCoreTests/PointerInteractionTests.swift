import XCTest
@testable import SwitcherCore

/// 鼠标悬停防误触闸门与滚动边缘渐隐。
final class PointerInteractionTests: XCTestCase {
    private let center = PointerLocation(x: 720, y: 450)

    // MARK: PointerHoverGate

    func testGateRejectsHoverBeforePanelPresented() {
        var gate = PointerHoverGate()
        XCTAssertFalse(gate.accepts(center))
        XCTAssertFalse(gate.accepts(PointerLocation(x: 0, y: 0)))
    }

    func testStationaryPointerNeverStealsInitialSelection() {
        var gate = PointerHoverGate()
        gate.reset(at: center)
        XCTAssertFalse(gate.accepts(center))
        XCTAssertFalse(gate.accepts(center))
        XCTAssertFalse(gate.isArmed)
    }

    func testSmallJitterDoesNotArm() {
        var gate = PointerHoverGate()
        gate.reset(at: center)
        XCTAssertFalse(gate.accepts(PointerLocation(x: 722, y: 451)))
        XCTAssertFalse(gate.isArmed)
    }

    func testRealMovementArmsAndAccepts() {
        var gate = PointerHoverGate()
        gate.reset(at: center)
        XCTAssertTrue(gate.accepts(PointerLocation(x: 724, y: 450)))
        XCTAssertTrue(gate.isArmed)
        XCTAssertTrue(gate.accepts(PointerLocation(x: 726, y: 451)))
    }

    /// 键盘切换让网格滚动、卡片从静止指针下滑过：同一位置再报悬停也不采纳。
    func testArmedGateRejectsHoverWithoutFreshMovement() {
        var gate = PointerHoverGate()
        gate.reset(at: center)
        let moved = PointerLocation(x: 760, y: 470)
        XCTAssertTrue(gate.accepts(moved))
        XCTAssertFalse(gate.accepts(moved))
        XCTAssertTrue(gate.accepts(PointerLocation(x: 761, y: 470)))
    }

    /// 解锁后触控板慢速滑动（每帧位移 ≤ jitterTolerance）：累计位移超过容差后仍应采纳。
    func testSlowIncrementalMovementWhileArmedEventuallyAccepts() {
        var gate = PointerHoverGate()
        gate.reset(at: center)
        XCTAssertTrue(gate.accepts(PointerLocation(x: 730, y: 450)))
        XCTAssertFalse(gate.accepts(PointerLocation(x: 730.3, y: 450)))
        XCTAssertTrue(gate.accepts(PointerLocation(x: 730.6, y: 450)))
    }

    func testResetRelocksAndDisarmClosesGate() {
        var gate = PointerHoverGate()
        gate.reset(at: center)
        XCTAssertTrue(gate.accepts(PointerLocation(x: 800, y: 450)))
        gate.reset(at: PointerLocation(x: 800, y: 450))
        XCTAssertFalse(gate.isArmed)
        XCTAssertFalse(gate.accepts(PointerLocation(x: 800, y: 450)))
        gate.disarm()
        XCTAssertFalse(gate.accepts(PointerLocation(x: 900, y: 450)))
    }

    func testDistance() {
        XCTAssertEqual(PointerLocation(x: 0, y: 0).distance(to: PointerLocation(x: 3, y: 4)), 5)
    }

    // MARK: ScrollEdgeFade

    func testContentThatFitsNeverFades() {
        XCTAssertEqual(ScrollEdgeFade.resolve(offset: 0, contentHeight: 400, viewportHeight: 400), .unfaded)
        XCTAssertEqual(ScrollEdgeFade.resolve(offset: 0, contentHeight: 300, viewportHeight: 400), .unfaded)
    }

    func testAtTopOnlyBottomFades() {
        let fade = ScrollEdgeFade.resolve(offset: 0, contentHeight: 800, viewportHeight: 400)
        XCTAssertEqual(fade, .atTop)
    }

    func testInMiddleBothEdgesFade() {
        let fade = ScrollEdgeFade.resolve(offset: 200, contentHeight: 800, viewportHeight: 400)
        XCTAssertEqual(fade, ScrollEdgeFade(fadesTop: true, fadesBottom: true))
    }

    func testAtBottomOnlyTopFades() {
        let fade = ScrollEdgeFade.resolve(offset: 400, contentHeight: 800, viewportHeight: 400)
        XCTAssertEqual(fade, ScrollEdgeFade(fadesTop: true, fadesBottom: false))
    }

    func testOverscrollBounceIsTreatedAsEdge() {
        XCTAssertFalse(ScrollEdgeFade.resolve(offset: -12, contentHeight: 800, viewportHeight: 400).fadesTop)
        XCTAssertFalse(ScrollEdgeFade.resolve(offset: 420, contentHeight: 800, viewportHeight: 400).fadesBottom)
    }
}
