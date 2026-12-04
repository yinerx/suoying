import XCTest
@testable import SwitcherCore

/// 朱批聚焦栏的会话模式说明。
final class SwitcherChromeTests: XCTestCase {
    func testOnlySameAppScopeIsEmphasized() {
        XCTAssertFalse(SwitcherScope.allApps.isEmphasized)
        XCTAssertTrue(SwitcherScope.frontApp.isEmphasized)
    }

}
