import XCTest
@testable import SwitcherCore

final class WindowMatcherTests: XCTestCase {
    func testMatchesBySamePIDAndFrame() {
        let probe = Fixture.probe()
        let servers = [Fixture.server(id: 7, pid: 999), Fixture.server(id: 8)]
        let result = WindowMatcher.match(probes: [probe], servers: servers)
        XCTAssertEqual(result[probe.identity]?.windowID, 8)
    }

    func testFrameWithinToleranceMatches() {
        let shifted = WinRect(x: 101, y: 101, width: 799, height: 600)
        let result = WindowMatcher.match(probes: [Fixture.probe()], servers: [Fixture.server(bounds: shifted)])
        XCTAssertEqual(result.count, 1)
    }

    func testFrameOutsideToleranceDoesNotMatch() {
        let moved = WinRect(x: 300, y: 100, width: 800, height: 600)
        let result = WindowMatcher.match(probes: [Fixture.probe()], servers: [Fixture.server(bounds: moved)])
        XCTAssertTrue(result.isEmpty)
    }

    func testProbeWithoutFrameDoesNotMatch() {
        let result = WindowMatcher.match(probes: [Fixture.probe(frame: nil)], servers: [Fixture.server()])
        XCTAssertTrue(result.isEmpty)
    }

    func testTitleBreaksTieBetweenStackedWindows() {
        let a = Fixture.probe(token: 1, title: "A")
        let b = Fixture.probe(token: 2, title: "B")
        let servers = [Fixture.server(id: 20, title: "B", z: 0), Fixture.server(id: 21, title: "A", z: 1)]
        let result = WindowMatcher.match(probes: [a, b], servers: servers)
        XCTAssertEqual(result[a.identity]?.windowID, 21)
        XCTAssertEqual(result[b.identity]?.windowID, 20)
    }

    func testEachServerWindowIsUsedOnce() {
        let a = Fixture.probe(token: 1, title: nil)
        let b = Fixture.probe(token: 2, title: nil)
        let result = WindowMatcher.match(probes: [a, b], servers: [Fixture.server(id: 30)])
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[a.identity]?.windowID, 30)
    }

    func testMissingServerTitleDoesNotPreventMatch() {
        let result = WindowMatcher.match(probes: [Fixture.probe(title: "Doc")], servers: [Fixture.server(title: nil)])
        XCTAssertEqual(result.count, 1)
    }

    func testCombineDropsProbesWithoutApp() {
        let probes = [Fixture.probe(pid: 100, token: 1), Fixture.probe(pid: 555, token: 2)]
        let combined = WindowListBuilder.combine(probes: probes, apps: [Fixture.app(pid: 100)], servers: [])
        XCTAssertEqual(combined.map(\.identity.token), [1])
    }
}
