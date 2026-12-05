import AppKit
import OSLog

/// 把缩略图与应用图标写成文件，交给 nsh 界面按路径显示（`host` 消息只传小 JSON，不传图片字节）。
///
/// - 缩略图：`thumbs/<windowID>-<序号>.jpg`。每张新图换一个文件名，界面的图片缓存不会显示旧图；
///   旧文件在新文件写好后删除。
/// - 图标：`icons/<pid>.png`，每个进程写一次（120px，够 60pt 占位大图标的 2x）。
/// - 编码在后台队列，写好后回主线程登记路径，再调 `onChange` 让宿主推新状态。
@MainActor
final class UIImageStore {
    var onChange: (() -> Void)?

    private let thumbsDirectory: URL
    private let iconsDirectory: URL
    private let queue = DispatchQueue(label: "io.github.yinerx.suoying.ui-images", qos: .userInitiated)

    private var thumbnailPaths: [UInt32: String] = [:]
    /// 已经写过（或正在写）的那张缩略图对象，同一张 NSImage 不重复编码。
    private var thumbnailSources: [UInt32: ObjectIdentifier] = [:]
    private var iconPaths: [pid_t: String] = [:]
    private var pendingIcons = Set<pid_t>()
    private var sequence = 0

    static let iconPixelSize = 120.0
    static let jpegQuality = 0.85

    init(dataDirectory: URL) {
        thumbsDirectory = dataDirectory.appendingPathComponent("thumbs", isDirectory: true)
        iconsDirectory = dataDirectory.appendingPathComponent("icons", isDirectory: true)
        let fm = FileManager.default
        // 上次运行留下的文件对应的窗口 / 进程已不在，启动时清空。
        try? fm.removeItem(at: thumbsDirectory)
        try? fm.removeItem(at: iconsDirectory)
        try? fm.createDirectory(at: thumbsDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: iconsDirectory, withIntermediateDirectories: true)
    }

    func thumbnailPath(for windowID: UInt32) -> String? {
        thumbnailPaths[windowID]
    }

    func iconPath(for pid: pid_t) -> String? {
        iconPaths[pid]
    }

    /// 有新缩略图就写文件；同一张图只写一次。
    func storeThumbnail(_ image: NSImage, for windowID: UInt32) {
        let identity = ObjectIdentifier(image)
        guard thumbnailSources[windowID] != identity,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return }
        thumbnailSources[windowID] = identity
        sequence += 1
        let url = thumbsDirectory.appendingPathComponent("\(windowID)-\(sequence).jpg")
        let quality = Self.jpegQuality
        queue.async { [weak self] in
            let written = Self.write(cgImage, to: url, type: .jpeg, properties: [.compressionFactor: quality])
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.didWriteThumbnail(url, for: windowID, ok: written) }
            }
        }
    }

    /// 进程图标只写一次。
    func storeIcon(_ image: NSImage, for pid: pid_t) {
        guard iconPaths[pid] == nil, !pendingIcons.contains(pid) else { return }
        var rect = NSRect(x: 0, y: 0, width: Self.iconPixelSize, height: Self.iconPixelSize)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return }
        pendingIcons.insert(pid)
        let url = iconsDirectory.appendingPathComponent("\(pid).png")
        queue.async { [weak self] in
            let written = Self.write(cgImage, to: url, type: .png, properties: [:])
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.didWriteIcon(url, for: pid, ok: written) }
            }
        }
    }

    private func didWriteThumbnail(_ url: URL, for windowID: UInt32, ok: Bool) {
        guard ok else { return }
        let previous = thumbnailPaths[windowID]
        thumbnailPaths[windowID] = url.path
        if let previous, previous != url.path {
            queue.async { try? FileManager.default.removeItem(atPath: previous) }
        }
        onChange?()
    }

    private func didWriteIcon(_ url: URL, for pid: pid_t, ok: Bool) {
        pendingIcons.remove(pid)
        guard ok else { return }
        iconPaths[pid] = url.path
        onChange?()
    }

    nonisolated private static func write(
        _ image: CGImage, to url: URL, type: NSBitmapImageRep.FileType,
        properties: [NSBitmapImageRep.PropertyKey: Any]
    ) -> Bool {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: type, properties: properties) else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            Logger(subsystem: "io.github.yinerx.suoying", category: "nsh")
                .debug("write \(url.lastPathComponent, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
