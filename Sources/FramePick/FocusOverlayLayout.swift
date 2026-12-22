import CoreGraphics

/// Pure mapping used by the AF overlay. Deliberately independent of PhotoCanvasView's
/// fit/zoom math: callers pass the already-computed image rect. Keeping this pure lets
/// us unit-test normalized-point alignment and the no-AF case without altering geometry.
enum FocusOverlayLayout {
    struct Frame: Equatable {
        let center: CGPoint
        let size: CGSize
        let frame: CGRect
    }

    static func frame(for fp: FocusPoint?, in imageRect: CGRect) -> Frame? {
        guard let fp = fp else { return nil }
        guard imageRect.width > 1, imageRect.height > 1,
              fp.centerX.isFinite, fp.centerY.isFinite,
              fp.width.isFinite, fp.height.isFinite else { return nil }
        let cx = imageRect.minX + fp.centerX * imageRect.width
        let cy = imageRect.minY + fp.centerY * imageRect.height
        let w = max(18, fp.width * imageRect.width)
        let h = max(18, fp.height * imageRect.height)
        let rect = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
        return Frame(center: CGPoint(x: cx, y: cy), size: CGSize(width: w, height: h), frame: rect)
    }
}
