import AppKit
import CoreGraphics
import OSLog
import ScreenCaptureKit
import SwitcherCore

/// 窗口缩略图：只用 ScreenCaptureKit（`SCScreenshotManager.captureImage`，macOS 14+）。
/// - 按 CGWindowID 缓存，呼出时先给旧图，再异步刷新；
/// - 最多 2 个请求同时在途，同一窗口的请求去重；
/// - 没有屏幕录制权限时直接不抓（避免弹窗），界面退回应用图标。
@MainActor
final class ThumbnailService {
    static let maxPointSize = CGSize(width: 320, height: 200)

    private let cache = NSCache<NSNumber, NSImage>()
    private let content = ShareableContentProvider()
    private let limiter = CaptureLimiter(limit: 2)
    private var inflight = Set<UInt32>()
    private let log = Logger(subsystem: "io.github.yinerx.suoying", category: "thumbnail")

    init() {
        cache.countLimit = 200
    }

    func cachedImage(for windowID: UInt32) -> NSImage? {
        cache.object(forKey: NSNumber(value: windowID))
    }

    /// 依次刷新这些窗口的缩略图，每张好了就回调一次（主线程）。
    func refresh(windowIDs: [UInt32], onImage: @escaping (UInt32, NSImage) -> Void) {
        guard PermissionCenter.hasScreenRecording else { return }
        for id in windowIDs where !inflight.contains(id) {
            inflight.insert(id)
            Task { await self.capture(id, onImage: onImage) }
        }
    }

    private func capture(_ id: UInt32, onImage: (UInt32, NSImage) -> Void) async {
        defer { inflight.remove(id) }
        await limiter.acquire()
        let image = await captureImage(id)
        await limiter.release()
        guard let image else { return }
        let nsImage = NSImage(cgImage: image, size: .zero)
        cache.setObject(nsImage, forKey: NSNumber(value: id))
        onImage(id, nsImage)
    }

    private func captureImage(_ id: UInt32) async -> CGImage? {
        do {
            let shareable = try await content.content()
            guard let window = shareable.windows.first(where: { $0.windowID == id }) else { return nil }
            return try await Self.screenshot(of: window)
        } catch {
            log.debug("capture \(id) failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func screenshot(of window: SCWindow) async throws -> CGImage? {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard let size = ThumbnailSizing.captureSize(
            windowWidth: window.frame.width, windowHeight: window.frame.height,
            maxWidth: maxPointSize.width, maxHeight: maxPointSize.height,
            pixelScale: Double(filter.pointPixelScale)
        ) else { return nil }
        let config = SCStreamConfiguration()
        config.width = size.width
        config.height = size.height
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
