import CoreGraphics
import Foundation
import SwitcherCore
import os

/// 基于公开 CoreGraphics API（`CGEvent.tapCreate`）的全局快捷键拦截器。
///
/// 为什么从 Carbon `RegisterEventHotKey` 切到 `CGEventTap`：
/// - `⌘Tab` 属于系统保留快捷键，Dock 会在 Carbon 热键之前接管；
/// - 在 `.cgSessionEventTap` + `.headInsertEventTap` + `.defaultTap` 下返回 `nil`，
///   即可在纯公开 API 下拦截 `⌘Tab` / `⌘\`` 以及会话期间的全部按键（防止 `⌘Q` / `⌘W` / `⌘H` 穿透给前台 App）。
///
/// 线程与超时保护：
/// - 挂在专用的 `.userInteractive` 后台 `RunLoopThread` 上，不与可能阻塞的 AX 线程共用；
/// - 回调内只做纯内存的 `KeyEventRouter` 裁决，然后把高层动作异步派发回主线程；
/// - 收到 `.tapDisabledByTimeout` / `.tapDisabledByUserInput` 时自动重新启用。
final class HotkeyCenter {
    typealias ActionHandler = @MainActor (KeyEventAction, UInt64) -> Void

    private struct State {
        var router = KeyEventRouter()
        var tapPort: CFMachPort?
        var runLoopSource: CFRunLoopSource?
    }

    private let thread = RunLoopThread(name: "suoying.event-tap", qualityOfService: .userInteractive)
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let log = Logger(subsystem: "io.github.yinerx.suoying", category: "hotkey")
    private var threadStarted = false

    /// 动作回调，总是在主线程触发。
    var onAction: ActionHandler?

    var isRunning: Bool {
        let port = state.withLock { $0.tapPort }
        guard let port else { return false }
        return CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port)
    }

    deinit {
        stop()
    }

    /// 尝试安装或恢复全局 EventTap。缺少辅助功能权限时 `CGEvent.tapCreate` 会返回 `nil`。
    @discardableResult
    func start(sameAppHotkeyEnabled: Bool) -> Bool {
        let existingPort: CFMachPort? = state.withLock {
            $0.router.sameAppHotkeyEnabled = sameAppHotkeyEnabled
            return $0.tapPort
        }
        if let port = existingPort {
            if CFMachPortIsValid(port) {
                if !CGEvent.tapIsEnabled(tap: port) {
                    CGEvent.tapEnable(tap: port, enable: true)
                }
                return CGEvent.tapIsEnabled(tap: port)
            }
            stop()
        }

        let mask =
            (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
            | (CGEventMask(1) << CGEventType.flagsChanged.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapCallback,
            userInfo: userInfo
        ) else {
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }

        if !threadStarted {
            thread.startAndWait()
            threadStarted = true
        }

        state.withLock {
            $0.tapPort = port
            $0.runLoopSource = source
            $0.router.reset()
        }

        thread.addSource(source)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func stop() {
        let detached: (CFMachPort?, CFRunLoopSource?) = state.withLock {
            let pair = ($0.tapPort, $0.runLoopSource)
            $0.tapPort = nil
            $0.runLoopSource = nil
            $0.router.reset()
            return pair
        }
        if let port = detached.0 {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let source = detached.1 {
            thread.removeSource(source)
        }
    }

    func setSameAppHotkey(enabled: Bool) {
        state.withLock { $0.router.sameAppHotkeyEnabled = enabled }
    }

    /// 主线程通过非键盘路径结束会话时（如点击卡片、兜底轮询），同步清理 EventTap 侧的会话状态。
    func endSession(generation: UInt64) {
        state.withLock { $0.router.endSession(generation: generation) }
    }

    // MARK: - EventTap 回调（在 `suoying.event-tap` 线程执行）

    fileprivate func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let port = state.withLock { $0.tapPort }
            if let port {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            let reason = type == .tapDisabledByTimeout ? "timeout" : "userInput"
            log.warning("CGEventTap disabled by \(reason, privacy: .public); re-enabled")
            return Unmanaged.passUnretained(event)
        }

        let decision: KeyEventDecision = state.withLock { state in
            switch type {
            case .keyDown:
                let keyCode = UInt16(clamping: event.getIntegerValueField(.keyboardEventKeycode))
                let modifiers = Self.modifiers(from: event.flags)
                let isAutorepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                return state.router.handleKeyDown(
                    keyCode: keyCode, modifiers: modifiers, isAutorepeat: isAutorepeat
                )
            case .keyUp:
                let keyCode = UInt16(clamping: event.getIntegerValueField(.keyboardEventKeycode))
                return state.router.handleKeyUp(keyCode: keyCode)
            case .flagsChanged:
                let modifiers = Self.modifiers(from: event.flags)
                return state.router.handleFlagsChanged(modifiers: modifiers)
            default:
                return KeyEventDecision(consume: false)
            }
        }

        if let action = decision.action {
            let generation = decision.sessionGeneration
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.onAction?(action, generation)
                }
            }
        }

        return decision.consume ? nil : Unmanaged.passUnretained(event)
    }

    private static func modifiers(from flags: CGEventFlags) -> KeyModifiers {
        var result: KeyModifiers = []
        if flags.contains(.maskCommand) { result.insert(.command) }
        if flags.contains(.maskShift) { result.insert(.shift) }
        if flags.contains(.maskAlternate) { result.insert(.option) }
        if flags.contains(.maskControl) { result.insert(.control) }
        return result
    }
}

private func eventTapCallback(
    _ proxy: CGEventTapProxy,
    _ type: CGEventType,
    _ event: CGEvent,
    _ userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let center = Unmanaged<HotkeyCenter>.fromOpaque(userInfo).takeUnretainedValue()
    return center.handleEvent(type: type, event: event)
}
