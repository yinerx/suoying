import Carbon.HIToolbox
import Foundation

/// Carbon `RegisterEventHotKey` 的封装（公开 API，不需要事件 tap，不碰系统 ⌘Tab）。
/// 热键会被系统吞掉，不再传给前台 App；回调在主线程。
final class HotkeyCenter {
    struct Combo: Hashable {
        let keyCode: UInt32
        let modifiers: UInt32

        static let option = UInt32(optionKey)
        static let optionShift = UInt32(optionKey | shiftKey)
    }

    typealias Handler = () -> Void

    /// 'SYIG'
    private static let signature: OSType = 0x5359_4947

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: Handler] = [:]
    private var nextID: UInt32 = 1
    private var eventHandler: EventHandlerRef?

    init() {
        installEventHandler()
    }

    deinit {
        refs.values.forEach { UnregisterEventHotKey($0) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    /// 返回注册 ID；组合键已被别的 App 占用等情况返回 nil。
    @discardableResult
    func register(_ combo: Combo, handler: @escaping Handler) -> UInt32? {
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(
            combo.keyCode, combo.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref
        )
        guard status == noErr, let ref else { return nil }
        refs[id] = ref
        handlers[id] = handler
        return id
    }

    func unregister(_ id: UInt32) {
        guard let ref = refs.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(ref)
        handlers[id] = nil
    }

    fileprivate func fire(_ id: UInt32) {
        handlers[id]?()
    }

    private func installEventHandler() {
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback, 1, &spec, userData, &eventHandler)
    }
}

private func hotKeyCallback(
    _ call: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
    )
    guard status == noErr else { return status }
    Unmanaged<HotkeyCenter>.fromOpaque(userData).takeUnretainedValue().fire(hotKeyID.id)
    return noErr
}
