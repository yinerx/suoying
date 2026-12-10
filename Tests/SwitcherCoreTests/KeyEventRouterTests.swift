import XCTest
@testable import SwitcherCore

final class KeyEventRouterTests: XCTestCase {
    // MARK: - 空闲触发

    func testCommandTabTriggersAllAppsForwardAndConsumes() {
        var router = KeyEventRouter()
        let decision = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        XCTAssertEqual(
            decision,
            KeyEventDecision(consume: true, action: .trigger(direction: .forward, scope: .allApps), sessionGeneration: 1)
        )
        XCTAssertTrue(router.isSessionActive)
    }

    func testCommandShiftTabTriggersBackward() {
        var router = KeyEventRouter()
        let decision = router.handleKeyDown(
            keyCode: KeyCode.tab, modifiers: [.command, .shift], isAutorepeat: false
        )
        XCTAssertEqual(
            decision,
            KeyEventDecision(consume: true, action: .trigger(direction: .backward, scope: .allApps), sessionGeneration: 1)
        )
    }

    func testCommandGraveRespectsSameAppToggle() {
        var enabled = KeyEventRouter(sameAppHotkeyEnabled: true)
        XCTAssertEqual(
            enabled.handleKeyDown(keyCode: KeyCode.grave, modifiers: .command, isAutorepeat: false),
            KeyEventDecision(consume: true, action: .trigger(direction: .forward, scope: .frontApp), sessionGeneration: 1)
        )

        var disabled = KeyEventRouter(sameAppHotkeyEnabled: false)
        XCTAssertEqual(
            disabled.handleKeyDown(keyCode: KeyCode.grave, modifiers: .command, isAutorepeat: false),
            KeyEventDecision(consume: false)
        )
        XCTAssertFalse(disabled.isSessionActive)
    }

    func testExtraControlOrOptionModifiersArePassedThrough() {
        var router = KeyEventRouter()
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.tab, modifiers: [.command, .control], isAutorepeat: false),
            KeyEventDecision(consume: false)
        )
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.tab, modifiers: [.command, .option], isAutorepeat: false),
            KeyEventDecision(consume: false)
        )
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .option, isAutorepeat: false),
            KeyEventDecision(consume: false)
        )
        XCTAssertFalse(router.isSessionActive)
    }

    func testUnrelatedCommandShortcutsPassThroughWhenIdle() {
        var router = KeyEventRouter()
        let keyQ: UInt16 = 0x0C
        XCTAssertEqual(
            router.handleKeyDown(keyCode: keyQ, modifiers: .command, isAutorepeat: false),
            KeyEventDecision(consume: false)
        )
    }

    // MARK: - 会话导航与全拦截

    func testSessionSwallowsUnboundCommandKeysToPreventLeakage() {
        var router = KeyEventRouter()
        _ = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)

        // ⌘Q / ⌘W / ⌘H 等在会话中全部吞掉，不发动作、不透传给前台 App。
        let dangerousKeys: [UInt16] = [0x0C, 0x0D, 0x04, 0x2E] // Q, W, H, M
        for key in dangerousKeys {
            let decision = router.handleKeyDown(keyCode: key, modifiers: .command, isAutorepeat: false)
            XCTAssertEqual(decision, KeyEventDecision(consume: true, action: nil))
            XCTAssertTrue(router.isSessionActive)
            // 对应的 keyUp 也应被配对吞掉。
            XCTAssertEqual(router.handleKeyUp(keyCode: key), KeyEventDecision(consume: true))
        }
    }

    func testSessionNavigationArrowsConfirmAndCancel() {
        var router = KeyEventRouter()
        _ = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)

        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.leftArrow, modifiers: .command, isAutorepeat: false),
            KeyEventDecision(consume: true, action: .move(.backward), sessionGeneration: 1)
        )
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.rightArrow, modifiers: .command, isAutorepeat: false),
            KeyEventDecision(consume: true, action: .move(.forward), sessionGeneration: 1)
        )
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.upArrow, modifiers: .command, isAutorepeat: false),
            KeyEventDecision(consume: true, action: .moveRow(.backward), sessionGeneration: 1)
        )
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.downArrow, modifiers: .command, isAutorepeat: false),
            KeyEventDecision(consume: true, action: .moveRow(.forward), sessionGeneration: 1)
        )
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.returnKey, modifiers: .command, isAutorepeat: false),
            KeyEventDecision(consume: true, action: .confirm, sessionGeneration: 1)
        )
        XCTAssertFalse(router.isSessionActive)
    }

    func testCancelEndsSessionAndSwallowsStrayTabAutorepeat() {
        var router = KeyEventRouter()
        _ = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        let cancel = router.handleKeyDown(keyCode: KeyCode.escape, modifiers: .command, isAutorepeat: false)
        XCTAssertEqual(cancel, KeyEventDecision(consume: true, action: .cancel, sessionGeneration: 1))
        XCTAssertFalse(router.isSessionActive)

        // 若用户仍按着 Tab，残余的 autorepeat 应被吞掉且不会重新呼出面板。
        let strayRepeat = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: true)
        XCTAssertEqual(strayRepeat, KeyEventDecision(consume: true, action: nil))
        XCTAssertFalse(router.isSessionActive)

        // 松开 Tab 后清理记录；再次按 Tab 正常开启新一代会话。
        XCTAssertEqual(router.handleKeyUp(keyCode: KeyCode.tab), KeyEventDecision(consume: true))
        let second = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        XCTAssertEqual(second.sessionGeneration, 2)
        XCTAssertTrue(router.isSessionActive)
    }

    func testAutorepeatStepsDuringActiveSession() {
        var router = KeyEventRouter()
        _ = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        let repeated = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: true)
        XCTAssertEqual(
            repeated,
            KeyEventDecision(consume: true, action: .trigger(direction: .forward, scope: .allApps), sessionGeneration: 1)
        )
    }

    // MARK: - 修饰键与 keyUp 配对

    func testFlagsChangedNeverConsumesAndReleasesActiveSession() {
        var router = KeyEventRouter()
        XCTAssertEqual(router.handleFlagsChanged(modifiers: .command), KeyEventDecision(consume: false))

        _ = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        // 仍有 ⌘（例如同时按下 Shift）：不结束。
        XCTAssertEqual(router.handleFlagsChanged(modifiers: [.command, .shift]), KeyEventDecision(consume: false))
        XCTAssertTrue(router.isSessionActive)

        // 松开 ⌘：发出 modifierReleased，且绝不吞掉 flagsChanged 事件。
        let release = router.handleFlagsChanged(modifiers: [])
        XCTAssertEqual(release, KeyEventDecision(consume: false, action: .modifierReleased, sessionGeneration: 1))
        XCTAssertFalse(router.isSessionActive)
    }

    func testKeyUpOnlyConsumesPreviouslySwallowedKeys() {
        var router = KeyEventRouter()
        let keyA: UInt16 = 0x00
        _ = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)

        // 会话前按下的普通键 keyUp 不应被吞掉，避免前台 App 卡键。
        XCTAssertEqual(router.handleKeyUp(keyCode: keyA), KeyEventDecision(consume: false))
        // 被吞掉的 Tab keyUp 应被吞掉一次，之后恢复放行。
        XCTAssertEqual(router.handleKeyUp(keyCode: KeyCode.tab), KeyEventDecision(consume: true))
        XCTAssertEqual(router.handleKeyUp(keyCode: KeyCode.tab), KeyEventDecision(consume: false))
    }

    func testKeyDownWithoutCommandWhileActiveReleasesAndPassesThrough() {
        var router = KeyEventRouter()
        _ = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)

        // 模拟漏掉 Tab keyUp 与 ⌘ 松开事件后，直接不带 ⌘ 按下 Tab：应结束会话、放行本次按下并放行后续 keyUp。
        let typingTab = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: [], isAutorepeat: false)
        XCTAssertEqual(typingTab, KeyEventDecision(consume: false, action: .modifierReleased, sessionGeneration: 1))
        XCTAssertFalse(router.isSessionActive)
        XCTAssertEqual(router.handleKeyUp(keyCode: KeyCode.tab), KeyEventDecision(consume: false))
    }

    func testStaleSwallowedKeyIsClearedByFreshPassThroughPress() {
        var router = KeyEventRouter()
        _ = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        _ = router.handleFlagsChanged(modifiers: [])
        // 模拟漏掉了 Tab 的 keyUp。之后不带 ⌘ 正常按 Tab：
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.tab, modifiers: [], isAutorepeat: false),
            KeyEventDecision(consume: false)
        )
        // 它的 keyUp 必须放行，不能被残留记录吞掉。
        XCTAssertEqual(router.handleKeyUp(keyCode: KeyCode.tab), KeyEventDecision(consume: false))
    }

    func testEndSessionOnlyAffectsMatchingGeneration() {
        var router = KeyEventRouter()
        let first = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        _ = router.handleFlagsChanged(modifiers: [])
        let second = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        XCTAssertEqual(first.sessionGeneration, 1)
        XCTAssertEqual(second.sessionGeneration, 2)

        // 旧会话（gen 1）在主线程晚到收尾时，不能把新会话（gen 2）清掉。
        router.endSession(generation: 1)
        XCTAssertTrue(router.isSessionActive)

        router.endSession(generation: 2)
        XCTAssertFalse(router.isSessionActive)
    }

    // MARK: - 拆分 handleActiveKeyDown 后的分支覆盖

    func testInSessionGraveFollowsSameAppToggleAndShiftReverses() {
        var enabled = KeyEventRouter(sameAppHotkeyEnabled: true)
        _ = enabled.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        XCTAssertEqual(
            enabled.handleKeyDown(keyCode: KeyCode.grave, modifiers: [.command, .shift], isAutorepeat: false),
            KeyEventDecision(consume: true, action: .trigger(direction: .backward, scope: .frontApp), sessionGeneration: 1)
        )
        var disabled = KeyEventRouter(sameAppHotkeyEnabled: false)
        _ = disabled.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        XCTAssertEqual(
            disabled.handleKeyDown(keyCode: KeyCode.grave, modifiers: .command, isAutorepeat: false),
            KeyEventDecision(consume: true), "关掉同应用开关时会话中的 ⌘` 只吞掉"
        )
        XCTAssertTrue(disabled.isSessionActive)
    }

    func testKeypadEnterConfirmsAndEndingKeysIgnoreAutorepeat() {
        var router = KeyEventRouter()
        _ = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.escape, modifiers: .command, isAutorepeat: true),
            KeyEventDecision(consume: true)
        )
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.returnKey, modifiers: .command, isAutorepeat: true),
            KeyEventDecision(consume: true)
        )
        XCTAssertTrue(router.isSessionActive, "连发的 Esc / 回车不结束会话")
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.keypadEnter, modifiers: .command, isAutorepeat: false),
            KeyEventDecision(consume: true, action: .confirm, sessionGeneration: 1)
        )
        XCTAssertFalse(router.isSessionActive)
    }

    func testArrowAutorepeatKeepsMoving() {
        var router = KeyEventRouter()
        _ = router.handleKeyDown(keyCode: KeyCode.tab, modifiers: .command, isAutorepeat: false)
        XCTAssertEqual(
            router.handleKeyDown(keyCode: KeyCode.downArrow, modifiers: .command, isAutorepeat: true),
            KeyEventDecision(consume: true, action: .moveRow(.forward), sessionGeneration: 1)
        )
    }

    func testSessionEventMapping() {
        XCTAssertEqual(KeyEventAction.move(.backward).sessionEvent, .move(.backward))
        XCTAssertEqual(KeyEventAction.confirm.sessionEvent, .confirm)
        XCTAssertEqual(KeyEventAction.cancel.sessionEvent, .cancel)
        XCTAssertEqual(KeyEventAction.modifierReleased.sessionEvent, .modifierReleased)
        XCTAssertNil(KeyEventAction.moveRow(.forward).sessionEvent, "要先算列数，由平台层处理")
        XCTAssertNil(KeyEventAction.trigger(direction: .forward, scope: .allApps).sessionEvent)
    }
}
