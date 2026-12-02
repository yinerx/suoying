import Foundation
import ScreenCaptureKit

/// `SCShareableContent` 的节流缓存：maxAge 内复用，同一时间只允许一个刷新在途
/// （方案 2.3 引用 AltTab 的经验：刷新太频繁会让 WindowServer 吃内存）。
actor ShareableContentProvider {
    private var cached: SCShareableContent?
    private var fetchedAt = Date.distantPast
    private var inflight: Task<SCShareableContent, Error>?

    func content(maxAge: TimeInterval = 1.0) async throws -> SCShareableContent {
        if let cached, Date().timeIntervalSince(fetchedAt) < maxAge { return cached }
        if let inflight { return try await inflight.value }
        let task = Task {
            try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        }
        inflight = task
        defer { inflight = nil }
        let value = try await task.value
        cached = value
        fetchedAt = Date()
        return value
    }
}

/// 简单的异步信号量：限制同时在途的截图请求数。
actor CaptureLimiter {
    private let limit: Int
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.limit = max(1, limit)
    }

    func acquire() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// 把名额直接交给下一个等待者，否则归还。
    func release() {
        if waiters.isEmpty {
            running -= 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}
