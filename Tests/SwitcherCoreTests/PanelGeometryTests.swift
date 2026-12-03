import XCTest
@testable import SwitcherCore

final class PanelGeometryTests: XCTestCase {
    private let metrics = PanelGeometry.Metrics(
        cardWidth: 212,
        cardHeight: 204,
        cardSpacing: 18,
        rowSpacing: 18,
        maxColumns: 5,
        panelPadding: 26,
        gridVerticalInset: 10,
        chromeHeight: 136,
        margin: 24,
        minContentWidth: 380,
        emptyWidth: 380,
        emptyHeight: 160,
        screenInset: 80,
        verticalScreenInset: 80
    )

    func testEmptyPanelUsesEmptySizePlusMargin() {
        let layout = PanelGeometry.layout(
            itemCount: 0, availableWidth: 1500, availableHeight: 900, metrics: metrics
        )
        XCTAssertEqual(layout.columns, 0)
        XCTAssertTrue(layout.rows.isEmpty)
        XCTAssertFalse(layout.scrollsVertically)
        XCTAssertEqual(layout.contentSize, PanelGeometry.Size(width: 380, height: 160))
        XCTAssertEqual(layout.windowSize, PanelGeometry.Size(width: 428, height: 208))
    }

    func testSingleCardUsesMinContentWidthAndCentersCard() {
        let layout = PanelGeometry.layout(
            itemCount: 1, availableWidth: 1500, availableHeight: 900, metrics: metrics
        )
        XCTAssertEqual(layout.columns, 1)
        XCTAssertEqual(layout.rowCount, 1)
        XCTAssertEqual(layout.contentSize.width, 380)
        // (380 - 212) / 2 = 84
        XCTAssertEqual(layout.rows, [PanelGeometry.Row(index: 0, range: 0..<1, leadingOffset: 84)])
        XCTAssertFalse(layout.scrollsVertically)
    }

    func testFewCardsStayOnSingleRowWithoutWrapping() {
        let layout = PanelGeometry.layout(
            itemCount: 3, availableWidth: 1500, availableHeight: 900, metrics: metrics
        )
        let rowWidth = 3 * 212.0 + 2 * 18.0
        let contentWidth = rowWidth + 52.0
        let contentHeight = 204.0 + 20.0 + 136.0
        XCTAssertEqual(layout.columns, 3)
        XCTAssertEqual(layout.rowCount, 1)
        XCTAssertEqual(layout.rows, [PanelGeometry.Row(index: 0, range: 0..<3, leadingOffset: 26)])
        XCTAssertEqual(layout.contentSize, PanelGeometry.Size(width: contentWidth, height: contentHeight))
        XCTAssertEqual(
            layout.windowSize,
            PanelGeometry.Size(width: contentWidth + 48.0, height: contentHeight + 48.0)
        )
        XCTAssertFalse(layout.scrollsVertically)
    }

    func testFiveCardsFillOneFullRow() {
        let layout = PanelGeometry.layout(
            itemCount: 5, availableWidth: 1500, availableHeight: 900, metrics: metrics
        )
        let rowWidth = 5 * 212.0 + 4 * 18.0
        let contentWidth = rowWidth + 52.0
        XCTAssertEqual(layout.columns, 5)
        XCTAssertEqual(layout.rowCount, 1)
        XCTAssertEqual(layout.contentSize.width, contentWidth)
        XCTAssertEqual(layout.rows, [PanelGeometry.Row(index: 0, range: 0..<5, leadingOffset: 26)])
    }

    func testNineCardsWrapToFiveAndFourWithCenteredSecondRow() {
        let layout = PanelGeometry.layout(
            itemCount: 9, availableWidth: 1500, availableHeight: 900, metrics: metrics
        )
        let firstRowWidth = 5 * 212.0 + 4 * 18.0
        let secondRowWidth = 4 * 212.0 + 3 * 18.0
        let contentWidth = firstRowWidth + 52.0
        let secondOffset = (contentWidth - secondRowWidth) / 2.0
        let gridHeight = 2 * 204.0 + 18.0 + 20.0
        let contentHeight = gridHeight + 136.0

        XCTAssertEqual(layout.columns, 5)
        XCTAssertEqual(layout.rowCount, 2)
        XCTAssertEqual(layout.rows, [
            PanelGeometry.Row(index: 0, range: 0..<5, leadingOffset: 26),
            PanelGeometry.Row(index: 1, range: 5..<9, leadingOffset: secondOffset)
        ])
        XCTAssertEqual(secondOffset, 141.0)
        XCTAssertEqual(layout.contentSize, PanelGeometry.Size(width: contentWidth, height: contentHeight))
        XCTAssertEqual(layout.gridContentHeight, gridHeight)
        XCTAssertEqual(layout.gridViewportHeight, gridHeight)
        XCTAssertFalse(layout.scrollsVertically)
    }

    func testSixCardsWrapToFiveAndCenteredSingleCard() {
        let layout = PanelGeometry.layout(
            itemCount: 6, availableWidth: 1500, availableHeight: 900, metrics: metrics
        )
        let contentWidth = 5 * 212.0 + 4 * 18.0 + 52.0
        let expectedOffset = (contentWidth - 212.0) / 2.0
        XCTAssertEqual(layout.columns, 5)
        XCTAssertEqual(layout.rowCount, 2)
        XCTAssertEqual(layout.rows[0], PanelGeometry.Row(index: 0, range: 0..<5, leadingOffset: 26))
        XCTAssertEqual(layout.rows[1], PanelGeometry.Row(index: 1, range: 5..<6, leadingOffset: expectedOffset))
    }

    func testNarrowScreenReducesColumnsInsteadOfClippingHorizontally() {
        // 900 - 80 = 820 usable width; inner = 768; 3 cards = 672 fits, 4 cards = 902 does not.
        let layout = PanelGeometry.layout(
            itemCount: 8, availableWidth: 900, availableHeight: 1200, metrics: metrics
        )
        let rowWidth = 3 * 212.0 + 2 * 18.0
        let contentWidth = rowWidth + 52.0
        let lastRowWidth = 2 * 212.0 + 18.0
        let lastRowOffset = (contentWidth - lastRowWidth) / 2.0

        XCTAssertEqual(layout.columns, 3)
        XCTAssertEqual(layout.rowCount, 3)
        XCTAssertEqual(layout.contentSize.width, contentWidth)
        XCTAssertEqual(layout.rows[0], PanelGeometry.Row(index: 0, range: 0..<3, leadingOffset: 26))
        XCTAssertEqual(layout.rows[1], PanelGeometry.Row(index: 1, range: 3..<6, leadingOffset: 26))
        XCTAssertEqual(layout.rows[2], PanelGeometry.Row(index: 2, range: 6..<8, leadingOffset: lastRowOffset))
    }

    func testManyRowsClampHeightToScreenAndEnableVerticalScrolling() {
        // 25 items -> 5 rows; natural height = (5*204 + 4*18 + 20) + 136 = 1248.
        // availableHeight = 760 -> maxContentHeight = 680.
        let layout = PanelGeometry.layout(
            itemCount: 25, availableWidth: 1500, availableHeight: 760, metrics: metrics
        )
        let gridHeight = 5 * 204.0 + 4 * 18.0 + 20.0
        XCTAssertEqual(layout.columns, 5)
        XCTAssertEqual(layout.rowCount, 5)
        XCTAssertTrue(layout.scrollsVertically)
        XCTAssertEqual(layout.contentSize.height, 680.0)
        XCTAssertEqual(layout.windowSize.height, 728.0)
        XCTAssertEqual(layout.gridContentHeight, gridHeight)
        XCTAssertEqual(layout.gridViewportHeight, 680.0 - 136.0)
    }

    func testTinyScreenNeverProducesNegativeDimensions() {
        let layout = PanelGeometry.layout(
            itemCount: 5, availableWidth: 40, availableHeight: 40, metrics: metrics
        )
        XCTAssertEqual(layout.contentSize, PanelGeometry.Size(width: 0, height: 0))
        XCTAssertEqual(layout.windowSize, PanelGeometry.Size(width: 48, height: 48))
        XCTAssertEqual(layout.gridViewportHeight, 0)
    }

    func testRowIndexHelper() {
        XCTAssertEqual(PanelGeometry.rowIndex(for: 0, columns: 5), 0)
        XCTAssertEqual(PanelGeometry.rowIndex(for: 4, columns: 5), 0)
        XCTAssertEqual(PanelGeometry.rowIndex(for: 5, columns: 5), 1)
        XCTAssertEqual(PanelGeometry.rowIndex(for: 8, columns: 5), 1)
        XCTAssertNil(PanelGeometry.rowIndex(for: -1, columns: 5))
        XCTAssertNil(PanelGeometry.rowIndex(for: 2, columns: 0))
    }
}
