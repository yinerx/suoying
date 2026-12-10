import XCTest
@testable import SwitcherCore

/// 同一个 App 内的窗口切换（不经梭影）：只认前台 App 的标准窗口之间的切换，过滤 App 切换带来的重新聚焦、
/// 新建 / 关闭 / 最小化窗口、对话框与面板，并且不和梭影自己的同应用切窗重复。
final class WindowSwitchDetectorTests: XCTestCase {
    private let pid: Int32 = 501
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func window(_ token: Int, pid: Int32 = 501) -> WindowIdentity {
        WindowIdentity(pid: pid, token: token)
    }

    private func sample(
        _ token: Int, at seconds: TimeInterval, subrole: String = "AXStandardWindow", role: String = "AXWindow",
        known: Bool = true, previousGone: Bool = false, pid: Int32 = 501
    ) -> WindowFocusSample {
        WindowFocusSample(
            pid: pid, window: window(token, pid: pid), role: role, subrole: subrole,
            isKnownWindow: known, previousWindowGone: previousGone, date: start.addingTimeInterval(seconds)
        )
    }

    /// App 刚到前台、焦点落在窗口 1 上（不计），之后用户换到窗口 2。
    private func activatedDetector() -> WindowSwitchDetector {
        var detector = WindowSwitchDetector()
        detector.appActivated(pid: pid, at: start)
        XCTAssertFalse(detector.focusChanged(sample(1, at: 0.1), isFrontmost: true), "App 切换带来的重新聚焦不算")
        return detector
    }

    func testSwitchBetweenStandardWindowsCounts() {
        var detector = activatedDetector()
        XCTAssertTrue(detector.focusChanged(sample(2, at: 5), isFrontmost: true))
        XCTAssertTrue(detector.focusChanged(sample(1, at: 8), isFrontmost: true), "再换回去又是一次")
        XCTAssertFalse(detector.focusChanged(sample(1, at: 9), isFrontmost: true), "同一扇窗口不算")
    }

    func testFirstFocusWithoutHistoryDoesNotCount() {
        var detector = WindowSwitchDetector()
        XCTAssertFalse(detector.focusChanged(sample(1, at: 10), isFrontmost: true), "不知道上一扇窗口")
        XCTAssertTrue(detector.focusChanged(sample(2, at: 12), isFrontmost: true))
    }

    func testRefocusAroundAppActivationIsIgnoredEitherOrder() {
        var detector = activatedDetector()
        // AX 通知比 NSWorkspace 通知早到：焦点变化在激活之前 0.3 秒，也算 App 切换带来的。
        detector.appActivated(pid: pid, at: start.addingTimeInterval(20.3))
        XCTAssertFalse(detector.focusChanged(sample(2, at: 20), isFrontmost: true))
        XCTAssertTrue(detector.focusChanged(sample(1, at: 25), isFrontmost: true))
    }

    func testBackgroundAppFocusIsIgnored() {
        var detector = activatedDetector()
        XCTAssertFalse(detector.focusChanged(sample(2, at: 5), isFrontmost: false))
    }

    func testDialogsSheetsAndPanelsAreIgnored() {
        var detector = activatedDetector()
        XCTAssertFalse(detector.focusChanged(sample(9, at: 5, subrole: "AXDialog"), isFrontmost: true))
        XCTAssertFalse(detector.focusChanged(sample(8, at: 6, subrole: "AXFloatingWindow"), isFrontmost: true))
        XCTAssertFalse(detector.focusChanged(sample(7, at: 7, subrole: "AXUnknown", role: "AXSheet"), isFrontmost: true))
        // 从对话框回到原来的窗口：上一扇标准窗口还是 1，不算。
        XCTAssertFalse(detector.focusChanged(sample(1, at: 8), isFrontmost: true))
        XCTAssertFalse(WindowSwitchDetector.isStandardWindow(WindowFocusSample(
            pid: pid, window: window(3), role: nil, subrole: nil, isKnownWindow: true, previousWindowGone: false, date: start
        )))
    }

    func testNewClosedOrMinimizedWindowsAreIgnored() {
        var detector = activatedDetector()
        XCTAssertFalse(detector.focusChanged(sample(2, at: 5, known: false), isFrontmost: true), "新建的窗口")
        XCTAssertFalse(detector.focusChanged(sample(1, at: 6, previousGone: true), isFrontmost: true), "上一扇关闭或最小化后焦点挪过来")
        XCTAssertTrue(detector.focusChanged(sample(2, at: 7), isFrontmost: true), "之后正常切换照常计")
    }

    func testSwitcherSameAppSwitchIsNotCountedTwice() {
        var detector = activatedDetector()
        detector.noteSwitcherWindow(window(2), at: start.addingTimeInterval(5))
        XCTAssertFalse(detector.focusChanged(sample(2, at: 5.2), isFrontmost: true), "梭影已经按提交计过")
        XCTAssertTrue(detector.focusChanged(sample(1, at: 6), isFrontmost: true), "之后用别的方式换回去要计")
    }

    func testSwitcherNoteExpiresOrMismatches() {
        var detector = activatedDetector()
        detector.noteSwitcherWindow(window(3), at: start.addingTimeInterval(5))
        XCTAssertTrue(detector.focusChanged(sample(2, at: 5.5), isFrontmost: true), "焦点到的不是梭影选的那扇")
        XCTAssertTrue(
            detector.focusChanged(sample(3, at: 5 + WindowSwitchDetector.switcherWindow + 1), isFrontmost: true),
            "过期的记录作废"
        )
    }

    func testWindowsAreTrackedPerApp() {
        var detector = activatedDetector()
        let other: Int32 = 777
        detector.appActivated(pid: other, at: start.addingTimeInterval(10))
        XCTAssertFalse(detector.focusChanged(sample(1, at: 10.1, pid: other), isFrontmost: true))
        XCTAssertTrue(detector.focusChanged(sample(2, at: 15, pid: other), isFrontmost: true))
        // 回到第一个 App：重新聚焦到窗口 1 不算，它的上一扇窗口仍是 1。
        detector.appActivated(pid: pid, at: start.addingTimeInterval(20))
        XCTAssertFalse(detector.focusChanged(sample(1, at: 20.2), isFrontmost: true))
    }
}
