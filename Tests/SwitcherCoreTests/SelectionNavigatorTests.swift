import XCTest
@testable import SwitcherCore

final class SelectionNavigatorTests: XCTestCase {
    func testInitialSelection() {
        XCTAssertNil(SelectionNavigator.initial(count: 0, direction: .forward))
        XCTAssertEqual(SelectionNavigator.initial(count: 1, direction: .forward), 0)
        XCTAssertEqual(SelectionNavigator.initial(count: 1, direction: .backward), 0)
        XCTAssertEqual(SelectionNavigator.initial(count: 5, direction: .forward), 1)
        XCTAssertEqual(SelectionNavigator.initial(count: 5, direction: .backward), 4)
    }

    func testStepWrapsAround() {
        XCTAssertEqual(SelectionNavigator.step(from: 2, count: 3, direction: .forward), 0)
        XCTAssertEqual(SelectionNavigator.step(from: 0, count: 3, direction: .backward), 2)
        XCTAssertEqual(SelectionNavigator.step(from: 1, count: 3, direction: .forward), 2)
        XCTAssertEqual(SelectionNavigator.step(from: 1, count: 3, direction: .backward), 0)
    }

    func testStepOnEmptyList() {
        XCTAssertNil(SelectionNavigator.step(from: nil, count: 0, direction: .forward))
        XCTAssertNil(SelectionNavigator.step(from: 3, count: 0, direction: .backward))
    }

    func testStepOnSingleItemStaysPut() {
        XCTAssertEqual(SelectionNavigator.step(from: 0, count: 1, direction: .forward), 0)
        XCTAssertEqual(SelectionNavigator.step(from: 0, count: 1, direction: .backward), 0)
    }

    func testStepFromNothingOrOutOfRange() {
        XCTAssertEqual(SelectionNavigator.step(from: nil, count: 4, direction: .forward), 0)
        XCTAssertEqual(SelectionNavigator.step(from: nil, count: 4, direction: .backward), 3)
        XCTAssertEqual(SelectionNavigator.step(from: 9, count: 4, direction: .forward), 0)
    }

    func testReconcileKeepsSameWindow() {
        XCTAssertEqual(SelectionNavigator.reconcile(selectedID: "b", previousIndex: 1, newIDs: ["x", "a", "b"]), 2)
    }

    func testReconcileClampsWhenWindowDisappears() {
        XCTAssertEqual(SelectionNavigator.reconcile(selectedID: "z", previousIndex: 5, newIDs: ["a", "b"]), 1)
        XCTAssertEqual(SelectionNavigator.reconcile(selectedID: "z", previousIndex: 0, newIDs: ["a", "b"]), 0)
        XCTAssertNil(SelectionNavigator.reconcile(selectedID: "z", previousIndex: nil, newIDs: ["a"]))
    }

    func testReconcileEmptyList() {
        XCTAssertNil(SelectionNavigator.reconcile(selectedID: "a", previousIndex: 0, newIDs: [String]()))
    }

    func testThumbnailSizingFitsWithoutUpscaling() {
        let fitted = ThumbnailSizing.captureSize(
            windowWidth: 1600, windowHeight: 1000, maxWidth: 320, maxHeight: 200, pixelScale: 2
        )
        XCTAssertEqual(fitted, ThumbnailSizing.PixelSize(width: 640, height: 400))
        let small = ThumbnailSizing.captureSize(
            windowWidth: 100, windowHeight: 50, maxWidth: 320, maxHeight: 200, pixelScale: 1
        )
        XCTAssertEqual(small, ThumbnailSizing.PixelSize(width: 100, height: 50))
        XCTAssertNil(ThumbnailSizing.captureSize(
            windowWidth: 0, windowHeight: 50, maxWidth: 320, maxHeight: 200, pixelScale: 2
        ))
    }
}
