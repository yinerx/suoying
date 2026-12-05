import XCTest
@testable import SwitcherCore

final class WindowFilterTests: XCTestCase {
    private func reason(
        _ candidate: WindowCandidate, _ options: FilterOptions = Fixture.options()
    ) -> ExclusionReason? {
        WindowFilter.exclusionReason(for: candidate, options: options)
    }

    func testNormalWindowOnCurrentSpaceIsKept() {
        XCTAssertNil(reason(Fixture.candidate()))
    }

    func testOwnAppIsExcluded() {
        let c = Fixture.candidate(probe: Fixture.probe(pid: Fixture.ownPID), server: nil)
        XCTAssertEqual(reason(c), .ownApp)
    }

    func testRestrictToPIDExcludesOtherApps() {
        let options = Fixture.options(restrictTo: 200)
        XCTAssertEqual(reason(Fixture.candidate(), options), .otherApp)
        let same = Fixture.candidate(probe: Fixture.probe(pid: 200), server: Fixture.server(pid: 200))
        XCTAssertNil(reason(same, options))
    }

    func testNonRegularAppIsExcluded() {
        let c = Fixture.candidate(app: Fixture.app(isRegular: false))
        XCTAssertEqual(reason(c), .notRegularApp)
    }

    func testNonWindowRoleIsExcluded() {
        XCTAssertEqual(reason(Fixture.candidate(probe: Fixture.probe(role: "AXButton"))), .notAWindow)
        XCTAssertEqual(reason(Fixture.candidate(probe: Fixture.probe(role: nil))), .notAWindow)
    }

    func testSubroles() {
        XCTAssertNil(reason(Fixture.candidate(probe: Fixture.probe(subrole: "AXDialog"))))
        XCTAssertEqual(
            reason(Fixture.candidate(probe: Fixture.probe(subrole: "AXFloatingWindow"))),
            .unsupportedSubrole
        )
        XCTAssertEqual(reason(Fixture.candidate(probe: Fixture.probe(subrole: nil))), .unsupportedSubrole)
    }

    func testMissingFrameIsExcluded() {
        XCTAssertEqual(reason(Fixture.candidate(probe: Fixture.probe(frame: nil))), .noGeometry)
    }

    func testZeroSizeAndTinyWindowsAreExcluded() {
        let zero = WinRect(x: 0, y: 0, width: 0, height: 0)
        XCTAssertEqual(reason(Fixture.candidate(probe: Fixture.probe(frame: zero), server: nil)), .tooSmall)
        let thin = WinRect(x: 0, y: 0, width: 800, height: 20)
        XCTAssertEqual(reason(Fixture.candidate(probe: Fixture.probe(frame: thin), server: nil)), .tooSmall)
    }

    func testUntitledSmallWindowIsGhost() {
        let small = WinRect(x: 0, y: 0, width: 100, height: 80)
        let untitled = Fixture.candidate(probe: Fixture.probe(title: "", frame: small), server: nil)
        XCTAssertEqual(reason(untitled), .ghost)
        let titled = Fixture.candidate(probe: Fixture.probe(title: "Tiny", frame: small), server: nil)
        XCTAssertNil(reason(titled))
    }

    func testUntitledLargeWindowIsKept() {
        XCTAssertNil(reason(Fixture.candidate(probe: Fixture.probe(title: nil))))
    }

    func testNonZeroLayerIsExcluded() {
        XCTAssertEqual(reason(Fixture.candidate(server: Fixture.server(layer: 3))), .nonZeroLayer)
        XCTAssertEqual(reason(Fixture.candidate(server: Fixture.server(layer: 25))), .nonZeroLayer)
    }

    func testTransparentWindowIsExcluded() {
        XCTAssertEqual(reason(Fixture.candidate(server: Fixture.server(alpha: 0))), .transparent)
    }

    func testHiddenAppDependsOnOption() {
        let c = Fixture.candidate(app: Fixture.app(isHidden: true), server: Fixture.server(onScreen: false))
        XCTAssertEqual(reason(c), .appHidden)
        XCTAssertNil(reason(c, Fixture.options(includeHidden: true)), "隐藏应用的窗口不在屏幕上，但不应被当成其他 Space")
    }

    func testMinimizedDependsOnOption() {
        let c = Fixture.candidate(probe: Fixture.probe(minimized: true), server: Fixture.server(onScreen: false))
        XCTAssertNil(reason(c), "默认包含最小化窗口（方案 MVP）")
        XCTAssertEqual(reason(c, Fixture.options(includeMinimized: false)), .minimized)
    }

    func testOffScreenNonMinimizedWindowIsOnOtherSpace() {
        XCTAssertEqual(reason(Fixture.candidate(server: Fixture.server(onScreen: false))), .otherSpace)
    }

    func testOffScreenFullScreenWindowIsNotTreatedAsOtherSpace() {
        let server = Fixture.server(bounds: Fixture.screen, onScreen: false)
        let c = Fixture.candidate(probe: Fixture.probe(frame: Fixture.screen), server: server)
        XCTAssertEqual(reason(c), .otherSpace, "不知道屏幕尺寸时照旧当作其他 Space")
        XCTAssertNil(reason(c, Fixture.options(fullScreenFrames: [Fixture.screen])))
    }

    func testUnmatchedWindowIsKeptBecauseSpaceIsUnknown() {
        XCTAssertNil(reason(Fixture.candidate(server: nil)))
    }

    func testApplyKeepsOrderOfSurvivors() {
        let a = Fixture.candidate(probe: Fixture.probe(token: 1))
        let b = Fixture.candidate(probe: Fixture.probe(token: 2), server: Fixture.server(onScreen: false))
        let c = Fixture.candidate(probe: Fixture.probe(token: 3))
        let kept = WindowFilter.apply([a, b, c], options: Fixture.options())
        XCTAssertEqual(kept.map(\.identity.token), [1, 3])
    }

    func testDisplayTitleFallsBackToAppName() {
        let c = Fixture.candidate(probe: Fixture.probe(title: ""), app: Fixture.app(name: "Safari"), server: nil)
        XCTAssertEqual(c.displayTitle, "Safari")
        let fromServer = Fixture.candidate(probe: Fixture.probe(title: nil), server: Fixture.server(title: "CG"))
        XCTAssertEqual(fromServer.displayTitle, "CG")
    }
}
