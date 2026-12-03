import XCTest
@testable import SwitcherCore

final class SwitcherStateMachineTests: XCTestCase {
    private var state = SwitcherState()

    override func setUp() {
        super.setUp()
        state = SwitcherState()
    }

    @discardableResult
    private func send(_ event: SwitcherEvent) -> [SwitcherEffect] {
        SwitcherStateMachine.reduce(&state, event)
    }

    func testTriggerStartsPendingSessionOnSecondItem() {
        let effects = send(.trigger(direction: .forward, itemCount: 4, modifierHeld: true))
        XCTAssertEqual(effects, [.select(1), .scheduleReveal])
        XCTAssertEqual(state.phase, .pending)
    }

    func testQuickTapCommitsWithoutShowingPanel() {
        send(.trigger(direction: .forward, itemCount: 4, modifierHeld: true))
        XCTAssertEqual(send(.modifierReleased), [.dismiss, .commit(1)])
        XCTAssertEqual(state, SwitcherState())
    }

    func testLateHotkeyWithModifierAlreadyReleasedCommitsImmediately() {
        XCTAssertEqual(send(.trigger(direction: .forward, itemCount: 3, modifierHeld: false)), [.dismiss, .commit(1)])
        XCTAssertFalse(state.isActive)
    }

    func testRevealShowsPanelOnlyOnce() {
        send(.trigger(direction: .forward, itemCount: 2, modifierHeld: true))
        XCTAssertEqual(send(.revealDeadline), [.showPanel])
        XCTAssertEqual(send(.revealDeadline), [])
    }

    func testRevealAfterSessionEndedIsIgnored() {
        send(.trigger(direction: .forward, itemCount: 2, modifierHeld: true))
        send(.cancel)
        XCTAssertEqual(send(.revealDeadline), [])
    }

    func testRepeatedTriggerMovesSelectionAndWraps() {
        send(.trigger(direction: .forward, itemCount: 3, modifierHeld: true))
        XCTAssertEqual(send(.trigger(direction: .forward, itemCount: 3, modifierHeld: true)), [.select(2)])
        XCTAssertEqual(send(.move(.forward)), [.select(0)])
        XCTAssertEqual(send(.move(.backward)), [.select(2)])
    }

    func testReverseTriggerSelectsLast() {
        XCTAssertEqual(send(.trigger(direction: .backward, itemCount: 3, modifierHeld: true)), [.select(2), .scheduleReveal])
    }

    func testEscapeCancelsWithoutCommit() {
        send(.trigger(direction: .forward, itemCount: 3, modifierHeld: true))
        send(.revealDeadline)
        XCTAssertEqual(send(.cancel), [.dismiss])
        XCTAssertEqual(send(.modifierReleased), [], "Esc 之后再松开 ⌥ 不应聚焦任何窗口")
    }

    func testEnterConfirms() {
        send(.trigger(direction: .forward, itemCount: 3, modifierHeld: true))
        send(.move(.forward))
        XCTAssertEqual(send(.confirm), [.dismiss, .commit(2)])
    }

    func testEmptyListShowsPanelButCommitsNothing() {
        XCTAssertEqual(send(.trigger(direction: .forward, itemCount: 0, modifierHeld: true)), [.select(nil), .scheduleReveal])
        XCTAssertEqual(send(.move(.forward)), [.select(nil)])
        XCTAssertEqual(send(.modifierReleased), [.dismiss])
    }

    func testSingleItemCommitsIt() {
        send(.trigger(direction: .forward, itemCount: 1, modifierHeld: true))
        XCTAssertEqual(send(.move(.forward)), [.select(0)])
        XCTAssertEqual(send(.modifierReleased), [.dismiss, .commit(0)])
    }

    func testEventsWhileIdleDoNothing() {
        XCTAssertEqual(send(.move(.forward)), [])
        XCTAssertEqual(send(.confirm), [])
        XCTAssertEqual(send(.cancel), [])
        XCTAssertEqual(send(.itemsChanged(count: 3, selection: 1)), [])
    }

    func testItemsChangedUpdatesCountAndClampsSelection() {
        send(.trigger(direction: .forward, itemCount: 5, modifierHeld: true))
        XCTAssertEqual(send(.itemsChanged(count: 2, selection: 4)), [.select(1)])
        XCTAssertEqual(state.itemCount, 2)
        XCTAssertEqual(send(.itemsChanged(count: 0, selection: 0)), [.select(nil)])
    }

    func testItemsChangedFromEmptyAllowsNavigation() {
        send(.trigger(direction: .forward, itemCount: 0, modifierHeld: true))
        send(.itemsChanged(count: 3, selection: nil))
        XCTAssertEqual(send(.move(.forward)), [.select(0)])
    }

    func testMoveRowStepsBetweenWrappedRows() {
        send(.trigger(direction: .forward, itemCount: 9, modifierHeld: true))
        XCTAssertEqual(state.selection, 1)
        XCTAssertEqual(send(.moveRow(.forward, columns: 5)), [.select(6)])
        XCTAssertEqual(send(.moveRow(.backward, columns: 5)), [.select(1)])
    }

    // MARK: 鼠标悬停与点击

    func testHoverSelectsValidIndexDuringSession() {
        send(.trigger(direction: .forward, itemCount: 5, modifierHeld: true))
        send(.revealDeadline)
        XCTAssertEqual(send(.hover(3)), [.select(3)])
        XCTAssertEqual(state.selection, 3)
        XCTAssertEqual(state.phase, .visible, "悬停不结束会话")
    }

    func testHoverOnAlreadySelectedItemEmitsNothing() {
        send(.trigger(direction: .forward, itemCount: 5, modifierHeld: true))
        XCTAssertEqual(state.selection, 1)
        XCTAssertEqual(send(.hover(1)), [])
    }

    func testHoverOutOfRangeIsIgnored() {
        send(.trigger(direction: .forward, itemCount: 3, modifierHeld: true))
        XCTAssertEqual(send(.hover(3)), [])
        XCTAssertEqual(send(.hover(-1)), [])
        XCTAssertEqual(state.selection, 1)
    }

    func testHoverThenReleaseCommitsHoveredItem() {
        send(.trigger(direction: .forward, itemCount: 4, modifierHeld: true))
        send(.revealDeadline)
        send(.hover(3))
        XCTAssertEqual(send(.modifierReleased), [.dismiss, .commit(3)])
    }

    func testKeyboardStillMovesFromHoveredItem() {
        send(.trigger(direction: .forward, itemCount: 4, modifierHeld: true))
        send(.hover(3))
        XCTAssertEqual(send(.move(.forward)), [.select(0)])
    }

    func testClickCommitsImmediately() {
        send(.trigger(direction: .forward, itemCount: 4, modifierHeld: true))
        send(.revealDeadline)
        XCTAssertEqual(send(.click(2)), [.dismiss, .commit(2)])
        XCTAssertEqual(state, SwitcherState())
        XCTAssertEqual(send(.modifierReleased), [], "点击已结束会话，之后松开 ⌥ 不会再切换")
    }

    func testClickOnCurrentSelectionAlsoCommits() {
        send(.trigger(direction: .forward, itemCount: 4, modifierHeld: true))
        XCTAssertEqual(send(.click(1)), [.dismiss, .commit(1)])
    }

    func testClickOutOfRangeIsIgnoredAndKeepsSession() {
        send(.trigger(direction: .forward, itemCount: 2, modifierHeld: true))
        XCTAssertEqual(send(.click(2)), [])
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.selection, 1)
    }

    func testPointerEventsWhileIdleDoNothing() {
        XCTAssertEqual(send(.hover(0)), [])
        XCTAssertEqual(send(.click(0)), [])
        XCTAssertEqual(state, SwitcherState())
    }

    func testPointerEventsOnEmptyListDoNothing() {
        send(.trigger(direction: .forward, itemCount: 0, modifierHeld: true))
        XCTAssertEqual(send(.hover(0)), [])
        XCTAssertEqual(send(.click(0)), [])
        XCTAssertTrue(state.isActive)
    }

    func testPointerRespectsShrunkListAfterItemsChanged() {
        send(.trigger(direction: .forward, itemCount: 5, modifierHeld: true))
        send(.itemsChanged(count: 2, selection: 1))
        XCTAssertEqual(send(.hover(4)), [])
        XCTAssertEqual(send(.click(0)), [.dismiss, .commit(0)])
    }
}
