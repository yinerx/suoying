import AppKit
import SuoyingUIBridge

/// nsh 界面的 Swift 封装：持有 bridge（`bridge/include/suoying_ui.h`）的 `SyUi`。
///
/// - `view` 是透明的 `NSView`，放进任意容器即可（自动随父视图缩放）；
/// - TSX 的 `host.post(name, data)` 经 C 回调在 nsh 引擎线程上到达，这里转回主线程交给 `onMessage`；
/// - 除回调外，所有调用都在主线程。
@MainActor
final class NshSurface {
    typealias MessageHandler = @MainActor (_ name: String, _ json: String) -> Void

    struct BridgeError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    let view: NSView
    private var ui: OpaquePointer?
    private let inbox: Inbox
    private let inboxPointer: UnsafeMutableRawPointer

    var onMessage: MessageHandler? {
        get { inbox.handler }
        set { inbox.handler = newValue }
    }

    /// - Parameter dataDirectory: TSX 的 `${dataDir}`：缩略图、图标写在这里，界面按 `capabilities.fs.read` 读。
    init?(size: CGSize, dataDirectory: URL) {
        let created = dataDirectory.path.withCString {
            sy_ui_create(Double(size.width), Double(size.height), $0)
        }
        guard let created else { return nil }
        guard let raw = sy_ui_view(created) else {
            sy_ui_destroy(created)
            return nil
        }
        ui = created
        view = Unmanaged<NSView>.fromOpaque(raw).takeUnretainedValue()
        view.autoresizingMask = [.width, .height]
        inbox = Inbox()
        // 回调可能在 sy_ui_destroy 之前的任何时刻到达：Inbox 由 bridge 多持有一份，close() 时释放。
        inboxPointer = Unmanaged.passRetained(inbox).toOpaque()
        sy_ui_set_callback(created, nshSurfaceCallback, inboxPointer)
    }

    /// 接收这些名字的 `host.post` / `host.call`。要在加载界面之前调用。
    func handle(_ names: [String]) {
        guard let ui else { return }
        for name in names {
            _ = name.withCString { sy_ui_handle(ui, $0) }
        }
    }

    /// 启动参数（`host.params`），下次加载时生效。
    func setParams(json: String) throws {
        try call { ui, error in json.withCString { sy_ui_set_params(ui, $0, error) } }
    }

    /// 推一个事件给界面（`host.on(name, …)`）。
    func send(_ name: String, json: String) throws {
        try call { ui, error in
            name.withCString { cName in json.withCString { sy_ui_send(ui, cName, $0, error) } }
        }
    }

    /// 开发目录里的源码包（`bundle.js`）。只在 Debug 构建使用。
    func loadDevelopment(bundleJS: URL) throws {
        let assets = bundleJS.deletingLastPathComponent().appendingPathComponent("assets")
        try call { ui, error in
            bundleJS.path.withCString { path in assets.path.withCString { sy_ui_load_source(ui, path, $0, error) } }
        }
    }

    /// App 自带、随 App 签名的包。
    func loadBundled(bundle: URL) throws {
        let assets = bundle.deletingLastPathComponent().appendingPathComponent("assets")
        try call { ui, error in
            bundle.path.withCString { path in assets.path.withCString { sy_ui_load_bundled(ui, path, $0, error) } }
        }
    }

    /// 校验并加载签名包，返回包信息（`{"id","version","build"}`）。
    func loadPackage(at package: URL, rootPublicKey: String, trustDirectory: URL, assetsRoot: URL) throws -> String {
        guard let ui else { throw BridgeError(message: "nsh surface is closed") }
        var info: UnsafeMutablePointer<CChar>?
        var error: UnsafeMutablePointer<CChar>?
        let ok = package.path.withCString { pkg in
            rootPublicKey.withCString { key in
                trustDirectory.path.withCString { trust in
                    assetsRoot.path.withCString { sy_ui_load_package(ui, pkg, key, trust, $0, &info, &error) }
                }
            }
        }
        let summary = Self.take(info)
        let message = Self.take(error)
        guard ok else { throw BridgeError(message: message ?? "package refused") }
        return summary ?? "{}"
    }

    /// 确认最近加载的签名包健康（首帧已画出）：记下它的 build，从此更早的包不再通过校验。
    func acceptPackage() throws {
        try call { ui, error in sy_ui_accept_package(ui, error) }
    }

    /// 只校验、不加载签名包（下载后、换上前），返回包信息（`{"id","version","build"}`）。不需要界面实例。
    nonisolated static func verifyPackage(
        at package: URL, rootPublicKey: String, trustDirectory: URL, assetsRoot: URL
    ) throws -> String {
        var info: UnsafeMutablePointer<CChar>?
        var error: UnsafeMutablePointer<CChar>?
        let ok = package.path.withCString { pkg in
            rootPublicKey.withCString { key in
                trustDirectory.path.withCString { trust in
                    assetsRoot.path.withCString { sy_ui_verify_package(pkg, key, trust, $0, &info, &error) }
                }
            }
        }
        let summary = take(info)
        let message = take(error)
        guard ok else { throw BridgeError(message: message ?? "package refused") }
        return summary ?? "{}"
    }

    /// 停止引擎、释放 bridge；之后不再有回调。
    func close() {
        guard let ui else { return }
        sy_ui_destroy(ui)
        self.ui = nil
        Unmanaged<Inbox>.fromOpaque(inboxPointer).release()
    }

    private func call(
        _ body: (OpaquePointer, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Bool
    ) throws {
        guard let ui else { throw BridgeError(message: "nsh surface is closed") }
        var error: UnsafeMutablePointer<CChar>?
        let ok = body(ui, &error)
        let message = Self.take(error)
        if !ok { throw BridgeError(message: message ?? "nsh bridge call failed") }
    }

    /// 取出 bridge 返回的字符串并释放。
    nonisolated private static func take(_ pointer: UnsafeMutablePointer<CChar>?) -> String? {
        guard let pointer else { return nil }
        defer { sy_ui_string_free(pointer) }
        return String(cString: pointer)
    }
}

/// 在 nsh 引擎线程上收消息，只负责投递到主线程。`handler` 只在主线程读写。
private final class Inbox: @unchecked Sendable {
    var handler: NshSurface.MessageHandler?

    func deliver(name: String, json: String) {
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated { handler?(name, json) }
        }
    }
}

/// C 回调：不能捕获上下文，经 `ctx` 找回 Inbox。字符串只在回调期间有效，先复制。
private let nshSurfaceCallback: SyUiCallback = { ctx, name, json in
    guard let ctx else { return }
    let inbox = Unmanaged<Inbox>.fromOpaque(ctx).takeUnretainedValue()
    inbox.deliver(name: String(cString: name), json: String(cString: json))
}
