import XCTest
@testable import SwitcherCore

final class PanelAppearanceTests: XCTestCase {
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
        let glass = PanelAppearance.resolve(style: .liquidGlass, reduceTransparency: false, increaseContrast: false)
        XCTAssertEqual(glass, PanelAppearance(surface: .glass, increasedContrast: false))
        let paper = PanelAppearance.resolve(style: .paper, reduceTransparency: false, increaseContrast: false)
        XCTAssertEqual(paper, PanelAppearance(surface: .translucentPaper, increasedContrast: false))
    }

    func testReduceTransparencyForcesSolidPaper() {
        for style in PanelStyle.allCases {
            let appearance = PanelAppearance.resolve(style: style, reduceTransparency: true, increaseContrast: false)
            XCTAssertEqual(appearance.surface, .solidPaper)
        }
    }

    func testIncreaseContrastKeepsSurface() {
        let glass = PanelAppearance.resolve(style: .liquidGlass, reduceTransparency: false, increaseContrast: true)
        XCTAssertEqual(glass, PanelAppearance(surface: .glass, increasedContrast: true))
        let paper = PanelAppearance.resolve(style: .paper, reduceTransparency: false, increaseContrast: true)
        XCTAssertEqual(paper, PanelAppearance(surface: .translucentPaper, increasedContrast: true))
    }

    func testBothAccessibilitySettings() {
        let appearance = PanelAppearance.resolve(style: .liquidGlass, reduceTransparency: true, increaseContrast: true)
        XCTAssertEqual(appearance, PanelAppearance(surface: .solidPaper, increasedContrast: true))
    }
}
