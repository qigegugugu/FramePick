import SwiftUI
import AppKit
import CoreGraphics

/// Commands the toolbar sends to the canvas, plus the zoom state it reports back.
@MainActor
final class ViewerController: ObservableObject {
    weak var view: PhotoNSView?
    @Published private(set) var zoomLabel: String = "—"
    @Published private(set) var isFit: Bool = true
    @Published private(set) var isActual: Bool = false
    /// Rendered photo rect in SwiftUI top-left coordinates (leading/top clamped to 0
    /// when the zoomed photo extends beyond the viewport). Used to anchor EXIF.
    @Published var fitImageRect: CGRect = .zero
    /// Exact displayed photo rect in SwiftUI top-left coordinates, including panned
    /// manual-zoom states (may extend outside the viewport). Used by the AF point box.
    @Published var fullImageRect: CGRect = .zero

    func attach(_ view: PhotoNSView) {
        if self.view === view { return }
        self.view = view
        view.onZoomChanged = { [weak self] label, fit, actual in
            guard let self = self else { return }
            if self.zoomLabel != label { self.zoomLabel = label }
            if self.isFit != fit { self.isFit = fit }
            if self.isActual != actual { self.isActual = actual }
        }
        view.onFitImageRectChanged = { [weak self] rect in
            guard let self = self else { return }
            let old = self.fitImageRect
            if abs(old.minX - rect.minX) > 0.5 || abs(old.minY - rect.minY) > 0.5 ||
                abs(old.width - rect.width) > 0.5 || abs(old.height - rect.height) > 0.5 {
                self.fitImageRect = rect
            }
        }
        view.onFullImageRectChanged = { [weak self] rect in
            guard let self = self else { return }
            let old = self.fullImageRect
            if abs(old.minX - rect.minX) > 0.5 || abs(old.minY - rect.minY) > 0.5 ||
                abs(old.width - rect.width) > 0.5 || abs(old.height - rect.height) > 0.5 {
                self.fullImageRect = rect
            }
        }
        view.publishZoomState()
    }

    func zoomIn() { view?.zoomIn() }
    func zoomOut() { view?.zoomOut() }
    func fit() { view?.zoomToFit() }
    func actual() { view?.zoomToActual() }
}

/// SwiftUI wrapper around the AppKit canvas. The view is handed:
///   - `fitImage`  : the image shown while fit-to-window is active
///                   (half-size RAW in RAW mode, or a 3072px JPEG preview otherwise)
///   - `image`     : the full-size image used for manual zoom
///                   (full RAW once decoded, or the full embedded JPEG in preview mode)
///   - `pixelSize` : the full-resolution pixel dimensions used for all zoom/pan geometry,
///                   independent of which of the two images is currently displayed.
struct PhotoCanvasView: NSViewRepresentable {
    let image: CGImage?
    let fitImage: CGImage?
    let gpuImage: GPURawTexture?
    let gpuFitImage: GPURawTexture?
    let clipMode: Int
    let focusMode: Int
    let pixelSize: CGSize
    let selectionID: Int
    let resetToken: Int
    let focusPoint: FocusPoint?
    let followFocus: Bool
    let compareActive: Bool
    let controller: ViewerController
    let onStep: (Int, Bool) -> Void
    let onRate: (Int) -> Void
    let onMarkKey: (String) -> Bool
    let onEscape: () -> Bool
    let onExposure: (Double) -> Void
    let onContrast: (Int) -> Void
    let onToggleEXIF: () -> Void
    let onToggleHistogram: () -> Void
    let onToggleFocus: () -> Void
    let onToggleSidebar: () -> Void
    let onToggleFilmstrip: () -> Void
    let onToggleUSM: () -> Void
    let onToggleCompare: () -> Void

    func makeNSView(context: Context) -> PhotoNSView {
        let view = PhotoNSView(frame: .zero)
        view.onStep = onStep
        view.onRate = onRate
        view.onMarkKey = onMarkKey
        view.onEscape = onEscape
        view.onExposure = onExposure
        view.onContrast = onContrast
        view.onToggleEXIF = onToggleEXIF
        view.onToggleHistogram = onToggleHistogram
        view.onToggleFocus = onToggleFocus
        view.onToggleSidebar = onToggleSidebar
        view.onToggleFilmstrip = onToggleFilmstrip
        view.onToggleUSM = onToggleUSM
        view.onToggleCompare = onToggleCompare
        controller.attach(view)
        return view
    }

    func updateNSView(_ nsView: PhotoNSView, context: Context) {
        nsView.onStep = onStep
        nsView.onRate = onRate
        nsView.onMarkKey = onMarkKey
        nsView.onEscape = onEscape
        nsView.onExposure = onExposure
        nsView.onContrast = onContrast
        nsView.onToggleEXIF = onToggleEXIF
        nsView.onToggleHistogram = onToggleHistogram
        nsView.onToggleFocus = onToggleFocus
        nsView.onToggleSidebar = onToggleSidebar
        nsView.onToggleFilmstrip = onToggleFilmstrip
        nsView.onToggleUSM = onToggleUSM
        nsView.onToggleCompare = onToggleCompare
        nsView.isCompareActive = compareActive
        controller.attach(nsView)
        nsView.setImage(image, fitImage: fitImage, gpuImage: gpuImage, gpuFitImage: gpuFitImage, clipMode: clipMode, focusMode: focusMode,
                        pixelSize: pixelSize, selectionID: selectionID, resetToken: resetToken,
                        focusPoint: focusPoint, followFocus: followFocus)
    }
}

final class PhotoNSView: NSView {
    private static let background = NSColor(calibratedRed: 0.039, green: 0.043, blue: 0.055, alpha: 1)
    private static let maxRatio: CGFloat = 4.0   // 400% (device pixels per image pixel)

    private var image: CGImage?
    private var fitImage: CGImage?
    private var gpuImage: GPURawTexture?
    private var gpuFitImage: GPURawTexture?
    private var clipMode: Int = 0
    private var focusMode: Int = 0
    private var pixelSize: CGSize = .zero

    /// Device pixels per image pixel. nil = fit to window.
    private var manualRatio: CGFloat?
    /// Center of the visible region in image pixels, measured from the top-left.
    private var center: CGPoint = .zero
    private var hasCenter = false
    private var lastResetToken = Int.min
    private var lastSelectionID = Int.min
    private var focusFollowSelectionID = Int.min
    private var followFocus: Bool = true
    private var focusPoint: FocusPoint?

    private var keyMonitor: Any?
    private var scrollAccumulator: CGFloat = 0
    private var scrollGestureFired = false
    private var dragStart: NSPoint?
    private var dragStartCenter: CGPoint = .zero
    private let imageLayer = CALayer()
    /// Snapshot of the old frame during a preview→RAW crossfade (same photo only).
    private let transitionLayer = CALayer()
    /// Old GPU texture is presented into this second CAMetalLayer underneath metalLayer,
    /// then metalLayer fades in over it (Metal crossfade; no hard texture swap).
    private let oldMetalLayer = CAMetalLayer()
    private let metalLayer = CAMetalLayer()
    private let metalPresenter = MetalPhotoPresenter()
    private var transitionOldGPUTexture: GPURawTexture?
    private weak var lastPresentedTexture: GPURawTexture?
    private var lastPresentedDest: CGRect = .null
    private var lastPresentedBounds: CGRect = .null
    private var lastPresentedScale: CGFloat = 0
    private var lastPresentedClip: Int = 0
    private var lastPresentedFocus: Int = 0
    private var transitionGeneration = 0
    private var lastReportedFitRect = CGRect.null
    private var lastReportedFullRect = CGRect.null
    private var layerImage: CGImage?

    var onStep: ((Int, Bool) -> Void)?
    var onRate: ((Int) -> Void)?
    var onMarkKey: ((String) -> Bool)?
    var onEscape: (() -> Bool)?
    var onExposure: ((Double) -> Void)?
    var onContrast: ((Int) -> Void)?
    var onToggleEXIF: (() -> Void)?
    var onToggleHistogram: (() -> Void)?
    var onToggleFocus: (() -> Void)?
    var onToggleSidebar: (() -> Void)?
    var onToggleFilmstrip: (() -> Void)?
    var onToggleUSM: (() -> Void)?
    var onToggleCompare: (() -> Void)?
    var isCompareActive: Bool = false
    var onZoomChanged: ((String, Bool, Bool) -> Void)?
    var onFitImageRectChanged: ((CGRect) -> Void)?
    var onFullImageRectChanged: ((CGRect) -> Void)?

    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = PhotoNSView.background.cgColor
        layer?.masksToBounds = true
        imageLayer.contentsGravity = .resize
        imageLayer.minificationFilter = .trilinear
        imageLayer.magnificationFilter = .linear
        imageLayer.isOpaque = true
        imageLayer.actions = [
            "contents": NSNull(), "frame": NSNull(), "bounds": NSNull(),
            "position": NSNull(), "hidden": NSNull(),
        ]
        layer?.addSublayer(imageLayer)
        transitionLayer.contentsGravity = .resize
        transitionLayer.minificationFilter = .trilinear
        transitionLayer.magnificationFilter = .linear
        transitionLayer.isOpaque = true
        transitionLayer.isHidden = true
        transitionLayer.opacity = 0
        transitionLayer.actions = [
            "contents": NSNull(), "frame": NSNull(), "bounds": NSNull(),
            "position": NSNull(), "hidden": NSNull(),
        ]
        layer?.addSublayer(transitionLayer)
        if let dev = metalPresenter.device {
            for layer in [oldMetalLayer, metalLayer] {
                layer.device = dev
                layer.pixelFormat = .bgra8Unorm
                layer.framebufferOnly = true
                layer.isOpaque = true
                layer.maximumDrawableCount = 3
                layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
                layer.actions = [
                    "contents": NSNull(), "frame": NSNull(), "bounds": NSNull(),
                    "position": NSNull(), "hidden": NSNull(), "opacity": NSNull(),
                ]
            }
            oldMetalLayer.isHidden = true
            oldMetalLayer.isOpaque = false
            layer?.addSublayer(oldMetalLayer)
            metalLayer.isHidden = true
            layer?.addSublayer(metalLayer)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    // MARK: - View lifecycle

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            removeKeyMonitor()
        } else {
            installKeyMonitor()
            window?.makeFirstResponder(self)
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateImageLayer()
    }

    override func layout() {
        super.layout()
        clampCenter()
        updateImageLayer()
        if manualRatio == nil { publishZoomState() }
    }

    // MARK: - Incoming state

    func setImage(_ newImage: CGImage?, fitImage newFit: CGImage?, gpuImage newGPU: GPURawTexture?, gpuFitImage newGPUFit: GPURawTexture?, clipMode newClip: Int = 0, focusMode newFocus: Int = 0, pixelSize newPixelSize: CGSize, selectionID newSelectionID: Int, resetToken: Int, focusPoint newFocusPoint: FocusPoint? = nil, followFocus newFollowFocus: Bool = true) {
        let oldDisplay = layerImage
        let oldGPUDisplay = (manualRatio != nil) ? (gpuImage ?? gpuFitImage) : (gpuFitImage ?? gpuImage)
        let selectionChanged = newSelectionID != lastSelectionID
        // During direct Apple RAW selection AppState briefly publishes "loading" with
        // nil images while preserving the previous pixelSize. Do not consume the
        // selection/focus-follow on that blank frame: otherwise when the real texture
        // arrives selectionChanged is already false and followFocus never centers at
        // the new native pixelSize.
        let hasDisplayPayload = newImage != nil || newFit != nil || newGPU != nil || newGPUFit != nil
        if resetToken != lastResetToken {
            lastResetToken = resetToken
            hasCenter = false
            center = .zero
            if manualRatio != nil { manualRatio = nil }
        }
        image = newImage
        fitImage = newFit
        gpuImage = newGPU
        gpuFitImage = newGPUFit
        clipMode = newClip
        focusMode = newFocus
        pixelSize = newPixelSize
        followFocus = newFollowFocus
        focusPoint = newFocusPoint
        if hasDisplayPayload { lastSelectionID = newSelectionID }

        if hasValidSize {
            if !hasCenter {
                center = CGPoint(x: pixelSize.width / 2, y: pixelSize.height / 2)
                hasCenter = true
            }
            if let ratio = manualRatio {
                if ratio <= fitRatio() * 1.0005 {
                    manualRatio = nil
                } else {
                    clampCenter()
                }
            }
        } else {
            manualRatio = nil
            hasCenter = false
        }
        var focusFollowed = false
        if selectionChanged {
            focusFollowSelectionID = Int.min
            if hasDisplayPayload, hasValidSize, manualRatio != nil, followFocus {
                // Decide the viewport BEFORE painting the new photo:
                // - prefetched/cached AF point is already available -> center on it;
                // - not available yet -> center the image (never jump when EXIF arrives).
                // Once painted we never auto-recenter this selection; manual panning stays.
                if let fp = focusPoint {
                    center = CGPoint(x: fp.centerX * pixelSize.width, y: fp.centerY * pixelSize.height)
                } else {
                    center = CGPoint(x: pixelSize.width / 2, y: pixelSize.height / 2)
                }
                hasCenter = true
                focusFollowSelectionID = lastSelectionID
                clampCenter()
                focusFollowed = true
            }
        }
        let newDisplay: CGImage? = (manualRatio != nil) ? (image ?? fitImage) : (fitImage ?? image)
        if selectionChanged {
            updateImageLayer(crossfadeFrom: nil, keepTransition: false)
        } else if focusFollowed {
            updateImageLayer()
        } else if let old = oldDisplay, let new = newDisplay, old !== new {
            // Same photo upgraded (preview→RAW half or full RAW): dissolve the old
            // colours into the new render instead of an abrupt JPEG→RAW flash.
            updateImageLayer(crossfadeFrom: old, keepTransition: false)
        } else {
            // Same selection: pass old strong display references so Metal/GPU upgrades
            // can crossfade instead of hard-cutting. Status/EXIF-only updates have
            // oldGPU === newGPU and do not start a transition.
            updateImageLayer(crossfadeFrom: oldDisplay, keepTransition: true,
                             crossfadeFromGPU: selectionChanged ? nil : oldGPUDisplay)
        }
        publishZoomState()
    }

    // MARK: - Geometry

    private var hasValidSize: Bool { pixelSize.width >= 1 && pixelSize.height >= 1 }

    private var backingScale: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    private func fitRatio() -> CGFloat {
        CanvasGeometry.fitRatio(pixelSize: pixelSize, backingScale: backingScale, bounds: bounds)
    }

    private var currentRatio: CGFloat {
        guard hasValidSize else { return 1 }
        return manualRatio ?? fitRatio()
    }

    func publishZoomState() {
        guard hasValidSize, image != nil || fitImage != nil || gpuImage != nil || gpuFitImage != nil else {
            onZoomChanged?("—", true, false)
            return
        }
        let ratio = currentRatio
        let fit = manualRatio == nil
        let actual = manualRatio != nil && abs(ratio - 1.0) < 0.005
        let label = "\(Int((ratio * 100).rounded()))%"
        onZoomChanged?(label, fit, actual)
    }

    private func clampCenter() {
        guard manualRatio != nil, hasValidSize else { return }
        let imgW = pixelSize.width
        let imgH = pixelSize.height
        let pointsPerPixel = currentRatio / backingScale
        guard pointsPerPixel > 0, bounds.width > 0, bounds.height > 0 else { return }
        if !hasCenter {
            center = CGPoint(x: imgW / 2, y: imgH / 2)
            hasCenter = true
        }
        let visibleW = bounds.width / pointsPerPixel
        let visibleH = bounds.height / pointsPerPixel
        if imgW <= visibleW {
            center.x = imgW / 2
        } else {
            center.x = min(max(center.x, visibleW / 2), imgW - visibleW / 2)
        }
        if imgH <= visibleH {
            center.y = imgH / 2
        } else {
            center.y = min(max(center.y, visibleH / 2), imgH - visibleH / 2)
        }
    }

    /// Converts a point in view coordinates (bottom-left origin) to image pixels (top-left origin).
    private func imagePoint(at viewPoint: NSPoint) -> CGPoint? {
        guard hasValidSize else { return nil }
        let scale = backingScale
        let imgW = pixelSize.width
        let imgH = pixelSize.height
        let pointsPerPixel = currentRatio / scale
        guard pointsPerPixel > 0 else { return nil }
        let c: CGPoint = (manualRatio == nil || !hasCenter)
            ? CGPoint(x: imgW / 2, y: imgH / 2)
            : center
        let originX = bounds.midX - c.x * pointsPerPixel
        let originY = bounds.midY - (imgH - c.y) * pointsPerPixel
        let x = (viewPoint.x - originX) / pointsPerPixel
        let yFromBottom = (viewPoint.y - originY) / pointsPerPixel
        return CGPoint(x: x, y: imgH - yFromBottom)
    }

    // MARK: - Layer rendering

    /// The photo is composited by Core Animation on the GPU: the NSView's layer clips,
    /// and a single sublayer holds the CGImage and is repositioned/rescaled. Fit view shows
    /// the (possibly half-size RAW) `fitImage`; manual zoom shows `image`, falling back to
    /// `fitImage` upscaled while the full render is still decoding (same RAW colour).
    private func updateImageLayer(crossfadeFrom old: CGImage? = nil, keepTransition: Bool = false,
                                  crossfadeFromGPU oldGPU: GPURawTexture? = nil) {
        let display: CGImage? = (manualRatio != nil) ? (image ?? fitImage) : (fitImage ?? image)
        let gpuDisplay: GPURawTexture? = (manualRatio != nil) ? (gpuImage ?? gpuFitImage) : (gpuFitImage ?? gpuImage)
        guard (display != nil || (gpuDisplay != nil && metalPresenter.isAvailable)),
              hasValidSize, bounds.width > 0, bounds.height > 0 else {
            imageLayer.contents = nil
            layerImage = nil
            imageLayer.isHidden = true
            metalLayer.isHidden = true
            lastPresentedTexture = nil
            stopTransition()
            return
        }
        let scale = backingScale
        let imgW = pixelSize.width
        let imgH = pixelSize.height
        let r = currentRatio
        let pointsPerPixel = r / scale
        let c: CGPoint = (manualRatio == nil || !hasCenter)
            ? CGPoint(x: imgW / 2, y: imgH / 2)
            : center
        let available = CanvasGeometry.availableRect(in: bounds)
        let originX = available.midX - c.x * pointsPerPixel
        let originY = available.midY - (imgH - c.y) * pointsPerPixel
        let dest = CGRect(
            x: originX, y: originY,
            width: imgW * pointsPerPixel, height: imgH * pointsPerPixel
        )

        // Always report the visible photo's top-left anchor (clamped to the viewport).
        // In fit mode this is the exact displayed photo rect; when manually zoomed in
        // the image extends past the viewport, so the top-left clamps to 0 and panning
        // does not churn SwiftUI updates. This also covers zoomed states that still
        // have letterbox bars on one axis.
        let topRect = CGRect(
            x: max(dest.minX, 0), y: max(bounds.height - dest.maxY, 0),
            width: dest.width, height: dest.height
        )
        if lastReportedFitRect.isNull ||
            abs(lastReportedFitRect.minX - topRect.minX) > 0.5 || abs(lastReportedFitRect.minY - topRect.minY) > 0.5 ||
            abs(lastReportedFitRect.width - topRect.width) > 0.5 || abs(lastReportedFitRect.height - topRect.height) > 0.5 {
            lastReportedFitRect = topRect
            onFitImageRectChanged?(topRect)
        }
        let fullRect = CGRect(
            x: dest.minX, y: bounds.height - dest.maxY,
            width: dest.width, height: dest.height
        )
        if lastReportedFullRect.isNull ||
            abs(lastReportedFullRect.minX - fullRect.minX) > 0.5 || abs(lastReportedFullRect.minY - fullRect.minY) > 0.5 ||
            abs(lastReportedFullRect.width - fullRect.width) > 0.5 || abs(lastReportedFullRect.height - fullRect.height) > 0.5 {
            lastReportedFullRect = fullRect
            onFullImageRectChanged?(fullRect)
        }

        // Primary FRV-like path: finished GPU RAW texture presented straight into a
        // viewport-sized CAMetalLayer drawable. No getBytes / CGImage / CA image upload.
        if let gpu = gpuDisplay, metalPresenter.isAvailable {
            let ds = CGSize(width: max(1, (bounds.width * scale).rounded()),
                            height: max(1, (bounds.height * scale).rounded()))
            let needsPresent = lastPresentedTexture !== gpu || lastPresentedDest != dest ||
                lastPresentedBounds != bounds || lastPresentedScale != scale ||
                metalLayer.drawableSize != ds || metalLayer.isHidden || lastPresentedClip != clipMode || lastPresentedFocus != focusMode
            let previousTexture = lastPresentedTexture
            if needsPresent {
                if metalLayer.drawableSize != ds { metalLayer.drawableSize = ds }
                metalLayer.frame = bounds
                metalLayer.contentsScale = scale
                metalLayer.isHidden = false
                stopTransition()
                metalPresenter.present(texture: gpu.texture, dest: dest, viewBounds: bounds, scale: scale, layer: metalLayer, clipMode: clipMode, focusMode: focusMode)
                // Phase 1: fit→zoom→full and preview→Apple/GPU now crossfade over
                // 160ms instead of hard-cutting. Old texture is strongly held by
                // transitionOldGPUTexture until the animation completes, so LRU
                // eviction cannot deallocate it mid-transition.
                let oldTex = oldGPU ?? previousTexture
                if let oldTex = oldTex, oldTex !== gpu {
                    startMetalCrossfade(oldTexture: oldTex, oldImage: nil, dest: dest, bounds: bounds,
                                        scale: scale, clipMode: clipMode, focusMode: focusMode)
                } else if let old = old {
                    startMetalCrossfade(oldTexture: nil, oldImage: old, dest: dest, bounds: bounds,
                                        scale: scale, clipMode: clipMode, focusMode: focusMode)
                } else {
                    metalLayer.opacity = 1
                    metalLayer.removeAnimation(forKey: "rawMetalCrossfade")
                    oldMetalLayer.isHidden = true
                    transitionOldGPUTexture = nil
                }
                lastPresentedTexture = gpu
                lastPresentedDest = dest
                lastPresentedBounds = bounds
                lastPresentedScale = scale
                lastPresentedClip = clipMode
                lastPresentedFocus = focusMode
            }
            return
        }
        metalLayer.isHidden = true
        lastPresentedTexture = nil
        guard let display = display else { return }
        if layerImage !== display {
            imageLayer.contents = display
            layerImage = display
        }
        imageLayer.isHidden = false
        imageLayer.frame = dest
        imageLayer.contentsScale = scale
        imageLayer.minificationFilter = r < 1.0 ? .trilinear : .linear
        if let old = old, old !== display {
            startCrossfade(from: old, frame: dest, scale: scale, filter: r < 1.0 ? .trilinear : .linear)
        } else if !keepTransition {
            stopTransition()
        }
    }

    private func startCrossfade(from old: CGImage, frame: CGRect, scale: CGFloat, filter: CALayerContentsFilter) {
        transitionGeneration += 1
        let gen = transitionGeneration
        transitionLayer.removeAllAnimations()
        transitionLayer.contents = old
        transitionLayer.frame = frame
        transitionLayer.contentsScale = scale
        transitionLayer.minificationFilter = filter
        transitionLayer.opacity = 0
        transitionLayer.isHidden = false
        let anim = CABasicAnimation(keyPath: "opacity")
        anim.fromValue = 1.0
        anim.toValue = 0.0
        anim.duration = 0.20
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        transitionLayer.add(anim, forKey: "rawCrossfade")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self = self, self.transitionGeneration == gen else { return }
            self.transitionLayer.removeAllAnimations()
            self.transitionLayer.isHidden = true
            self.transitionLayer.contents = nil
            self.transitionLayer.opacity = 0
        }
    }

    private func startMetalCrossfade(oldTexture: GPURawTexture?, oldImage: CGImage?, dest: CGRect,
                                     bounds: CGRect, scale: CGFloat, clipMode: Int, focusMode: Int) {
        transitionGeneration += 1
        let gen = transitionGeneration
        transitionOldGPUTexture = oldTexture   // strong reference during fade
        transitionLayer.removeAllAnimations()
        if let oldImage = oldImage {
            transitionLayer.contents = oldImage
            transitionLayer.frame = dest
            transitionLayer.contentsScale = scale
            transitionLayer.minificationFilter = currentRatio < 1.0 ? .trilinear : .linear
            transitionLayer.isHidden = false
            transitionLayer.opacity = 1
        } else {
            transitionLayer.contents = nil
            transitionLayer.isHidden = true
            transitionLayer.opacity = 0
        }
        if let oldTexture = oldTexture, metalPresenter.isAvailable {
            let ds = CGSize(width: max(1, (bounds.width * scale).rounded()),
                            height: max(1, (bounds.height * scale).rounded()))
            if oldMetalLayer.drawableSize != ds { oldMetalLayer.drawableSize = ds }
            oldMetalLayer.frame = bounds
            oldMetalLayer.contentsScale = scale
            oldMetalLayer.isHidden = false
            metalPresenter.present(texture: oldTexture.texture, dest: dest, viewBounds: bounds, scale: scale,
                                   layer: oldMetalLayer, clipMode: clipMode, focusMode: focusMode)
        } else {
            oldMetalLayer.isHidden = true
        }
        metalLayer.removeAnimation(forKey: "rawMetalCrossfade")
        metalLayer.opacity = 1
        let anim = CABasicAnimation(keyPath: "opacity")
        anim.fromValue = 0.0
        anim.toValue = 1.0
        anim.duration = 0.16
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        metalLayer.add(anim, forKey: "rawMetalCrossfade")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self = self, self.transitionGeneration == gen else { return }
            self.metalLayer.removeAnimation(forKey: "rawMetalCrossfade")
            self.metalLayer.opacity = 1
            self.oldMetalLayer.isHidden = true
            self.transitionLayer.isHidden = true
            self.transitionLayer.contents = nil
            self.transitionLayer.opacity = 0
            self.transitionOldGPUTexture = nil
        }
    }

    private func stopTransition() {
        transitionGeneration += 1
        transitionLayer.removeAllAnimations()
        transitionLayer.isHidden = true
        transitionLayer.contents = nil
        transitionLayer.opacity = 0
        metalLayer.removeAnimation(forKey: "rawMetalCrossfade")
        metalLayer.opacity = 1
        oldMetalLayer.isHidden = true
        transitionOldGPUTexture = nil
    }

    // MARK: - Zoom

    /// Sets the zoom ratio (device pixels per image pixel), optionally keeping the image
    /// point under `anchor` fixed (cursor-centred zoom).
    private func setRatio(_ newRatio: CGFloat, anchor: NSPoint?) {
        guard hasValidSize, image != nil || fitImage != nil || gpuImage != nil || gpuFitImage != nil else { return }
        let fit = fitRatio()
        let upper = max(Self.maxRatio, fit)
        let ratio = min(max(newRatio, fit), upper)
        let oldRatio = currentRatio
        guard abs(ratio - oldRatio) > 0.0001 else { return }

        let scale = backingScale
        var anchorImagePoint: CGPoint?
        if let anchor = anchor {
            anchorImagePoint = imagePoint(at: anchor)
        } else if manualRatio == nil {
            // Buttons / keyboard zoom from fit: zoom around the image centre.
            center = CGPoint(x: pixelSize.width / 2, y: pixelSize.height / 2)
            hasCenter = true
        }

        manualRatio = abs(ratio - fit) < 0.0005 ? nil : ratio

        if let anchor = anchor, let q = anchorImagePoint {
            let pointsPerPixel = currentRatio / scale
            center.x = q.x - (anchor.x - bounds.midX) / pointsPerPixel
            center.y = q.y - (anchor.y - bounds.midY) / pointsPerPixel
            hasCenter = true
        }
        clampCenter()
        publishZoomState()
        updateImageLayer()
    }

    /// Phase 2: buttons / keyboard +/- / Z zoom around the active AF point when one
    /// exists; otherwise fall back to the viewport center (anchor == nil). Mouse/pinch
    /// already pass the cursor in `setRatio` and remain cursor-anchored.
    private func focusZoomAnchor() -> NSPoint? {
        guard hasValidSize else { return nil }
        return FocusAnchorGeometry.focusAnchor(
            focusNormalized: focusPoint.map { CGPoint(x: $0.centerX, y: $0.centerY) },
            pixelSize: pixelSize, center: center, hasCenter: hasCenter,
            manualRatioIsNil: manualRatio == nil, ratio: currentRatio,
            scale: backingScale, bounds: bounds)
    }
    func zoomIn() { setRatio(currentRatio * 1.25, anchor: focusZoomAnchor()) }
    func zoomOut() { setRatio(currentRatio / 1.25, anchor: focusZoomAnchor()) }
    func zoomToFit() {
        guard hasValidSize, manualRatio != nil else { return }
        manualRatio = nil
        publishZoomState()
        updateImageLayer()
    }
    func zoomToActual() {
        guard hasValidSize else { return }
        setRatio(1.0, anchor: focusZoomAnchor())
    }
    func toggleZoomMode() {
        guard hasValidSize else { return }
        if manualRatio == nil {
            zoomToActual()
        } else {
            zoomToFit()
        }
    }

    // MARK: - Keyboard

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, let window = self.window, window.isKeyWindow,
                  event.window === window else { return event }
            if let responder = window.firstResponder, responder is NSTextView { return event }
            let blocked = event.modifierFlags.intersection([.command, .control, .option])
            guard blocked.isEmpty else { return event }
            if event.keyCode == 53, self.onEscape?() == true { return nil }
            if self.isCompareActive {
                // Compare overlay owns zoom keys while open; don't zoom the hidden
                // background canvas behind it.
                let c = event.charactersIgnoringModifiers?.lowercased() ?? ""
                if ["=", "+", "-", "_"].contains(c) { return event }
            }
            if event.keyCode == 49 { // Space = next, Shift+Space = previous
                self.onStep?(event.modifierFlags.contains(.shift) ? -1 : 1, event.isARepeat)
                return nil
            }

            switch event.keyCode {
            case 123, 126: // left, up
                self.onStep?(-1, event.isARepeat)
                return nil
            case 124, 125: // right, down
                self.onStep?(1, event.isARepeat)
                return nil
            default:
                if let chars = event.charactersIgnoringModifiers?.lowercased() {
                    switch chars {
                    case "z":
                        self.toggleZoomMode()
                        return nil
                    case "=", "+":
                        self.zoomIn()
                        return nil
                    case "-", "_":
                        self.zoomOut()
                        return nil
                    case "[": self.onExposure?(-0.33); return nil
                    case "]": self.onExposure?(0.33); return nil
                    case ",": self.onContrast?(-1); return nil
                    case ".": self.onContrast?(1); return nil
                    case "i": self.onToggleEXIF?(); return nil
                    case "h": self.onToggleHistogram?(); return nil
                    case "f": self.onToggleFocus?(); return nil
                    case "l": self.onToggleSidebar?(); return nil
                    case "t": self.onToggleFilmstrip?(); return nil
                    case "m": self.onToggleUSM?(); return nil
                    case "c": self.onToggleCompare?(); return nil
                    default:
                        if self.onMarkKey?(chars) == true { return nil }
                        // 0–5 = star rating (0 clears); zoom lives on Z / + / − / toolbar.
                        if chars.count == 1, let digit = Int(chars), (0...5).contains(digit) {
                            self.onRate?(digit)
                            return nil
                        }
                    }
                }
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    // MARK: - Mouse / trackpad

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)

        if event.clickCount == 2 {
            if manualRatio == nil {
                // Zoom in around the clicked point.
                setRatio(1.0, anchor: point)
            } else {
                zoomToFit()
            }
            return
        }

        if manualRatio != nil {
            dragStart = point
            dragStartCenter = center
        } else {
            dragStart = nil
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard manualRatio != nil, let start = dragStart, hasValidSize else { return }
        let p = convert(event.locationInWindow, from: nil)
        let pointsPerPixel = currentRatio / backingScale
        guard pointsPerPixel > 0 else { return }
        center.x = dragStartCenter.x - (p.x - start.x) / pointsPerPixel
        center.y = dragStartCenter.y + (p.y - start.y) / pointsPerPixel
        clampCenter()
        updateImageLayer()
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
    }

    override func scrollWheel(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        // ⌘ + scroll zooms around the pointer.
        if event.modifierFlags.contains(.command) {
            let factor: CGFloat
            if event.hasPreciseScrollingDeltas {
                factor = CGFloat(exp(Double(event.scrollingDeltaY) * 0.01))
            } else if event.scrollingDeltaY > 0 {
                factor = 1.12
            } else if event.scrollingDeltaY < 0 {
                factor = 0.89
            } else {
                factor = 1.0
            }
            setRatio(currentRatio * factor, anchor: point)
            return
        }

        if manualRatio != nil {
            guard hasValidSize else { return }
            let pointsPerPixel = currentRatio / backingScale
            guard pointsPerPixel > 0 else { return }
            // Match the system Quick Look / NSScrollView pan exactly. Measured with an
            // offscreen NSScrollView + synthetic scroll events: in a flipped document,
            // positive scrollingDeltaX/Y decreases the clip view's bounds origin on
            // both axes, i.e. the content moves opposite the delta:
            //   positive Δx → image moves right; positive Δy → image moves down.
            // Our top-left-origin centre therefore moves by MINUS the delta on both axes.
            // (With natural scrolling, a right-to-left two-finger swipe produces a
            // negative Δx, so the image moves left — exactly what Quick Look does.)
            let lineScale: CGFloat = event.hasPreciseScrollingDeltas ? 1.0 : 32.0
            center.x -= event.scrollingDeltaX * lineScale / pointsPerPixel
            center.y -= event.scrollingDeltaY * lineScale / pointsPerPixel
            clampCenter()
            updateImageLayer()
            return
        }

        // Fit mode: mouse wheel or a two-finger scroll switches photos. A trackpad flick
        // fires once per gesture (threshold + moment updates ignored), so it can't race
        // through many photos; a discrete mouse wheel fires once per notch.
        if event.hasPreciseScrollingDeltas {
            if event.phase == .began {
                scrollAccumulator = 0
                scrollGestureFired = false
            }
            if !event.momentumPhase.isEmpty { return }
            if event.phase == .ended || event.phase == .cancelled {
                scrollAccumulator = 0
                scrollGestureFired = false
                return
            }
            guard !scrollGestureFired else { return }
            scrollAccumulator += event.scrollingDeltaY
            if abs(scrollAccumulator) >= 24 {
                let goingNext = scrollAccumulator < 0
                scrollAccumulator = 0
                scrollGestureFired = true
                onStep?(goingNext ? 1 : -1, false)
            }
            return
        }
        scrollAccumulator += event.scrollingDeltaY
        if scrollAccumulator <= -1 {
            scrollAccumulator = 0
            onStep?(1, false)
        } else if scrollAccumulator >= 1 {
            scrollAccumulator = 0
            onStep?(-1, false)
        }
    }

    override func magnify(with event: NSEvent) {
        let factor = max(0.2, 1.0 + event.magnification)
        // Trackpad pinch zooms around the already-chosen image centre (or the image
        // centre at fit), not the mouse cursor. ⌘+scroll keeps pointer-anchored zoom.
        setRatio(currentRatio * factor, anchor: nil)
    }
}
