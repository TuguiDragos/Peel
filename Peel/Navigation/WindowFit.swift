import CoreGraphics

/// Where a window goes when its screen shows less than the window needs: as wide and as tall as the screen shows at
/// most, and inside it. A window that fits keeps its place, wherever the person put it.
enum WindowFit {
    /// Nil when `frame` fits in `visible`, so nothing moves.
    static func fitted(_ frame: CGRect, within visible: CGRect) -> CGRect? {
        guard frame.width > visible.width || frame.height > visible.height else { return nil }
        let width = min(frame.width, visible.width), height = min(frame.height, visible.height)
        return CGRect(
            x: min(max(frame.minX, visible.minX), visible.maxX - width),
            y: min(max(frame.minY, visible.minY), visible.maxY - height),
            width: width,
            height: height
        )
    }
}
