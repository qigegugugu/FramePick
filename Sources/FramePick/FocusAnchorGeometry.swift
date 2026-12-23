import CoreGraphics

/// Phase 2 pure geometry for button/keyboard zoom around an active AF point.
enum FocusAnchorGeometry {
    static func focusAnchor(focusNormalized: CGPoint?, pixelSize: CGSize, center: CGPoint,
                            hasCenter: Bool, manualRatioIsNil: Bool, ratio: CGFloat,
                            scale: CGFloat, bounds: CGRect) -> CGPoint? {
        guard let fp = focusNormalized, pixelSize.width >= 1, pixelSize.height >= 1 else { return nil }
        let ppp = ratio / scale
        guard ppp > 0 else { return nil }
        let q = CGPoint(x: fp.x * pixelSize.width, y: fp.y * pixelSize.height)
        let c: CGPoint = (manualRatioIsNil || !hasCenter)
            ? CGPoint(x: pixelSize.width / 2, y: pixelSize.height / 2) : center
        let originX = bounds.midX - c.x * ppp
        let originY = bounds.midY - (pixelSize.height - c.y) * ppp
        return CGPoint(x: originX + q.x * ppp,
                       y: originY + (pixelSize.height - q.y) * ppp)
    }

    /// Cursor (mouse/pinch) anchors always win over the AF anchor.
    static func resolveAnchor(cursor: CGPoint?, focusNormalized: CGPoint?, pixelSize: CGSize,
                              center: CGPoint, hasCenter: Bool, manualRatioIsNil: Bool,
                              ratio: CGFloat, scale: CGFloat, bounds: CGRect) -> CGPoint? {
        if let cursor = cursor { return cursor }
        return focusAnchor(focusNormalized: focusNormalized, pixelSize: pixelSize, center: center,
                           hasCenter: hasCenter, manualRatioIsNil: manualRatioIsNil,
                           ratio: ratio, scale: scale, bounds: bounds)
    }
}
