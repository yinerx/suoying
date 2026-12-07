import XCTest
@testable import SwitcherCore

final class PanelAppearanceTests: XCTestCase {
    private func resolve(
        reduceTransparency: Bool = false, increaseContrast: Bool = false, reduceMotion: Bool = false
    ) -> PanelAppearance {
        PanelAppearance.resolve(
            reduceTransparency: reduceTransparency,
            increaseContrast: increaseContrast, reduceMotion: reduceMotion
        )
    }

    /// 液态玻璃默认：选中项由玻璃光晕包住，缩略图不抬起、不放大；未选中仍变淡、略缩小。
    func testDefaultGlassUsesSelectionHaloWithoutLift() {
        let appearance = resolve()
        XCTAssertEqual(appearance, PanelAppearance(
            increasedContrast: false, prefersSolidFills: false, motion: .fluid,
            unselectedOpacity: PanelAppearance.fadedOpacity, unselectedSaturation: 1,
            unselectedScale: PanelAppearance.shrunkScale, selectedScale: 1,
            selectedLift: 0,
            selectedStrokeWidth: 2.0, unselectedStrokeWidth: 1.0
        ))
    }

    /// 减少透明度：玻璃交给系统变磨砂；缩略图不再半透明，改用降饱和区分。
    func testReduceTransparencyStopsFading() {
        do {
            let appearance = resolve(reduceTransparency: true)
            XCTAssertEqual(appearance.unselectedOpacity, 1)
            XCTAssertEqual(appearance.unselectedSaturation, PanelAppearance.mutedSaturation)
            XCTAssertFalse(appearance.increasedContrast)
            XCTAssertTrue(appearance.prefersSolidFills)
            XCTAssertEqual(appearance.selectedStrokeWidth, 2.4, "减少透明度时同步加粗边框")
            XCTAssertEqual(appearance.unselectedStrokeWidth, 1.5)
        }
    }

    func testIncreaseContrastStopsFading() {
        do {
            let appearance = resolve(increaseContrast: true)
            XCTAssertTrue(appearance.increasedContrast)
            XCTAssertEqual(appearance.unselectedOpacity, 1)
            XCTAssertEqual(appearance.unselectedSaturation, PanelAppearance.mutedSaturation)
            XCTAssertTrue(appearance.prefersSolidFills)
            XCTAssertEqual(appearance.selectedStrokeWidth, 2.4, "增强对比度时朱砂描边加粗到 2.4pt")
            XCTAssertEqual(appearance.unselectedStrokeWidth, 1.5)
        }
    }

    func testReduceMotionRemovesScaleAndLift() {
        let appearance = resolve(reduceMotion: true)
        XCTAssertEqual(appearance.motion, .reduced)
        XCTAssertEqual(appearance.unselectedScale, 1)
        XCTAssertEqual(appearance.selectedScale, 1, "减少动态效果时选中卡片不放大")
        XCTAssertEqual(appearance.selectedLift, 0)
        XCTAssertEqual(appearance.unselectedOpacity, PanelAppearance.fadedOpacity)
        XCTAssertFalse(appearance.prefersSolidFills)
        XCTAssertEqual(appearance.selectedStrokeWidth, 2.0)
    }

    func testAllAccessibilitySettingsTogether() {
        let appearance = resolve(reduceTransparency: true, increaseContrast: true, reduceMotion: true)
        XCTAssertEqual(appearance, PanelAppearance(
            increasedContrast: true, prefersSolidFills: true, motion: .reduced,
            unselectedOpacity: 1, unselectedSaturation: PanelAppearance.mutedSaturation,
            unselectedScale: 1, selectedScale: 1, selectedLift: 0,
            selectedStrokeWidth: 2.4, unselectedStrokeWidth: 1.5
        ))
    }

    /// 旧版本可能在偏好里存过 panelStyle = "paper"：外观决策不再读它，任何组合下都不抬起、不放大选中卡片。
    func testStalePaperPreferenceIsIgnored() {
        let defaults = UserDefaults(suiteName: "PanelAppearanceTests-\(UUID().uuidString)")!
        defaults.set("paper", forKey: "panelStyle")
        for flags in [(false, false, false), (true, true, true)] {
            let appearance = resolve(reduceTransparency: flags.0, increaseContrast: flags.1, reduceMotion: flags.2)
            XCTAssertEqual(appearance.selectedScale, 1)
            XCTAssertEqual(appearance.selectedLift, 0)
        }
    }

    func testMinimizedThumbnailIsAlwaysDesaturated() {
        let appearance = resolve()
        XCTAssertEqual(appearance.thumbnailSaturation(isSelected: true, isMinimized: true), 0.28)
        XCTAssertEqual(appearance.thumbnailSaturation(isSelected: false, isMinimized: true), 0.28)
        XCTAssertEqual(appearance.thumbnailSaturation(isSelected: true, isMinimized: false), 1)
        XCTAssertEqual(appearance.thumbnailSaturation(isSelected: false, isMinimized: false), 1)
    }

    func testSolidFillsMuteUnselectedButNotSelectedThumbnails() {
        let appearance = resolve(increaseContrast: true)
        XCTAssertEqual(appearance.thumbnailSaturation(isSelected: true, isMinimized: false), 1)
        XCTAssertEqual(
            appearance.thumbnailSaturation(isSelected: false, isMinimized: false),
            PanelAppearance.mutedSaturation
        )
        XCTAssertEqual(
            appearance.thumbnailSaturation(isSelected: false, isMinimized: true),
            PanelAppearance.minimizedSaturation,
            "已收起窗口取更低的饱和度"
        )
    }
}
