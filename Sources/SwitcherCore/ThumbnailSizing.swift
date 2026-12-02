/// 缩略图尺寸计算：按比例缩进一个框里，不放大，乘上屏幕像素倍率。
/// 方案 2.3：不要抓全分辨率再缩小，直接让 ScreenCaptureKit 输出缩略图尺寸。
public enum ThumbnailSizing {
    public struct PixelSize: Equatable, Sendable {
        public let width: Int
        public let height: Int

        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }
    }

    public static func captureSize(
        windowWidth: Double, windowHeight: Double,
        maxWidth: Double, maxHeight: Double, pixelScale: Double
    ) -> PixelSize? {
        guard windowWidth > 0, windowHeight > 0, maxWidth > 0, maxHeight > 0 else { return nil }
        let fit = min(maxWidth / windowWidth, maxHeight / windowHeight, 1)
        let scale = max(pixelScale, 1)
        return PixelSize(
            width: max(1, Int((windowWidth * fit * scale).rounded())),
            height: max(1, Int((windowHeight * fit * scale).rounded()))
        )
    }
}
