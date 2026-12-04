import XCTest
@testable import SwitcherCore

final class PanelAppearanceTests: XCTestCase {
    private func resolve(
        _ style: PanelStyle = .liquidGlass,
        reduceTransparency: Bool = false, increaseContrast: Bool = false, reduceMotion: Bool = false
    ) -> PanelAppearance {
        PanelAppearance.resolve(
            style: style, reduceTransparency: reduceTransparency,
            increaseContrast: increaseContrast, reduceMotion: reduceMotion
        )
    }

    func testDefaultStyleIsLiquidGlass() {
        XCTAssertEqual(PanelStyle.defaultStyle, .liquidGlass)
        XCTAssertEqual(PanelStyle(storedValue: nil), .liquidGlass)
    }

    func testStoredValueRoundTrips() {
        for style in PanelStyle.allCases {
            XCTAssertEqual(PanelStyle(storedValue: style.rawValue), style)
        }
    }

    func testUnknownStoredValueFallsBackToDefault() {
        XCTAssertEqual(PanelStyle(storedValue: ""), .defaultStyle)
        XCTAssertEqual(PanelStyle(storedValue: "frostedBlue"), .defaultStyle)
    }

    func testStyleMapsToSurface() {
        XCTAssertEqual(resolve(.liquidGlass).surface, .glass)
        XCTAssertEqual(resolve(.paper).surface, .paper)
    }

    /// 液态玻璃默认：选中项由玻璃光晕包住，缩略图不抬起、不放大；未选中仍变淡、略缩小。
    func testDefaultGlassUsesSelectionHaloWithoutLift() {
        let appearance = resolve()
        XCTAssertEqual(appearance, PanelAppearance(
            surface: .glass, selectionHalo: true, increasedContrast: false, prefersSolidFills: false, motion: .fluid,
            unselectedOpacity: PanelAppearance.fadedOpacity, unselectedSaturation: 1,
            unselectedScale: PanelAppearance.shrunkScale, selectedScale: 1,
            selectedLift: 0,
            selectedStrokeWidth: 2.0, unselectedStrokeWidth: 1.0
        ))
    }

    func testPaperFadesShrinksAndLiftsWithoutHalo() {
        let appearance = resolve(.paper)
        XCTAssertEqual(appearance, PanelAppearance(
            surface: .paper, selectionHalo: false, increasedContrast: false, prefersSolidFills: false, motion: .fluid,
            unselectedOpacity: PanelAppearance.fadedOpacity, unselectedSaturation: 1,
            unselectedScale: PanelAppearance.shrunkScale, selectedScale: 1.02,
            selectedLift: PanelAppearance.liftDistance,
            selectedStrokeWidth: 2.0, unselectedStrokeWidth: 1.0
        ))
    }

    func testHaloFollowsSurfaceRegardlessOfAccessibility() {
        for flags in [(false, false, false), (true, false, false), (false, true, false), (false, false, true), (true, true, true)] {
            let glass = resolve(.liquidGlass, reduceTransparency: flags.0, increaseContrast: flags.1, reduceMotion: flags.2)
            let paper = resolve(.paper, reduceTransparency: flags.0, increaseContrast: flags.1, reduceMotion: flags.2)
            XCTAssertTrue(glass.selectionHalo)
            XCTAssertFalse(paper.selectionHalo)
        }
    }

    /// 减少透明度：不再强制换成纸面，玻璃交给系统变磨砂；缩略图不再半透明，改用降饱和区分。
    func testReduceTransparencyKeepsSurfaceAndStopsFading() {
        for style in PanelStyle.allCases {
            let appearance = resolve(style, reduceTransparency: true)
            XCTAssertEqual(appearance.surface, resolve(style).surface)
            XCTAssertEqual(appearance.unselectedOpacity, 1)
            XCTAssertEqual(appearance.unselectedSaturation, PanelAppearance.mutedSaturation)
            XCTAssertFalse(appearance.increasedContrast)
            XCTAssertTrue(appearance.prefersSolidFills)
            XCTAssertEqual(appearance.selectedStrokeWidth, 2.4, "减少透明度时同步加粗边框")
            XCTAssertEqual(appearance.unselectedStrokeWidth, 1.5)
        }
    }

    func testIncreaseContrastStopsFadingAndKeepsSurface() {
        for style in PanelStyle.allCases {
            let appearance = resolve(style, increaseContrast: true)
            XCTAssertEqual(appearance.surface, resolve(style).surface)
            XCTAssertTrue(appearance.increasedContrast)
            XCTAssertEqual(appearance.unselectedOpacity, 1)
            XCTAssertEqual(appearance.unselectedSaturation, PanelAppearance.mutedSaturation)
            XCTAssertTrue(appearance.prefersSolidFills)
            XCTAssertEqual(appearance.selectedStrokeWidth, 2.4, "增强对比度时朱砂描边加粗到 2.4pt")
            XCTAssertEqual(appearance.unselectedStrokeWidth, 1.5)
        }
    }

    func testReduceMotionRemovesScaleAndLift() {
        let paper = resolve(.paper, reduceMotion: true)
        XCTAssertEqual(paper.selectedScale, 1)
        XCTAssertEqual(paper.selectedLift, 0)
        let appearance = resolve(reduceMotion: true)
        XCTAssertEqual(appearance.motion, .reduced)
        XCTAssertEqual(appearance.unselectedScale, 1)
        XCTAssertEqual(appearance.selectedScale, 1, "减少动态效果时选中卡片不放大")
        XCTAssertEqual(appearance.selectedLift, 0)
        XCTAssertEqual(appearance.surface, .glass)
        XCTAssertEqual(appearance.unselectedOpacity, PanelAppearance.fadedOpacity)
        XCTAssertFalse(appearance.prefersSolidFills)
        XCTAssertEqual(appearance.selectedStrokeWidth, 2.0)
    }

    func testAllAccessibilitySettingsTogether() {
        let appearance = resolve(reduceTransparency: true, increaseContrast: true, reduceMotion: true)
        XCTAssertEqual(appearance, PanelAppearance(
            surface: .glass, selectionHalo: true, increasedContrast: true, prefersSolidFills: true, motion: .reduced,
            unselectedOpacity: 1, unselectedSaturation: PanelAppearance.mutedSaturation,
            unselectedScale: 1, selectedScale: 1, selectedLift: 0,
            selectedStrokeWidth: 2.4, unselectedStrokeWidth: 1.5
        ))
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
