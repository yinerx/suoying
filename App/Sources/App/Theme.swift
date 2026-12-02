import AppKit
import SwiftUI

/// 「宣纸与朱砂」配色：暖白纸面 / 墨色纸面 + 一点朱砂红作为唯一强调色。
enum Theme {
    static let cinnabar = Color(red: 0.80, green: 0.25, blue: 0.18)
    static let jade = Color(red: 0.24, green: 0.55, blue: 0.45)

    /// 浅色：米白；深色：松烟墨。
    static let paper = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
            : NSColor(red: 0.97, green: 0.95, blue: 0.91, alpha: 1)
    })

    static let paperTint = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 0.55)
            : NSColor(red: 0.98, green: 0.96, blue: 0.91, alpha: 0.62)
    })

    static let hairline = Color.primary.opacity(0.12)

    static let panelCorner: CGFloat = 22
    static let thumbCorner: CGFloat = 10
}
