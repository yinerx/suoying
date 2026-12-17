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

    func testProhibitedAppIsExcluded() {
        let c = Fixture.candidate(app: Fixture.app(activationPolicy: .prohibited))
        XCTAssertEqual(reason(c), .prohibitedApp)
    }

    func testAccessoryAppWithNormalWindowIsKept() {
        let pelicans = Fixture.app(pid: 300, name: "Pelicans", activationPolicy: .accessory)
        let normal = Fixture.candidate(
            probe: Fixture.probe(pid: 300, title: "Pelicans"),
            app: pelicans,
            server: Fixture.server(id: 4295, pid: 300, layer: 0, onScreen: true)
        )
        XCTAssertNil(reason(normal))

        let popover = Fixture.candidate(
            probe: Fixture.probe(pid: 300, title: "Menu"),
            app: pelicans,
            server: Fixture.server(id: 4259, pid: 300, layer: 101, onScreen: true)
        )
        XCTAssertEqual(reason(popover), .nonZeroLayer)
    }

    func testEnumerationPolicySelectsRegularAndWindowedAccessoryApps() {
        let apps = [
            Fixture.app(pid: Fixture.ownPID, name: "Suoying", activationPolicy: .regular),
            Fixture.app(pid: 100, name: "Cage", activationPolicy: .regular),
            Fixture.app(pid: 200, name: "Pelicans", activationPolicy: .accessory),
            Fixture.app(pid: 201, name: "StatusOnly", activationPolicy: .accessory),
            Fixture.app(pid: 202, name: "TinyAccessory", activationPolicy: .accessory),
            Fixture.app(pid: 203, name: "HiddenAccessory", activationPolicy: .accessory),
            Fixture.app(pid: 300, name: "Helper", activationPolicy: .prohibited),
        ]
        let servers = [
            Fixture.server(id: 1, pid: 200, layer: 0, bounds: Fixture.defaultFrame, onScreen: true, alpha: 1),
            Fixture.server(id: 2, pid: 201, layer: 101, bounds: Fixture.defaultFrame, onScreen: true, alpha: 1),
            Fixture.server(id: 3, pid: 202, layer: 0, bounds: WinRect(x: 0, y: 0, width: 1, height: 1), onScreen: true, alpha: 1),
            Fixture.server(id: 4, pid: 203, layer: 0, bounds: Fixture.defaultFrame, onScreen: true, alpha: 0),
            Fixture.server(id: 5, pid: 300, layer: 0, bounds: Fixture.defaultFrame, onScreen: true, alpha: 1),
        ]
        let targets = WindowEnumerationPolicy.targetPIDs(apps: apps, servers: servers, ownPID: Fixture.ownPID)
        XCTAssertEqual(targets, [100, 200])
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

    func testSecondaryTitleOmitsEmptyAndAppNameDuplicates() {
        let distinct = Fixture.candidate(
            probe: Fixture.probe(title: "General"),
            app: Fixture.app(name: "Alcove"),
            server: nil
        )
        XCTAssertEqual(distinct.secondaryTitle, "General")

        let sameAsApp = Fixture.candidate(
            probe: Fixture.probe(title: "Alcove"),
            app: Fixture.app(name: "Alcove"),
            server: Fixture.server(title: "Other")
        )
        XCTAssertNil(sameAsApp.secondaryTitle)

        let trimmed = Fixture.candidate(
            probe: Fixture.probe(title: "  General  "),
            app: Fixture.app(name: "Alcove"),
            server: nil
        )
        XCTAssertEqual(trimmed.secondaryTitle, "General")

        let blankFallsBackToServer = Fixture.candidate(
            probe: Fixture.probe(title: "   "),
            app: Fixture.app(name: "Safari"),
            server: Fixture.server(title: "Docs")
        )
        XCTAssertEqual(blankFallsBackToServer.secondaryTitle, "Docs")

        let empty = Fixture.candidate(
            probe: Fixture.probe(title: ""),
            app: Fixture.app(name: "Safari"),
            server: nil
        )
        XCTAssertNil(empty.secondaryTitle)
    }
}
