import XCTest
@testable import SwitcherCore

/// 切换判定（所有方式的前台切换、梭影提交去重、面板与锁屏的短暂前台变化）与阻止显示器休眠的断言判断。
final class SwitchDetectorTests: XCTestCase {
    private let own = "io.github.yinerx.suoying"
    private let xcode = AppRef(bundleID: "com.apple.dt.Xcode", name: "Xcode")
    private let safari = AppRef(bundleID: "com.apple.Safari", name: "Safari")
    private let terminal = AppRef(bundleID: "com.apple.Terminal", name: "终端")
    private var suoying: AppRef { AppRef(bundleID: own, name: "梭影") }
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func record(_ outcome: SwitchDetector.Outcome) -> SwitchRecord? {
        if case .switched(let record) = outcome { return record }
        return nil
    }

    func testAnyForegroundChangeIsASwitch() {
        var detector = SwitchDetector(frontmost: xcode, ownBundleID: own)
        // 例如用 Raycast 给 Safari 设的快捷键切过去：没有梭影提交。
        let first = record(detector.activate(safari, at: start))
        XCTAssertEqual(first?.source, xcode)
        XCTAssertEqual(first?.target, safari)
        XCTAssertEqual(first?.trigger, .other)
        XCTAssertEqual(first?.confirm, .other)
        XCTAssertFalse(first?.isSameApp ?? true)
    }

    func testSameAppAndUnknownSourceAreNotSwitches() {
        var detector = SwitchDetector(frontmost: nil, ownBundleID: own)
        XCTAssertEqual(detector.activate(xcode, at: start), .noSwitch, "不知道之前的前台 App")
        XCTAssertEqual(detector.activate(xcode, at: start.addingTimeInterval(1)), .noSwitch, "前后同一个 App")
        XCTAssertEqual(detector.activate(nil, at: start.addingTimeInterval(2)), .ignored)
        XCTAssertEqual(detector.frontmost, xcode)
    }

    func testSwitcherCommitIsCountedOnceWithItsTrigger() {
        var detector = SwitchDetector(frontmost: xcode, ownBundleID: own)
        detector.beginSession()
        detector.endSession()
        detector.noteCommit(SwitcherCommit(targetBundleID: terminal.bundleID, trigger: .commandShiftTab, confirm: .enterKey, date: start))
        let switched = record(detector.activate(terminal, at: start.addingTimeInterval(0.2)))
        XCTAssertEqual(switched?.trigger, .commandShiftTab)
        XCTAssertEqual(switched?.confirm, .enterKey)
        XCTAssertEqual(switched?.source, xcode)
        // 提交只用一次：之后再切回去是另一种方式。
        XCTAssertEqual(record(detector.activate(xcode, at: start.addingTimeInterval(1)))?.trigger, .other)
    }

    func testStaleOrMismatchedCommitIsNotUsed() {
        var detector = SwitchDetector(frontmost: xcode, ownBundleID: own)
        detector.noteCommit(SwitcherCommit(targetBundleID: terminal.bundleID, trigger: .commandTab, confirm: .releaseModifier, date: start))
        XCTAssertEqual(record(detector.activate(safari, at: start.addingTimeInterval(0.5)))?.trigger, .other, "目标不符")
        XCTAssertEqual(
            record(detector.activate(terminal, at: start.addingTimeInterval(SwitchDetector.commitWindow + 1)))?.trigger,
            .other, "过期的提交作废"
        )
    }

    func testSuoyingActivatedDuringSessionIsIgnored() {
        var detector = SwitchDetector(frontmost: xcode, ownBundleID: own)
        detector.beginSession()
        XCTAssertEqual(detector.activate(suoying, at: start), .ignored, "面板若让梭影短暂成为前台，不记 Xcode → 梭影")
        detector.noteCommit(SwitcherCommit(targetBundleID: safari.bundleID, trigger: .commandTab, confirm: .releaseModifier, date: start))
        detector.endSession()
        let switched = record(detector.activate(safari, at: start.addingTimeInterval(0.1)))
        XCTAssertEqual(switched?.source, xcode, "记为 Xcode → Safari，不是 梭影 → Safari")
        XCTAssertEqual(switched?.trigger, .commandTab)
    }

    func testSwitchingToSuoyingItselfCounts() {
        var detector = SwitchDetector(frontmost: xcode, ownBundleID: own)
        // 打开主窗口：梭影自己成为前台，是真实的切换。
        XCTAssertEqual(record(detector.activate(suoying, at: start))?.target, suoying)
        // 会话中切到梭影自己的主窗口（提交的目标就是梭影）也算。
        _ = detector.activate(xcode, at: start.addingTimeInterval(1))
        detector.beginSession()
        detector.noteCommit(SwitcherCommit(targetBundleID: own, trigger: .commandTab, confirm: .releaseModifier, date: start.addingTimeInterval(2)))
        XCTAssertEqual(record(detector.activate(suoying, at: start.addingTimeInterval(2.1)))?.trigger, .commandTab)
    }

    func testLoginWindowIsIgnoredAndResyncDoesNotCount() {
        var detector = SwitchDetector(frontmost: xcode, ownBundleID: own)
        let login = AppRef(bundleID: "com.apple.loginwindow", name: "loginwindow")
        XCTAssertEqual(detector.activate(login, at: start), .ignored)
        XCTAssertEqual(detector.activate(xcode, at: start.addingTimeInterval(60)), .noSwitch, "解锁回到原 App 不是切换")
        detector.resync(safari)
        XCTAssertEqual(detector.frontmost, safari)
        XCTAssertEqual(record(detector.activate(terminal, at: start.addingTimeInterval(61)))?.source, safari)
    }

    // MARK: 阻止显示器休眠的断言

    func testDisplaySleepAssertionOwnedOrOnBehalfOfPID() {
        let assertions: [Int32: [[String: Any]]] = [
            100: [["AssertType": "PreventUserIdleSystemSleep"]],
            200: [["AssertType": "PreventUserIdleDisplaySleep"]],
            300: [["AssertType": "NoDisplaySleepAssertion", "AssertionOnBehalfOfPID": NSNumber(value: 400)]],
        ]
        XCTAssertFalse(DisplaySleepAssertions.preventsDisplaySleep(pid: 100, assertionsByPID: assertions), "只阻止系统睡眠不算")
        XCTAssertTrue(DisplaySleepAssertions.preventsDisplaySleep(pid: 200, assertionsByPID: assertions))
        XCTAssertTrue(DisplaySleepAssertions.preventsDisplaySleep(pid: 400, assertionsByPID: assertions), "辅助进程代 App 持有")
        XCTAssertFalse(DisplaySleepAssertions.preventsDisplaySleep(pid: 500, assertionsByPID: assertions))
        XCTAssertFalse(DisplaySleepAssertions.preventsDisplaySleep(pid: 200, assertionsByPID: [:]))
    }
}
