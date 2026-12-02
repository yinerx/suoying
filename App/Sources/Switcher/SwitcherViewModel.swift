import AppKit
import Combine
import SwitcherCore

/// 面板显示的数据。由 SwitcherController 写入，SwiftUI 读。
@MainActor
final class SwitcherViewModel: ObservableObject {
    struct Item: Identifiable, Equatable {
        let id: WindowIdentity
        let title: String
        let appName: String
        let icon: NSImage?
        let windowID: UInt32?
        let isMinimized: Bool
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var selection: Int?
    @Published private(set) var thumbnails: [UInt32: NSImage] = [:]

    private var iconCache: [pid_t: NSImage] = [:]

    func setItems(_ candidates: [WindowCandidate]) {
        items = candidates.map(item)
    }

    func select(_ index: Int?) {
        selection = index
    }

    func setThumbnail(_ image: NSImage, for windowID: UInt32) {
        thumbnails[windowID] = image
    }

    func clear() {
        items = []
        selection = nil
        thumbnails = [:]
    }

    private func item(_ candidate: WindowCandidate) -> Item {
        Item(
            id: candidate.identity,
            title: candidate.displayTitle,
            appName: candidate.app.name,
            icon: icon(for: candidate.pid),
            windowID: candidate.server?.windowID,
            isMinimized: candidate.isMinimized
        )
    }

    private func icon(for pid: pid_t) -> NSImage? {
        if let cached = iconCache[pid] { return cached }
        let icon = NSRunningApplication(processIdentifier: pid)?.icon
        iconCache[pid] = icon
        return icon
    }
}
