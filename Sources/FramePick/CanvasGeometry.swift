import CoreGraphics

/// One shared geometry definition for fit and zoom/full-rect mapping. Safe margin is
/// only applied to the fit viewport (symmetric, so the center is unchanged for pan/
/// zoom). fitImageRect / fullImageRect / focusPointOverlay all derive from the same
/// PhotoNSView available rect via ViewerController.
enum CanvasGeometry {
    static func safeMargin(forViewportWidth width: CGFloat) -> CGFloat {
        min(20, max(12, width * 0.015))
    }

    static func availableRect(in bounds: CGRect) -> CGRect {
        let m = safeMargin(forViewportWidth: bounds.width)
        return CGRect(x: bounds.minX + m, y: bounds.minY + m,
                      width: max(1, bounds.width - 2 * m), height: max(1, bounds.height - 2 * m))
    }

    static func fitRatio(pixelSize: CGSize, backingScale: CGFloat, bounds: CGRect) -> CGFloat {
        let available = availableRect(in: bounds)
        let viewW = max(available.width * backingScale, 1)
        let viewH = max(available.height * backingScale, 1)
        return min(viewW / max(pixelSize.width, 1), viewH / max(pixelSize.height, 1))
    }
}
