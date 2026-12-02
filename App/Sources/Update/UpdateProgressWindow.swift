import AppKit

/// 「正在检查更新…」「正在下载…」的小窗：转圈 + 一句话，可选「取消」。
@MainActor
final class UpdateProgressWindow: NSObject {
    private var panel: NSPanel?
    private var onCancel: (() -> Void)?

    func show(message: String, onCancel: (() -> Void)? = nil) {
        close()
        self.onCancel = onCancel
        let panel = makePanel(message: message, cancellable: onCancel != nil)
        self.panel = panel
        NSApp.activate()
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    func bringToFront() {
        guard let panel else { return }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
        onCancel = nil
    }

    @objc private func cancel() {
        let action = onCancel
        close()
        action?()
    }

    private func makePanel(message: String, cancellable: Bool) -> NSPanel {
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)

        let row = NSStackView(views: [spinner, NSTextField(labelWithString: message)])
        row.orientation = .horizontal
        row.spacing = 10

        let stack = NSStackView(views: [row])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        if cancellable {
            stack.addArrangedSubview(NSButton(title: L10n.updateCancel, target: self, action: #selector(cancel)))
        }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: cancellable ? 110 : 70),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        panel.title = L10n.appName
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.contentView = stack
        return panel
    }
}
