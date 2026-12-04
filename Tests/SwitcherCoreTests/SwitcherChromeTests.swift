import XCTest
@testable import SwitcherCore

/// 朱批聚焦栏的会话模式说明。
final class SwitcherChromeTests: XCTestCase {
    func testOnlyAllAppsScopeShowsScopeLabel() {
        XCTAssertTrue(SwitcherScope.allApps.showsScopeLabel)
        XCTAssertFalse(SwitcherScope.frontApp.showsScopeLabel)
    }

}
