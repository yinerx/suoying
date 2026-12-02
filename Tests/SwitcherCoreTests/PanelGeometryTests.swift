import XCTest
@testable import SwitcherCore

final class PanelGeometryTests: XCTestCase {
    private let metrics = PanelGeometry.Metrics(
        cardWidth: 220, cardHeight: 208, cardSpacing: 14,
        panelPadding: 22, chromeHeight: 94, margin: 24
    )

    func testEmptyPanelAddsMarginOnAllSides() {
        let size = PanelGeometry.windowSize(itemCount: 0, availableWidth: 1500, metrics: metrics)
        XCTAssertEqual(size, PanelGeometry.Size(width: 380 + 48, height: 160 + 48))
    }

    func testCardsFitWithoutClamping() {
        let size = PanelGeometry.windowSize(itemCount: 3, availableWidth: 1500, metrics: metrics)
        // Split so the CI compiler can type-check in reasonable time.
        let cards = 3 * 220.0
        let spacing = 2 * 14.0
        let padding = 2 * 22.0
        let content = cards + spacing + padding
        XCTAssertEqual(size, PanelGeometry.Size(width: content + 48, height: 208 + 94 + 48))
    }

    func testContentWidthClampedToScreenButMarginKept() {
        let size = PanelGeometry.windowSize(itemCount: 20, availableWidth: 1000, metrics: metrics)
        XCTAssertEqual(size.width, 1000 - 80 + 48)
        XCTAssertEqual(size.height, 208 + 94 + 48)
    }

    func testTinyScreenNeverGoesNegative() {
        let size = PanelGeometry.windowSize(itemCount: 5, availableWidth: 40, metrics: metrics)
        XCTAssertEqual(size.width, 48)
    }

    func testSingleCardHasNoSpacing() {
        let content = PanelGeometry.contentSize(itemCount: 1, metrics: metrics)
        XCTAssertEqual(content.width, 220 + 44)
    }
}
