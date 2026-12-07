import AppKit
import SwiftUI

/// 一个 RGB 颜色（0…1），可存进缓存 JSON。
struct RGB: Codable, Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double

    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }

    func mixed(with other: RGB, _ amount: Double) -> RGB {
        RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }

    var hsb: (h: Double, s: Double, b: Double) {
        let maxV = max(r, g, b), minV = min(r, g, b)
        let delta = maxV - minV
        var hue = 0.0
        if delta > 0 {
            if maxV == r { hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxV == g { hue = (b - r) / delta + 2 }
            else { hue = (r - g) / delta + 4 }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return (hue, maxV == 0 ? 0 : delta / maxV, maxV)
    }

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(h: Double, s: Double, b v: Double) {
        let h6 = (h - floor(h)) * 6
        let c = v * s
        let x = c * (1 - abs(h6.truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        let (r1, g1, b1): (Double, Double, Double)
        switch Int(h6) {
        case 0: (r1, g1, b1) = (c, x, 0)
        case 1: (r1, g1, b1) = (x, c, 0)
        case 2: (r1, g1, b1) = (0, c, x)
        case 3: (r1, g1, b1) = (0, x, c)
        case 4: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }
        self.init(r: r1 + m, g: g1 + m, b: b1 + m)
    }

    static let white = RGB(r: 1, g: 1, b: 1)
    static let ink = RGB(r: 0.071, g: 0.078, b: 0.098)
}

/// 从 App 图标里取出的主色。`colors` 按权重从高到低，最多 3 个；空数组表示图标没有明显色彩（走中性底色）。
struct AppTint: Codable, Equatable {
    var colors: [RGB]

    static let neutral = AppTint(colors: [])

    var isNeutral: Bool { colors.isEmpty }

    /// 图表、排行条用的代表色：取最主要的颜色，太浅时压暗一点保证在白卡片上看得见。
    var accent: RGB {
        guard let first = colors.first else { return RGB(r: 0.45, g: 0.47, b: 0.52) }
        let hsb = first.hsb
        return RGB(h: hsb.h, s: max(hsb.s, 0.35), b: min(hsb.b, 0.82))
    }

    /// 右侧面板的渐变色停：浅色把主色大量兑白，深色把主色少量兑进墨色。
    func gradientStops(dark: Bool) -> [Color] {
        if isNeutral {
            return dark
                ? [RGB(r: 0.110, g: 0.114, b: 0.133).color, RGB(r: 0.125, g: 0.129, b: 0.149).color, RGB(r: 0.137, g: 0.141, b: 0.161).color]
                : [RGB(r: 0.933, g: 0.937, b: 0.949).color, RGB(r: 0.949, g: 0.951, b: 0.960).color, RGB(r: 0.965, g: 0.965, b: 0.973).color]
        }
        // 始终给 3 个色停，颜色切换时渐变可以逐色停插值过渡。
        var picks = colors
        while picks.count < 3, let base = picks.first {
            let hsb = base.hsb
            picks.append(RGB(h: hsb.h + 0.07 * Double(picks.count), s: hsb.s * 0.85, b: hsb.b))
        }
        return picks.prefix(3).map { color in
            let hsb = color.hsb
            let vivid = RGB(h: hsb.h, s: min(1, max(hsb.s, 0.45)), b: max(hsb.b, 0.75))
            return dark ? RGB.ink.mixed(with: vivid, 0.17).color : vivid.mixed(with: .white, 0.86).color
        }
    }

    /// 从图标位图取色：缩到 32×32，按色相分 12 桶，权重 = 饱和度 × 不透明度，取最重的 3 桶的平均色。
    static func extract(from image: NSImage) -> AppTint {
        let side = 32
        guard let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return .neutral }
        var rect = NSRect(x: 0, y: 0, width: side, height: side)
        guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return .neutral }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return .neutral }
        let pixels = data.bindMemory(to: UInt8.self, capacity: side * side * 4)

        let binCount = 12
        var weights = Array(repeating: 0.0, count: binCount)
        var sums = Array(repeating: RGB(r: 0, g: 0, b: 0), count: binCount)
        var totalWeight = 0.0
        for i in 0..<(side * side) {
            let alpha = Double(pixels[i * 4 + 3]) / 255
            guard alpha > 0.5 else { continue }
            let rgb = RGB(
                r: Double(pixels[i * 4]) / 255 / alpha,
                g: Double(pixels[i * 4 + 1]) / 255 / alpha,
                b: Double(pixels[i * 4 + 2]) / 255 / alpha
            )
            let hsb = rgb.hsb
            totalWeight += alpha
            guard hsb.s > 0.28, hsb.b > 0.25 else { continue }
            let weight = hsb.s * alpha
            let bin = min(binCount - 1, Int(hsb.h * Double(binCount)))
            weights[bin] += weight
            sums[bin] = RGB(r: sums[bin].r + rgb.r * weight, g: sums[bin].g + rgb.g * weight, b: sums[bin].b + rgb.b * weight)
        }
        let colorful = weights.reduce(0, +)
        // 彩色像素太少（黑白图标）：用中性底色。
        guard totalWeight > 0, colorful / totalWeight > 0.06 else { return .neutral }
        let ranked = weights.indices.sorted { weights[$0] > weights[$1] }
        let top = weights[ranked[0]]
        let chosen = ranked.prefix(3).filter { weights[$0] >= top * 0.12 }
        let colors = chosen.map { bin in
            RGB(r: sums[bin].r / weights[bin], g: sums[bin].g / weights[bin], b: sums[bin].b / weights[bin])
        }
        return AppTint(colors: colors)
    }
}

/// App 图标与主色缓存。主色算一次后存到 `Application Support/Suoying/app-colors.json`。
@MainActor
final class AppTintCache {
    static let shared = AppTintCache()

    private var tints: [String: AppTint] = [:]
    private var icons: [String: NSImage] = [:]
    private let fileURL: URL
    private var saveScheduled = false
    /// 缓存格式或取色算法变了就加 1，旧缓存作废。
    private static let version = 1

    private struct Stored: Codable {
        var version: Int
        var tints: [String: AppTint]
    }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Suoying", isDirectory: true)
        fileURL = base.appendingPathComponent("app-colors.json")
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(Stored.self, from: data),
           stored.version == Self.version {
            tints = stored.tints
        }
    }

    func icon(for bundleID: String) -> NSImage {
        if let cached = icons[bundleID] { return cached }
        let image: NSImage
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            image = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            image = NSWorkspace.shared.icon(for: .applicationBundle)
        }
        icons[bundleID] = image
        return image
    }

    func tint(for bundleID: String?) -> AppTint {
        guard let bundleID else { return .neutral }
        if let cached = tints[bundleID] { return cached }
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil else {
            return .neutral
        }
        let tint = AppTint.extract(from: icon(for: bundleID))
        tints[bundleID] = tint
        scheduleSave()
        return tint
    }

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    private func save() {
        saveScheduled = false
        let stored = Stored(version: Self.version, tints: tints)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
