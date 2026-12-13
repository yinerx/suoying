import XCTest
@testable import SwitcherCore

final class FullScreenWindowsTests: XCTestCase {
    private let frames = [Fixture.screen, Fixture.belowNotch]

    private func build(
        probes: [AXWindowProbe] = [],
        apps: [AppDescriptor] = [Fixture.app(pid: 100, name: "Chrome")],
        servers: [ServerWindow],
        options: FilterOptions? = nil,
        mru: MRUList<WindowIdentity> = MRUList(),
        remembered: [UInt32: WindowIdentity] = [:]
    ) -> [WindowCandidate] {
        WindowListBuilder.build(
            probes: probes, apps: apps, servers: servers,
            options: options ?? Fixture.options(fullScreenFrames: frames),
            mru: mru, remembered: remembered
        )
    }

    private func fullScreen(
        id: UInt32 = 50, pid: Int32 = 100, bounds: WinRect = Fixture.screen,
        title: String? = "YouTube", z: Int = 5
    ) -> ServerWindow {
        Fixture.server(id: id, pid: pid, bounds: bounds, onScreen: false, title: title, z: z)
    }

    func testFullScreenWindowOnOtherSpaceIsListed() {
        let list = build(servers: [fullScreen()])
        XCTAssertEqual(list.map(\.server?.windowID), [50])
        XCTAssertEqual(list.first?.displayTitle, "YouTube")
        XCTAssertEqual(list.first?.identity, WindowIdentity.serverOnly(pid: 100, windowID: 50))
        XCTAssertFalse(list.first?.isMinimized ?? true)
    }

    func testFullScreenBelowNotchIsListed() {
        XCTAssertEqual(build(servers: [fullScreen(bounds: Fixture.belowNotch)]).count, 1)
    }

    func testWithoutScreenFramesNothingIsAdded() {
        XCTAssertTrue(build(servers: [fullScreen()], options: Fixture.options()).isEmpty)
    }

    func testNonFullScreenOffScreenWindowStaysExcluded() {
        let elsewhere = fullScreen(bounds: WinRect(x: 0, y: 33, width: 1512, height: 900))
        XCTAssertTrue(build(servers: [elsewhere]).isEmpty, "普通的其他 Space 窗口不列")
    }

    func testOnScreenOrWrongLayerOrTransparentIsSkipped() {
        let onScreen = Fixture.server(id: 1, bounds: Fixture.screen, onScreen: true, title: "A")
        let overlay = Fixture.server(id: 2, layer: 25, bounds: Fixture.screen, onScreen: false, title: "B")
        let clear = Fixture.server(id: 3, bounds: Fixture.screen, onScreen: false, alpha: 0, title: "C")
        XCTAssertTrue(build(servers: [onScreen, overlay, clear]).isEmpty)
    }

    func testEmptyTitleIsKeptWhenItIsTheOnlyOne() {
        XCTAssertEqual(build(servers: [fullScreen(title: "")]).count, 1, "网页全屏视频窗口可能没有标题")
        XCTAssertEqual(build(servers: [fullScreen(title: nil)]).count, 1, "没有屏幕录制权限时 CG 不给标题")
    }

    func testEmptyTitleBesideTitledWindowIsTreatedAsHelper() {
        let real = fullScreen(id: 50, title: "YouTube", z: 5)
        let helper = fullScreen(id: 51, title: "", z: 2)
        XCTAssertEqual(build(servers: [real, helper]).map(\.server?.windowID), [50])
        let otherScreen = fullScreen(id: 52, bounds: WinRect(x: 1512, y: 0, width: 1920, height: 1080), title: "")
        let frames = [Fixture.screen, WinRect(x: 1512, y: 0, width: 1920, height: 1080)]
        let list = build(servers: [real, otherScreen], options: Fixture.options(fullScreenFrames: frames))
        XCTAssertEqual(list.count, 2, "别的屏幕上的空标题窗口不受影响")
    }

    func testAppRulesApply() {
        let own = fullScreen(pid: Fixture.ownPID)
        let prohibited = fullScreen(id: 51, pid: 300)
        let unrememberedAccessory = fullScreen(id: 52, pid: 301)
        let rememberedAccessory = fullScreen(id: 53, pid: 302)
        let apps = [
            Fixture.app(pid: Fixture.ownPID),
            Fixture.app(pid: 300, activationPolicy: .prohibited),
            Fixture.app(pid: 301, name: "LiveWallpaper", activationPolicy: .accessory),
            Fixture.app(pid: 302, name: "Pelicans", activationPolicy: .accessory),
        ]
        let rememberedID = WindowIdentity(pid: 302, token: 9)
        let list = build(
            apps: apps,
            servers: [own, prohibited, unrememberedAccessory, rememberedAccessory],
            remembered: [53: rememberedID]
        )
        XCTAssertEqual(list.map(\.identity), [rememberedID])
        XCTAssertTrue(build(servers: [fullScreen(pid: 999)]).isEmpty, "找不到所属应用")
    }

    func testRestrictToPIDAndHiddenApps() {
        let restricted = Fixture.options(restrictTo: 200, fullScreenFrames: frames)
        XCTAssertTrue(build(servers: [fullScreen()], options: restricted).isEmpty)
        let hidden = [Fixture.app(pid: 100, isHidden: true)]
        XCTAssertTrue(build(apps: hidden, servers: [fullScreen()]).isEmpty)
        let includeHidden = Fixture.options(includeHidden: true, fullScreenFrames: frames)
        XCTAssertEqual(build(apps: hidden, servers: [fullScreen()], options: includeHidden).count, 1)
    }

    func testDuplicatesKeepFrontmost() {
        let back = fullScreen(id: 60, z: 9)
        let front = fullScreen(id: 61, z: 2)
        XCTAssertEqual(build(servers: [back, front]).map(\.server?.windowID), [61])
        let other = fullScreen(id: 62, title: "Docs", z: 3)
        XCTAssertEqual(build(servers: [back, front, other]).count, 2)
    }

    func testRememberedWindowsAreNotMergedEvenWithSameTitle() {
        let a = WindowIdentity(pid: 100, token: 7)
        let b = WindowIdentity(pid: 100, token: 8)
        let list = build(
            servers: [fullScreen(id: 60, title: nil, z: 9), fullScreen(id: 61, title: nil, z: 2)],
            remembered: [60: a, 61: b]
        )
        XCTAssertEqual(list.map(\.identity), [b, a])
    }

    func testIdentitiesStayUnique() {
        let a = WindowIdentity(pid: 100, token: 7)
        let list = build(
            servers: [fullScreen(id: 60, title: "One", z: 9), fullScreen(id: 61, title: "Two", z: 2)],
            remembered: [60: a, 61: a]
        )
        XCTAssertEqual(list.map(\.server?.windowID), [61])
    }

    func testMatchedWindowIsNotDuplicated() {
        let probe = Fixture.probe(token: 7, title: "YouTube", frame: Fixture.screen)
        let server = Fixture.server(id: 50, bounds: Fixture.screen, onScreen: true, title: "YouTube")
        let list = build(probes: [probe], servers: [server])
        XCTAssertEqual(list.map(\.identity.token), [7])
    }

    func testRememberedIdentityRestoresMRUOrder() {
        let identity = WindowIdentity(pid: 100, token: 7)
        var mru = MRUList<WindowIdentity>()
        mru.touch(Fixture.probe(pid: 200, token: 1).identity)
        mru.touch(identity)
        let notes = Fixture.probe(pid: 200, token: 1)
        let apps = [Fixture.app(pid: 100, name: "Chrome"), Fixture.app(pid: 200)]
        let list = build(
            probes: [notes], apps: apps,
            servers: [Fixture.server(id: 10, pid: 200, z: 0), fullScreen(z: 5)],
            mru: mru, remembered: [50: identity]
        )
        XCTAssertEqual(list.map(\.identity), [identity, notes.identity])
    }

    func testRememberedIdentityStillProbedIsNotDuplicated() {
        // AX 还看得到这扇窗口但这次没配上 CG（例如刚移动），不应再补一份。
        let probe = Fixture.probe(token: 7, title: "YouTube", frame: Fixture.defaultFrame)
        let list = build(probes: [probe], servers: [fullScreen()], remembered: [50: probe.identity])
        XCTAssertEqual(list.map(\.identity.token), [7])
    }

    func testMemoryRecordsAndPrunes() {
        var memory = WindowIdentityMemory()
        let a = WindowIdentity(pid: 100, token: 1)
        let b = WindowIdentity(pid: 100, token: 2)
        memory.record([a: Fixture.server(id: 10), b: Fixture.server(id: 11)])
        XCTAssertEqual(memory.identities, [10: a, 11: b])
        memory.retain(aliveWindowIDs: [11])
        XCTAssertEqual(memory.identities, [11: b])
    }

    func testMemoryStaysOneToOne() {
        var memory = WindowIdentityMemory()
        let a = WindowIdentity(pid: 100, token: 1)
        memory.record([a: Fixture.server(id: 10)])
        memory.record([a: Fixture.server(id: 11)])
        XCTAssertEqual(memory.identities, [11: a], "同一身份改配到别的 CG 窗口时丢掉旧的")
    }

    func testServerOnlyIdentityNeverEqualsAXIdentity() {
        let server = WindowIdentity.serverOnly(pid: 1, windowID: 5)
        XCTAssertNotEqual(server, WindowIdentity(pid: 1, token: 5))
        XCTAssertEqual(server.source, .server)
        XCTAssertNotEqual(server, WindowIdentity.serverOnly(pid: 1, windowID: 6))
    }
}
