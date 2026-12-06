import Foundation
import XCTest
@testable import SwitcherCore

final class OnboardingUIStateTests: XCTestCase {
    static let strings = OnboardingUIState.Strings(
        title: "欢迎使用梭影", subtitle: "s", accessibilityTitle: "辅助功能", accessibilityDetail: "a",
        screenTitle: "屏幕录制", screenDetail: "b", granted: "已授权", pending: "待授权", request: "请求授权",
        openSettings: "打开系统设置", relaunchHint: "h", relaunch: "重新启动梭影", ready: "一切就绪", done: "完成"
    )

    private func state(ax: Bool, screen: Bool, inset: Double = 28) -> OnboardingUIState {
        OnboardingUIState(
            seq: 3, accessibility: ax, screenRecording: screen, titlebarInset: inset,
            appearance: .init(dark: true, increasedContrast: false, reducedMotion: true),
            images: .init(appIcon: "/tmp/icon.png"), strings: Self.strings
        )
    }

    func testAllGrantedNeedsBoth() {
        XCTAssertTrue(state(ax: true, screen: true).allGranted)
        XCTAssertFalse(state(ax: true, screen: false).allGranted)
        XCTAssertFalse(state(ax: false, screen: true).allGranted)
    }

    func testNegativeTitlebarInsetIsClamped() {
        XCTAssertEqual(state(ax: true, screen: true, inset: -5).titlebarInset, 0)
    }

    func testEncodesTheFieldsTheUIReads() throws {
        let data = try JSONEncoder().encode(state(ax: true, screen: false))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, SwitcherUIState.protocolVersion)
        XCTAssertEqual(object["seq"] as? Int, 3)
        XCTAssertEqual(object["accessibility"] as? Bool, true)
        XCTAssertEqual(object["screenRecording"] as? Bool, false)
        XCTAssertEqual(object["allGranted"] as? Bool, false)
        let images = try XCTUnwrap(object["images"] as? [String: Any])
        XCTAssertEqual(images["appIcon"] as? String, "/tmp/icon.png")
        XCTAssertNil(images["granted"], "缺的图不写字段，界面按缺失处理")
        let strings = try XCTUnwrap(object["strings"] as? [String: Any])
        XCTAssertEqual(strings.count, 14)
        let appearance = try XCTUnwrap(object["appearance"] as? [String: Any])
        XCTAssertEqual(appearance["dark"] as? Bool, true)
    }

    func testRoundTrips() throws {
        let original = state(ax: false, screen: true)
        let decoded = try JSONDecoder().decode(OnboardingUIState.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded, original)
    }

    func testRouteName() {
        XCTAssertEqual(OnboardingUIState.route, "onboarding")
    }
}

final class OnboardingUIMessageTests: XCTestCase {
    func testKind() {
        XCTAssertEqual(OnboardingUIMessage.kind(fromJSON: #"{"kind":"accessibility"}"#), .accessibility)
        XCTAssertEqual(OnboardingUIMessage.kind(fromJSON: #"{"kind":"screenRecording"}"#), .screenRecording)
        XCTAssertNil(OnboardingUIMessage.kind(fromJSON: #"{"kind":"camera"}"#))
        XCTAssertNil(OnboardingUIMessage.kind(fromJSON: "null"))
        XCTAssertNil(OnboardingUIMessage.kind(fromJSON: "not json"))
    }

    func testHeight() {
        XCTAssertEqual(OnboardingUIMessage.height(fromJSON: #"{"height":412.5}"#), 412.5)
        XCTAssertNil(OnboardingUIMessage.height(fromJSON: #"{"height":0}"#))
        XCTAssertNil(OnboardingUIMessage.height(fromJSON: #"{"height":-3}"#))
        XCTAssertNil(OnboardingUIMessage.height(fromJSON: #"{"height":100000}"#))
        XCTAssertNil(OnboardingUIMessage.height(fromJSON: #"{"height":"tall"}"#))
        XCTAssertNil(OnboardingUIMessage.height(fromJSON: "{}"))
    }

    func testAllNamesAreDistinct() {
        XCTAssertEqual(Set(OnboardingUIMessage.all).count, OnboardingUIMessage.all.count)
    }

    func testPermissionKindRawValuesMatchTheUI() {
        XCTAssertEqual(PermissionKind.allCases.map(\.rawValue), ["accessibility", "screenRecording"])
    }
}
