import AppKit

/// 菜单栏的「织梭」模板图标（18×18pt，单色矢量，`isTemplate = true`，随菜单栏明暗自动反色）：
/// 两扇错位叠放的窗格，一枚织梭从左下斜穿到右上，梭身中间留一个穿线孔；
/// 织梭四周挖出一圈细缝，像是从窗格之间穿过去。与 App 图标同一母题。
enum StatusIcon {
    static let size = NSSize(width: 18, height: 18)

    private static let lineWidth: CGFloat = 1.3
    private static let backPane = NSRect(x: 1.75, y: 6.25, width: 10.5, height: 8.5)
    private static let frontPane = NSRect(x: 5.75, y: 3.0, width: 10.5, height: 8.5)
    private static let paneRadius: CGFloat = 2
    private static let center = NSPoint(x: 9, y: 9)
    /// 梭身长度与最大厚度（沿 45° 对角线）。
    private static let shuttleLength: CGFloat = 17
    private static let shuttleHalfWidth: CGFloat = 2.1
    private static let shuttleGap: CGFloat = 1.3
    private static let eyeRadius: CGFloat = 0.95

    /// 返回绘制好的模板图标；绘制失败时返回 nil，由调用方回退到 SF Symbol。
    static func make() -> NSImage? {
        let image = NSImage(size: size, flipped: false) { _ in draw() }
        image.isTemplate = true
        image.accessibilityDescription = L10n.appName
        // 实际栅格化一次，确认绘制成功。
        var rect = NSRect(origin: .zero, size: size)
        guard image.cgImage(forProposedRect: &rect, context: nil, hints: nil) != nil else { return nil }
        return image
    }

    private static func draw() -> Bool {
        guard let context = NSGraphicsContext.current else { return false }
        NSColor.black.setStroke()
        NSColor.black.setFill()
        drawPanes(in: context)
        drawShuttle(in: context)
        context.compositingOperation = .sourceOver
        return true
    }

    private static func drawPanes(in context: NSGraphicsContext) {
        stroke(pane(backPane))
        // 前一扇窗格挡住后一扇：先把前窗内部清空，再描边。
        context.compositingOperation = .clear
        pane(frontPane).fill()
        context.compositingOperation = .sourceOver
        stroke(pane(frontPane))
    }

    private static func drawShuttle(in context: NSGraphicsContext) {
        let body = shuttleOutline()
        // 先沿梭身外缘挖出一圈细缝，让织梭像是从窗格之间穿过。
        context.compositingOperation = .clear
        body.lineWidth = shuttleGap * 2
        body.lineJoinStyle = .round
        body.stroke()
        context.compositingOperation = .sourceOver
        // 梭身实心，中间的穿线孔用奇偶填充规则留空。
        let filled = shuttleOutline()
        filled.append(NSBezierPath(ovalIn: NSRect(
            x: center.x - eyeRadius, y: center.y - eyeRadius, width: eyeRadius * 2, height: eyeRadius * 2
        )))
        filled.windingRule = .evenOdd
        filled.fill()
    }

    private static func pane(_ rect: NSRect) -> NSBezierPath {
        NSBezierPath(roundedRect: rect, xRadius: paneRadius, yRadius: paneRadius)
    }

    private static func stroke(_ path: NSBezierPath) {
        path.lineWidth = lineWidth
        path.stroke()
    }

    /// 梭身：两段三次贝塞尔围成的细长橄榄形，沿 45° 对角线放置。
    /// 三次曲线在 t = 0.5 处的高度是控制点高度的 3/4，所以控制点取半宽的 4/3。
    private static func shuttleOutline() -> NSBezierPath {
        let half = shuttleLength / 2
        let bulge = shuttleHalfWidth * 4 / 3
        let path = NSBezierPath()
        path.move(to: diagonal(-half, 0))
        path.curve(to: diagonal(half, 0), controlPoint1: diagonal(-half / 2, bulge), controlPoint2: diagonal(half / 2, bulge))
        path.curve(to: diagonal(-half, 0), controlPoint1: diagonal(half / 2, -bulge), controlPoint2: diagonal(-half / 2, -bulge))
        path.close()
        return path
    }

    /// 局部坐标（u 沿梭身方向，v 垂直于梭身）旋转 45° 后平移到图标中心。
    private static func diagonal(_ u: CGFloat, _ v: CGFloat) -> NSPoint {
        let axis = CGFloat(0.5).squareRoot()
        return NSPoint(x: center.x + (u - v) * axis, y: center.y + (u + v) * axis)
    }
}
