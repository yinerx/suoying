import Foundation

/// 需要用户授权的两项系统权限。
public enum PermissionKind: String, Codable, CaseIterable, Sendable {
    case accessibility
    case screenRecording
}

/// 宿主推给 nsh 权限引导页（`route: "onboarding"`）的状态。与 `ui/src/onboarding/protocol.ts` 一一对应。
///
/// 图片都是本地文件路径（宿主把 App 图标与 SF Symbols 画成 PNG 写进界面的 `${dataDir}`）；
/// 某张图缺失（nil）时界面用文字记号代替。
public struct OnboardingUIState: Codable, Equatable, Sendable {
    public static let route = "onboarding"

    public struct Appearance: Codable, Equatable, Sendable {
        public var dark: Bool
        public var increasedContrast: Bool
        public var reducedMotion: Bool

        public init(dark: Bool, increasedContrast: Bool, reducedMotion: Bool) {
            self.dark = dark
            self.increasedContrast = increasedContrast
            self.reducedMotion = reducedMotion
        }
    }

    /// 引导页用到的图片（文件路径）。
    public struct Images: Codable, Equatable, Sendable {
        public var appIcon: String?
        /// 未授权时两张卡片左侧的符号（灰色）。
        public var accessibility: String?
        public var screenRecording: String?
        /// 已授权时卡片左侧的玉色对勾。
        public var granted: String?
        /// 两项都授权后底部的玉色徽章。
        public var ready: String?
        /// 状态小标里的记号：「已授权」玉色对勾、「待授权」琥珀色沙漏。
        public var grantedMark: String?
        public var pendingMark: String?

        public init(
            appIcon: String? = nil, accessibility: String? = nil, screenRecording: String? = nil,
            granted: String? = nil, ready: String? = nil, grantedMark: String? = nil, pendingMark: String? = nil
        ) {
            self.appIcon = appIcon
            self.accessibility = accessibility
            self.screenRecording = screenRecording
            self.granted = granted
            self.ready = ready
            self.grantedMark = grantedMark
            self.pendingMark = pendingMark
        }
    }

    public struct Strings: Codable, Equatable, Sendable {
        public var title: String
        public var subtitle: String
        public var accessibilityTitle: String
        public var accessibilityDetail: String
        public var screenTitle: String
        public var screenDetail: String
        public var granted: String
        public var pending: String
        public var request: String
        public var openSettings: String
        public var relaunchHint: String
        public var relaunch: String
        public var ready: String
        public var done: String

        public init(
            title: String, subtitle: String, accessibilityTitle: String, accessibilityDetail: String,
            screenTitle: String, screenDetail: String, granted: String, pending: String, request: String,
            openSettings: String, relaunchHint: String, relaunch: String, ready: String, done: String
        ) {
            self.title = title
            self.subtitle = subtitle
            self.accessibilityTitle = accessibilityTitle
            self.accessibilityDetail = accessibilityDetail
            self.screenTitle = screenTitle
            self.screenDetail = screenDetail
            self.granted = granted
            self.pending = pending
            self.request = request
            self.openSettings = openSettings
            self.relaunchHint = relaunchHint
            self.relaunch = relaunch
            self.ready = ready
            self.done = done
        }
    }

    public var version = SwitcherUIState.protocolVersion
    public var seq: Int
    public var accessibility: Bool
    public var screenRecording: Bool
    public var allGranted: Bool
    /// 内容顶部让给透明标题栏（红绿灯按钮）的高度。
    public var titlebarInset: Double
    public var appearance: Appearance
    public var images: Images
    public var strings: Strings

    public init(
        seq: Int, accessibility: Bool, screenRecording: Bool, titlebarInset: Double,
        appearance: Appearance, images: Images, strings: Strings
    ) {
        self.seq = seq
        self.accessibility = accessibility
        self.screenRecording = screenRecording
        allGranted = accessibility && screenRecording
        self.titlebarInset = max(0, titlebarInset)
        self.appearance = appearance
        self.images = images
        self.strings = strings
    }
}

/// 权限引导页发回宿主的消息（`ui/nsh.json` 的 `capabilities.host` 要列出同样的名字）。
public enum OnboardingUIMessage {
    public static let ready = "ready"
    /// `{ kind }`：请求某项授权。
    public static let request = "request"
    /// `{ kind }`：打开系统设置对应页。
    public static let openSettings = "openSettings"
    public static let relaunch = "relaunch"
    public static let done = "done"
    /// `{ height }`：内容排版后的高度，宿主据此调整窗口高度。
    public static let layout = "layout"

    public static let all = [ready, request, openSettings, relaunch, done, layout]

    private struct KindPayload: Decodable { let kind: PermissionKind }
    private struct HeightPayload: Decodable { let height: Double }

    public static func kind(fromJSON json: String) -> PermissionKind? {
        try? JSONDecoder().decode(KindPayload.self, from: Data(json.utf8)).kind
    }

    /// 合理范围内的正高度；越界或不是数字返回 nil。
    public static func height(fromJSON json: String) -> Double? {
        guard let height = try? JSONDecoder().decode(HeightPayload.self, from: Data(json.utf8)).height,
              height.isFinite, height > 0, height < 4000 else { return nil }
        return height
    }
}
