import Foundation
import CoreImage
import Metal
import CoreGraphics

/// Non-Bayer RAW fallback (Fujifilm X-Trans, linear DNG, …) through Apple's
/// Core Image RAW engine. Returns the same GPURawTexture as the Bayer Metal path, so
/// CAMetalLayer display, histogram, clipping/focus overlays, cache, compare and all
/// file/rating features work unchanged. EV and light USM are applied in Core Image;
/// the Bayer path's custom S-curve/saturation is approximated with CIColorControls.
final class AppleRawRenderer: @unchecked Sendable {
    static let shared = AppleRawRenderer()
    private let device: MTLDevice?
    private let context: CIContext?
    private let lock = NSLock()
    private var supportCache: [String: Bool] = [:]

    private init() {
        let dev = MTLCreateSystemDefaultDevice()
        device = dev
        if let dev = dev {
            // NOTE: CIContext(mtlCommandQueue:) with explicit sRGB working/output spaces
            // made the huge linear DNG never finish in the v0.36 experiment; keep the
            // proven mtlDevice context. Serialisation is handled by renderQueue below.
            context = CIContext(mtlDevice: dev, options: [.cacheIntermediates: false])
        } else {
            context = CIContext(options: [.cacheIntermediates: false])
        }
    }

    func supports(_ url: URL) -> Bool {
        let key = url.path
        lock.lock()
        if let hit = supportCache[key] { lock.unlock(); return hit }
        lock.unlock()
        // Missing/unreadable files can still return a CIRAWFilter instance with a
        // zero-sized output image (observed when the external volume is unmounted).
        // Treat those as unsupported and do NOT cache false so a remounted volume works.
        let ok: Bool
        if FileManager.default.fileExists(atPath: url.path),
           let filter = CIRAWFilter(imageURL: url), let image = filter.outputImage,
           image.extent.width > 0, image.extent.height > 0 {
            ok = true
        } else { ok = false }
        if ok { lock.lock(); supportCache[key] = true; lock.unlock() }
        return ok
    }

    /// v0.37 note: the v0.36 report that a dedicated GCD queue / CIContext(mtlCommandQueue:)
    /// "stalled DNG" was a false alarm caused by the G2 volume being unmounted (the DNG
    /// was missing). RAF showed no benefit from a dedicated queue (1129ms vs 1084ms), so
    /// rendering stays on DecodeService's detached task with the proven mtlDevice context.
    /// v0.37 adds CIRAWFilter.scaleFactor before outputImage (RAF fit 361ms vs 502–673ms;
    /// linear DNG unchanged ~4.4–4.9s). Concurrency is bounded by the GPU gate + epoch.
    func renderTexture(_ url: URL, maxPixel: Int?, exposureEV: Float, usmEnabled: Bool, contrastGrade: Int) -> GPURawTexture? {
        let started = CFAbsoluteTimeGetCurrent()
        let timing = TestHooks.env(.gpuTiming) == "1"
            || ProcessInfo.processInfo.environment["FRAMEPICK_TIMING"] == "1"
        guard let device = device, let context = context,
              let filter = CIRAWFilter(imageURL: url) else { return nil }
        // Tell CIRAWFilter the final display size BEFORE asking for outputImage.
        // Measured on the same files: RAF fit 1126ms → 312ms (scaleFactor 2048/7728);
        // linear DNG 4506ms → 4452ms (no real gain; Apple still decodes full linear DNG).
        // The scaleFactor/transform fallback below still covers filters that ignore it.
        let native = filter.nativeSize
        let maxNative = max(native.width, native.height)
        var requestedScale: CGFloat = 1
        if let mp = maxPixel, maxNative > CGFloat(mp) {
            requestedScale = CGFloat(mp) / maxNative
            filter.scaleFactor = Float(requestedScale)
        }
        guard let rawOut = filter.outputImage else { return nil }
        let outExtent = rawOut.extent
        let wasScaledByFilter = requestedScale < 0.999 && max(outExtent.width, outExtent.height) <= CGFloat(maxPixel ?? 0) + 2
        // Gate 6A-3: use CIRAWFilter.nativeSize for the full geometry instead of
        // reconstructing it from rounded scaled extents (X-T4 fit was 6240x4168 vs
        // full 6240x4160). nativeSize is the true Apple output extent (6240x4160),
        // and is oriented to match outputImage (iPhone flip=6 swaps to 3024x4032).
        var nativeW = Int(native.width.rounded()), nativeH = Int(native.height.rounded())
        let outPortrait = outExtent.height > outExtent.width
        let nativePortrait = nativeH > nativeW
        if outPortrait != nativePortrait { swap(&nativeW, &nativeH) }
        let fullW = nativeW > 0 ? nativeW : Int((wasScaledByFilter ? outExtent.width / requestedScale : outExtent.width).rounded())
        let fullH = nativeH > 0 ? nativeH : Int((wasScaledByFilter ? outExtent.height / requestedScale : outExtent.height).rounded())
        guard fullW > 0, fullH > 0 else { return nil }
        var img = rawOut
        if !wasScaledByFilter, let mp = maxPixel, max(outExtent.width, outExtent.height) > CGFloat(mp) {
            let scale = CGFloat(mp) / max(outExtent.width, outExtent.height)
            img = img.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        if abs(exposureEV) > 0.001, let f = CIFilter(name: "CIExposureAdjust") {
            f.setValue(img, forKey: kCIInputImageKey)
            f.setValue(exposureEV, forKey: kCIInputEVKey)
            if let o = f.outputImage { img = o }
        }
        if let f = CIFilter(name: "CIColorControls") {
            f.setValue(img, forKey: kCIInputImageKey)
            // Faithful RAW default: no artistic saturation boost. (1.08 was an
            // unrelated Sony-derived look applied to every Apple RAW; removed after
            // the Ricoh DNG preview→Apple RAW saturation jump investigation.)
            f.setValue(1.0, forKey: kCIInputSaturationKey)
            let contrast = max(0.6, min(1.6, 1.0 + Float(contrastGrade) * 0.05))
            f.setValue(contrast, forKey: kCIInputContrastKey)
            if let o = f.outputImage { img = o }
        }
        if usmEnabled, let f = CIFilter(name: "CIUnsharpMask") {
            f.setValue(img, forKey: kCIInputImageKey)
            f.setValue(1.0, forKey: kCIInputRadiusKey)
            f.setValue(0.35, forKey: kCIInputIntensityKey)
            if let o = f.outputImage { img = o }
        }
        var rect = img.extent.integral
        guard rect.width > 0, rect.height > 0 else { return nil }
        rect.origin = .zero
        let outW = Int(rect.width), outH = Int(rect.height)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let translated = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        // P2-1d: render Core Image directly into the Metal texture instead of a CPU
        // RGBA byte array + MTLTexture.replace (96MP: ~384MB temporary buffer removed).
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: outW, height: outH, mipmapped: false)
        desc.usage = [.shaderRead, .shaderWrite]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc), let cb = device.makeCommandQueue()?.makeCommandBuffer() else { return nil }
        // CIContext.render(to: MTLTexture) writes with Metal's bottom-left texture origin,
        // while the Metal presenter samples uv with a top-left origin. Flip vertically
        // in Core Image coordinates before the direct texture render (the earlier
        // toBitmap + MTLTexture.replace path implicitly produced top-down rows).
        let flipped = translated.transformed(by: CGAffineTransform(scaleX: 1, y: -1))
            .transformed(by: CGAffineTransform(translationX: 0, y: CGFloat(outH)))
        context.render(flipped, to: tex, commandBuffer: cb,
                       bounds: CGRect(x: 0, y: 0, width: outW, height: outH), colorSpace: cs)
        cb.commit()
        cb.waitUntilCompleted()
        if cb.status == .error { return nil }
        let hist = GPURawRenderer.shared.histogram(for: tex)
        if timing {
            let ms = Int((CFAbsoluteTimeGetCurrent() - started) * 1000)
            FileHandle.standardError.write(
                "TIMING appleRender \(url.lastPathComponent) \(ms)ms \(outW)x\(outH) full=\(fullW)x\(fullH)\n".data(using: .utf8)!
            )
        }
        return GPURawTexture(texture: tex, width: outW, height: outH,
                             pixelSize: CGSize(width: fullW, height: fullH), histogram: hist)
    }
}
