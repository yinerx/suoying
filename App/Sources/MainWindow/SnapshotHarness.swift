#if DEBUG
import AppKit
import SwiftUI
import SwitcherCore

/// 仅 Debug 构建：设置环境变量 `SUOYING_SNAPSHOT_DIR` 启动时，把主窗口各页面离屏渲染成 PNG 后退出。
/// 用于锁屏或无法截屏时检查布局；真实截图仍以屏幕截图为准（离屏渲染不含窗口后面的壁纸与玻璃折射）。
///
/// 统计页 ③ 的日期跟 `SUOYING_SNAPSHOT_DATE` 走；`SUOYING_SNAPSHOT_APP` 同时用于 ③ 选 App 与 App 详情。
@MainActor
enum SnapshotHarness {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["SUOYING_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func run(model: MainModel, context: MainContext) {
        guard let directory else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let anchor = ProcessInfo.processInfo.environment["SUOYING_SNAPSHOT_DATE"]
            .flatMap { StatsPeriod.parseDate($0, calendar: model.calendar) }
        let detailApp = ProcessInfo.processInfo.environment["SUOYING_SNAPSHOT_APP"]
        typealias Step = (name: String, dark: Bool, setup: () -> Void)
        let steps: [Step] = [
            ("stats-week-light", false, {
                model.page = .stats; model.periodKind = .week
                if let anchor { model.anchor = anchor; model.switchDay = anchor }
            }),
            ("stats-week-dark", true, { model.page = .stats; model.periodKind = .week }),
            ("stats-day-light", false, { model.periodKind = .day }),
            ("stats-month-light", false, { model.periodKind = .month }),
            ("stats-month-dark", true, { model.periodKind = .month }),
            // ③ 选一个 App（默认是当天次数最多的 App）。
            ("stats-day-app-light", false, { model.periodKind = .week; if let detailApp { model.switchApp = detailApp } }),
            ("stats-day-app-dark", true, {}),
            ("detail-light", false, { model.periodKind = .week; if let detailApp { model.openDetail(detailApp) } }),
            ("detail-dark", true, {}),
            ("behavior-light", false, { model.page = .behavior }),
            ("behavior-dark", true, {}),
            ("privacy-light", false, { model.page = .privacy }),
            ("privacy-dark", true, {}),
            ("about-light", false, { model.page = .about }),
            ("about-dark", true, {}),
            ("about-update-light", false, { UpdateBadge.shared.latestVersion = "0.0.12"; UpdateBadge.shared.hasUpdate = true }),
            ("about-update-dark", true, {}),
        ]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760), styleMask: [.borderless], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: ZStack {
            SnapshotBackdrop()
            MainView(model: model, context: context)
            SnapshotTrafficLights()
        }.frame(width: 1180, height: 760))
        window.contentView = host
        Task { @MainActor in
            for step in steps {
                window.appearance = NSAppearance(named: step.dark ? .darkAqua : .aqua)
                step.setup()
                try? await Task.sleep(for: .milliseconds(1200))
                host.layoutSubtreeIfNeeded()
                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
                host.cacheDisplay(in: host.bounds, to: rep)
                if let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: directory.appendingPathComponent("\(step.name).png"))
                }
            }
            NSApp.terminate(nil)
        }
    }
}
/// 离屏渲染里没有真正的红绿灯：按系统标准位置（距窗口左 20pt、上 19pt，间距 20pt）画三个圆点，只用来检查侧栏内容有没有与按钮重叠、有没有被推开。
private struct SnapshotTrafficLights: View {
    var body: some View {
        HStack(spacing: 8) {
            ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.85)).frame(width: 12, height: 12) }
        }
        .padding(.leading, 20)
        .padding(.top, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// 离屏渲染时代替桌面壁纸的底色。
private struct SnapshotBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(white: 0.16), Color(red: 0.10, green: 0.14, blue: 0.22)]
                : [Color(red: 0.93, green: 0.85, blue: 0.70), Color(red: 0.55, green: 0.70, blue: 0.80)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }
}
#endif
