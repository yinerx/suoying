import XCTest
@testable import SwitcherCore

/// 朱批聚焦栏序号牌、会话模式与键帽提示条。
final class SwitcherChromeTests: XCTestCase {
    // MARK: 序号牌

    func testCounterPadsToTwoDigits() {
        XCTAssertEqual(SpotlightCounter.text(current: 2, total: 7), "02 / 07")
        XCTAssertEqual(SpotlightCounter.text(current: 10, total: 12), "10 / 12")
    }

    func testCounterWidensForThreeDigitTotals() {
        XCTAssertEqual(SpotlightCounter.text(current: 3, total: 120), "003 / 120")
    }

    func testCounterClampsOutOfRangeAndHidesWhenEmpty() {
        XCTAssertEqual(SpotlightCounter.text(current: 0, total: 3), "01 / 03")
        XCTAssertEqual(SpotlightCounter.text(current: 9, total: 3), "03 / 03")
        XCTAssertEqual(SpotlightCounter.text(current: 1, total: 0), "")
    }

    func testOnlySameAppScopeIsEmphasized() {
        XCTAssertFalse(SwitcherScope.allApps.isEmphasized)
        XCTAssertTrue(SwitcherScope.frontApp.isEmphasized)
    }

    // MARK: 提示条按键

    func testHintKindFollowsItemCount() {
        XCTAssertEqual(SwitcherHint.kind(itemCount: 0), .closeOnly)
        XCTAssertEqual(SwitcherHint.kind(itemCount: 1), .navigate)
    }

    func testSingleRowShowsOnlyHorizontalArrows() {
        XCTAssertEqual(SwitcherHint.keys(for: .navigate, rowCount: 1), ["⌥", "Tab", "← →", "Esc"])
    }

    func testMultipleRowsAlsoShowVerticalArrows() {
        XCTAssertEqual(SwitcherHint.keys(for: .navigate, rowCount: 2), ["⌥", "Tab", "↑ ↓ ← →", "Esc"])
    }

    func testEmptyStateOnlyOffersClosing() {
        XCTAssertEqual(SwitcherHint.keys(for: .closeOnly, rowCount: 0), ["⌥", "Esc"])
    }

    // MARK: 模板拆分

    func testChineseNavigateTemplateSplitsIntoTextAndKeycaps() {
        let tokens = KeycapTemplate.tokens(
            "松开 %1$@ 前往 · %2$@ / %3$@ 挑选 · %4$@ 作罢",
            keys: ["⌥", "Tab", "← →", "Esc"]
        )
        XCTAssertEqual(tokens, [
            .text("松开"), .key("⌥"), .text("前往 ·"), .key("Tab"), .text("/"),
            .key("← →"), .text("挑选 ·"), .key("Esc"), .text("作罢")
        ])
    }

    func testPositionalPlaceholdersMayBeReordered() {
        let tokens = KeycapTemplate.tokens("%2$@ then %1$@", keys: ["A", "B"])
        XCTAssertEqual(tokens, [.key("B"), .text("then"), .key("A")])
    }

    func testSequentialPlaceholders() {
        let tokens = KeycapTemplate.tokens("Release %@ or press %@ to close", keys: ["⌥", "Esc"])
        XCTAssertEqual(tokens, [.text("Release"), .key("⌥"), .text("or press"), .key("Esc"), .text("to close")])
    }

    func testMissingKeysAndStrayPercentSignsAreHarmless() {
        XCTAssertEqual(KeycapTemplate.tokens("%3$@ 100% %0$@ %x", keys: ["A"]), [.text("100% %0$@ %x")])
        XCTAssertEqual(KeycapTemplate.tokens("end %", keys: []), [.text("end %")])
        XCTAssertEqual(KeycapTemplate.tokens("", keys: ["A"]), [])
    }

    func testPlainTextJoinsTokensForVoiceOver() {
        let tokens: [HintToken] = [.text("松开"), .key("⌥"), .text("或按"), .key("Esc"), .text("作罢")]
        XCTAssertEqual(KeycapTemplate.plainText(tokens), "松开 ⌥ 或按 Esc 作罢")
    }

    func testTrimmingSpaces() {
        XCTAssertEqual(KeycapTemplate.trimmingSpaces("  a b \n"), "a b")
        XCTAssertEqual(KeycapTemplate.trimmingSpaces("   "), "")
    }
}
