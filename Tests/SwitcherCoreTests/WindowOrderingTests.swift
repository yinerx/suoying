import XCTest
@testable import SwitcherCore

final class WindowOrderingTests: XCTestCase {
    private func window(_ token: Int, z: Int?, minimized: Bool = false) -> WindowCandidate {
        let server = z.map { Fixture.server(id: UInt32(token), z: $0) }
        return Fixture.candidate(probe: Fixture.probe(token: token, minimized: minimized), server: server)
    }

    private func id(_ token: Int) -> WindowIdentity { WindowIdentity(pid: 100, token: token) }

    func testWithoutMRUFallsBackToZOrder() {
        let sorted = WindowOrdering.sort([window(1, z: 2), window(2, z: 0), window(3, z: 1)], mru: MRUList())
        XCTAssertEqual(sorted.map(\.identity.token), [2, 3, 1])
    }

    func testMRUBeatsZOrder() {
        var mru = MRUList<WindowIdentity>()
        mru.touch(id(1))
        mru.touch(id(3))
        let sorted = WindowOrdering.sort([window(1, z: 2), window(2, z: 0), window(3, z: 1)], mru: mru)
        XCTAssertEqual(sorted.map(\.identity.token), [3, 1, 2])
    }

    func testMinimizedWindowsGoLastEvenIfRecent() {
        var mru = MRUList<WindowIdentity>()
        mru.touch(id(1))
        let sorted = WindowOrdering.sort([window(1, z: 0, minimized: true), window(2, z: 1)], mru: mru)
        XCTAssertEqual(sorted.map(\.identity.token), [2, 1])
    }

    func testUnmatchedWindowsAfterZOrderedOnesAndStable() {
        let sorted = WindowOrdering.sort([window(1, z: nil), window(2, z: nil), window(3, z: 5)], mru: MRUList())
        XCTAssertEqual(sorted.map(\.identity.token), [3, 1, 2])
    }

    func testEmptyInput() {
        XCTAssertTrue(WindowOrdering.sort([], mru: MRUList()).isEmpty)
    }

    func testMRUTouchMovesToFrontWithoutDuplicates() {
        var mru = MRUList<Int>()
        [1, 2, 3, 2].forEach { mru.touch($0) }
        XCTAssertEqual(mru.items, [2, 3, 1])
    }

    func testMRUCapacityDropsOldest() {
        var mru = MRUList<Int>(capacity: 2)
        [1, 2, 3].forEach { mru.touch($0) }
        XCTAssertEqual(mru.items, [3, 2])
    }

    func testMRURetainAndRemove() {
        var mru = MRUList<Int>()
        [1, 2, 3].forEach { mru.touch($0) }
        mru.retain(only: [1, 3])
        XCTAssertEqual(mru.items, [3, 1])
        mru.remove(3)
        XCTAssertEqual(mru.items, [1])
    }

    func testBuilderFiltersThenSorts() {
        let probes = [
            Fixture.probe(token: 1, title: "Back"),
            Fixture.probe(token: 2, role: "AXSheet"),
            Fixture.probe(token: 3, title: "Front", frame: WinRect(x: 0, y: 0, width: 500, height: 400))
        ]
        let servers = [
            Fixture.server(id: 33, bounds: WinRect(x: 0, y: 0, width: 500, height: 400), z: 0),
            Fixture.server(id: 11, z: 1)
        ]
        let list = WindowListBuilder.build(
            probes: probes, apps: [Fixture.app()], servers: servers,
            options: Fixture.options(), mru: MRUList()
        )
        XCTAssertEqual(list.map(\.identity.token), [3, 1])
        XCTAssertEqual(list.first?.server?.windowID, 33)
    }
}
