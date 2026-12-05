import Foundation
import XCTest
@testable import SwitcherCore

final class SwitcherUIStateTests: XCTestCase {
    private let strings = SwitcherUIState.Strings(empty: "空", scopeAll: "全部", minimized: "已收起")

    private func item(_ id: String, minimized: Bool = false) -> SwitcherUIState.Item {
        SwitcherUIState.Item(
            id: id, title: "标题 \(id)", appName: "应用", icon: "/data/icons/1.png",
            thumbnail: nil, minimized: minimized
        )
    }

    private func state(
        items: [SwitcherUIState.Item],
        selection: Int?,
        scope: SwitcherScope = .allApps,
        style: PanelStyle = .liquidGlass
    ) -> SwitcherUIState {
        let appearance = PanelAppearance.resolve(
            style: style, reduceTransparency: false, increaseContrast: false, reduceMotion: false
        )
        let layout = PanelGeometry.layout(
            itemCount: items.count, availableWidth: 1440, availableHeight: 900, metrics: PanelDimensions.metrics
        )
        return SwitcherUIState(
            seq: 7, presented: true, scope: scope, items: items, selection: selection,
            scrollToSelection: true, appearance: .init(appearance, dark: false), layout: layout, strings: strings
        )
    }

    func testSelectionIsClampedToItems() {
        XCTAssertEqual(state(items: [item("a"), item("b")], selection: 5).selection, 1)
        XCTAssertEqual(state(items: [item("a"), item("b")], selection: -3).selection, 0)
        XCTAssertNil(state(items: [], selection: 0).selection)
        XCTAssertNil(state(items: [item("a")], selection: nil).selection)
    }

    func testScopeLabelFollowsScope() {
        XCTAssertTrue(state(items: [item("a")], selection: 0, scope: .allApps).showsScopeLabel)
        XCTAssertFalse(state(items: [item("a")], selection: 0, scope: .frontApp).showsScopeLabel)
    }

    func testLayoutRowsMirrorPanelGeometry() {
        let items = (0..<7).map { item("w\($0)") }
        let encoded = state(items: items, selection: 0).layout
        let geometry = PanelGeometry.layout(
            itemCount: 7, availableWidth: 1440, availableHeight: 900, metrics: PanelDimensions.metrics
        )
        XCTAssertEqual(encoded.columns, geometry.columns)
        XCTAssertEqual(encoded.rows.map(\.start), geometry.rows.map(\.range.lowerBound))
        XCTAssertEqual(encoded.rows.map(\.count), geometry.rows.map(\.count))
        XCTAssertEqual(encoded.contentWidth, geometry.contentSize.width)
        XCTAssertEqual(encoded.scrolls, geometry.scrollsVertically)
    }

    func testAppearanceEncodesSurfaceAndMotion() {
        let glass = state(items: [item("a")], selection: 0, style: .liquidGlass).appearance
        XCTAssertEqual(glass.surface, "glass")
        XCTAssertTrue(glass.selectionHalo)
        XCTAssertFalse(glass.reducedMotion)
        let paper = state(items: [item("a")], selection: 0, style: .paper).appearance
        XCTAssertEqual(paper.surface, "paper")
        XCTAssertFalse(paper.selectionHalo)
        XCTAssertEqual(paper.minimizedSaturation, PanelAppearance.minimizedSaturation)
    }

    func testDimensionsComeFromPanelDimensions() {
        let dims = SwitcherUIState.Dimensions.current
        XCTAssertEqual(dims.cardWidth, PanelDimensions.cardWidth)
        XCTAssertEqual(dims.cardHeight, PanelDimensions.cardHeight)
        XCTAssertEqual(dims.windowMargin, PanelDimensions.windowMargin)
    }

    func testJSONUsesProtocolFieldNames() throws {
        let data = try JSONEncoder().encode(state(items: [item("a", minimized: true)], selection: 0))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, SwitcherUIState.protocolVersion)
        XCTAssertEqual(object["seq"] as? Int, 7)
        for key in ["presented", "showsScopeLabel", "items", "selection", "scrollToSelection",
                    "appearance", "layout", "dimensions", "strings"] {
            XCTAssertNotNil(object[key], key)
        }
        let items = try XCTUnwrap(object["items"] as? [[String: Any]])
        XCTAssertEqual(items.first?["minimized"] as? Bool, true)
        XCTAssertEqual(items.first?["icon"] as? String, "/data/icons/1.png")
    }

    func testRoundTrips() throws {
        let original = state(items: [item("a"), item("b")], selection: 1)
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode(SwitcherUIState.self, from: data), original)
    }
}

final class SwitcherUIMessageTests: XCTestCase {
    func testIndexAndSeqParsing() {
        XCTAssertEqual(SwitcherUIMessage.index(fromJSON: #"{"index":3}"#), 3)
        XCTAssertEqual(SwitcherUIMessage.index(fromJSON: #"{"index":3.0,"extra":"x"}"#), 3)
        XCTAssertEqual(SwitcherUIMessage.seq(fromJSON: #"{"seq":42}"#), 42)
    }

    func testRejectsMalformedPayloads() {
        XCTAssertNil(SwitcherUIMessage.index(fromJSON: #"{"index":-1}"#))
        XCTAssertNil(SwitcherUIMessage.index(fromJSON: #"{"index":1.5}"#))
        XCTAssertNil(SwitcherUIMessage.index(fromJSON: #"{"index":"2"}"#))
        XCTAssertNil(SwitcherUIMessage.index(fromJSON: #"{"index":true}"#))
        XCTAssertNil(SwitcherUIMessage.index(fromJSON: "null"))
        XCTAssertNil(SwitcherUIMessage.index(fromJSON: "{"))
        XCTAssertNil(SwitcherUIMessage.seq(fromJSON: #"{"index":1}"#))
    }

    func testMessageNamesMatchCapabilities() {
        XCTAssertEqual(Set(SwitcherUIMessage.all), ["ready", "hover", "click", "frame"])
    }
}

final class UISourcePolicyTests: XCTestCase {
    private func candidates(
        debug: Bool = true, dev: Bool = false, package: Int? = nil, bundled: Bool = true, bundledBuild: Int? = 1
    ) -> [UISource] {
        UISourcePolicy.candidates(
            isDebugBuild: debug, hasDevelopmentBundle: dev, packageBuild: package,
            hasBundled: bundled, bundledBuild: bundledBuild
        )
    }

    func testDebugPrefersDevelopmentThenPackageThenBundled() {
        XCTAssertEqual(candidates(dev: true, package: 2), [.development, .package, .bundled])
    }

    func testReleaseNeverReadsDevelopmentDirectory() {
        XCTAssertEqual(candidates(debug: false, dev: true), [.bundled])
        XCTAssertEqual(candidates(debug: false, dev: true, package: 2), [.package, .bundled])
    }

    func testMissingSourcesAreSkipped() {
        XCTAssertEqual(candidates(package: 2, bundled: false, bundledBuild: nil), [.package])
        XCTAssertEqual(candidates(debug: false, bundled: false, bundledBuild: nil), [])
    }

    func testPackageOnlyWinsWhenNewerThanBundled() {
        XCTAssertEqual(candidates(package: 3, bundledBuild: 2), [.package, .bundled])
        XCTAssertEqual(candidates(package: 2, bundledBuild: 2), [.bundled], "同一版就用随 App 签名的自带包")
        XCTAssertEqual(candidates(package: 1, bundledBuild: 2), [.bundled], "App 更新后自带的界面更新")
    }

    func testUnknownBundledBuildStillPrefersPackage() {
        XCTAssertEqual(candidates(package: 1, bundledBuild: nil), [.package, .bundled])
    }

    func testEngineDefaultsToSwiftUI() {
        XCTAssertEqual(UIEngine(storedValue: nil), .swiftUI)
        XCTAssertEqual(UIEngine(storedValue: "bogus"), .swiftUI)
        XCTAssertEqual(UIEngine(storedValue: "nsh"), .nsh)
    }
}
