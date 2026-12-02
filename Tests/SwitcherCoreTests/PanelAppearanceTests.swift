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

    func testDefaultSettingsFadeShrinkAndLift() {
        let appearance = resolve()
        XCTAssertEqual(appearance, PanelAppearance(
            surface: .glass, increasedContrast: false, motion: .fluid,
            unselectedOpacity: PanelAppearance.fadedOpacity, unselectedSaturation: 1,
            unselectedScale: PanelAppearance.shrunkScale, selectedLift: PanelAppearance.liftDistance
        ))
    }

    /// 减少透明度：不再强制换成纸面，玻璃交给系统变磨砂；缩略图不再半透明，改用降饱和区分。
    func testReduceTransparencyKeepsSurfaceAndStopsFading() {
        for style in PanelStyle.allCases {
            let appearance = resolve(style, reduceTransparency: true)
            XCTAssertEqual(appearance.surface, resolve(style).surface)
            XCTAssertEqual(appearance.unselectedOpacity, 1)
            XCTAssertEqual(appearance.unselectedSaturation, PanelAppearance.mutedSaturation)
            XCTAssertFalse(appearance.increasedContrast)
        }
    }

    func testIncreaseContrastStopsFadingAndKeepsSurface() {
        for style in PanelStyle.allCases {
            let appearance = resolve(style, increaseContrast: true)
            XCTAssertEqual(appearance.surface, resolve(style).surface)
            XCTAssertTrue(appearance.increasedContrast)
            XCTAssertEqual(appearance.unselectedOpacity, 1)
            XCTAssertEqual(appearance.unselectedSaturation, PanelAppearance.mutedSaturation)
        }
    }

    func testReduceMotionRemovesScaleAndLift() {
        let appearance = resolve(reduceMotion: true)
        XCTAssertEqual(appearance.motion, .reduced)
        XCTAssertEqual(appearance.unselectedScale, 1)
        XCTAssertEqual(appearance.selectedLift, 0)
        XCTAssertEqual(appearance.surface, .glass)
        XCTAssertEqual(appearance.unselectedOpacity, PanelAppearance.fadedOpacity)
    }

    func testAllAccessibilitySettingsTogether() {
        let appearance = resolve(reduceTransparency: true, increaseContrast: true, reduceMotion: true)
        XCTAssertEqual(appearance, PanelAppearance(
            surface: .glass, increasedContrast: true, motion: .reduced,
            unselectedOpacity: 1, unselectedSaturation: PanelAppearance.mutedSaturation,
            unselectedScale: 1, selectedLift: 0
        ))
    }
}
