import Foundation
import Metal
import CoreGraphics
import CLibRaw

struct GPURawOutput {
    let image: CGImage
    let pixelSize: CGSize
}

/// A finished GPU RAW image that stays on the GPU. The display layer samples this
/// texture directly — no getBytes(), no CGImage, no Core Animation upload.
final class GPURawTexture: @unchecked Sendable {
    let texture: MTLTexture
    let width: Int
    let height: Int
    /// Full-resolution sensor image dimensions used for zoom/pan/EXIF geometry.
    let pixelSize: CGSize
    let histogram: HistogramData?
    init(texture: MTLTexture, width: Int, height: Int, pixelSize: CGSize, histogram: HistogramData? = nil) {
        self.texture = texture
        self.width = width
        self.height = height
        self.pixelSize = pixelSize
        self.histogram = histogram
    }
    var byteSize: Int { width * height * 4 }
}

/// Unpacked Bayer texture + metadata kept for the current photo so zoom / 100%
/// re-renders do not pay LibRaw open/unpack + 100MB upload again. Only current main
/// renders populate this tiny LRU (prefetch renders do not evict the current entry).
private final class BayerCacheEntry {
    let texture: MTLTexture
    let rawW: Int, rawH: Int, imgW: Int, imgH: Int, left: Int, top: Int
    let filters: UInt32
    let black: Float, white: Float
    let preMul: [Float]
    let rgbCam: [Float]
    let flip: Int
    init(texture: MTLTexture, rawW: Int, rawH: Int, imgW: Int, imgH: Int, left: Int, top: Int,
         filters: UInt32, black: Float, white: Float, preMul: [Float], rgbCam: [Float], flip: Int) {
        self.texture = texture
        self.rawW = rawW; self.rawH = rawH; self.imgW = imgW; self.imgH = imgH
        self.left = left; self.top = top; self.filters = filters
        self.black = black; self.white = white; self.preMul = preMul; self.rgbCam = rgbCam
        self.flip = flip
    }
}

/// Metal Bayer demosaic + colour pipeline. LibRaw is used only to unpack the sensor
/// plane (A1 ≈32ms warm / C2 ≈21ms, no CPU demosaic); this renderer uploads the
/// 16-bit Bayer plane to the Apple GPU, interpolates RGB, applies camera white
/// balance + the camera→sRGB matrix + the same fixed exposure/gamma baseline as the
/// CPU RAW path, and returns a CGImage. Fitting a 2048px RAW preview takes only a
/// few ms of GPU time, so RAW can be shown immediately without JPEG colour jumping.
final class GPURawRenderer: @unchecked Sendable {
    static let shared = GPURawRenderer()

    private let device: MTLDevice?
    private let queue: MTLCommandQueue?
    private let pipeline: MTLComputePipelineState?
    private let sharpenPipeline: MTLComputePipelineState?
    private let histogramPipeline: MTLComputePipelineState?
    private let orientPipeline: MTLComputePipelineState?
    private let bayerLock = NSLock()
    private var bayerCache: [String: BayerCacheEntry] = [:]
    private var bayerOrder: [String] = []
    private let bayerCacheLimit = 2
    private let supportsLock = NSLock()
    private var supportsCache: [String: Bool] = [:]
    private let lock = NSLock()
    private var prepared: Bool = false

    private init() {
        let dev = MTLCreateSystemDefaultDevice()
        var rawPipe: MTLComputePipelineState? = nil
        var sharpPipe: MTLComputePipelineState? = nil
        var histPipe: MTLComputePipelineState? = nil
        var orientPipe: MTLComputePipelineState? = nil
        if let dev = dev {
            do {
                let library = try dev.makeLibrary(source: Self.kernelSource, options: nil)
                if let fn = library.makeFunction(name: "rawDemosaic") {
                    rawPipe = try? dev.makeComputePipelineState(function: fn)
                }
                if let fn = library.makeFunction(name: "unsharp") {
                    sharpPipe = try? dev.makeComputePipelineState(function: fn)
                }
                if let fn = library.makeFunction(name: "histogram") {
                    histPipe = try? dev.makeComputePipelineState(function: fn)
                }
                if let fn = library.makeFunction(name: "orient") {
                    orientPipe = try? dev.makeComputePipelineState(function: fn)
                }
            } catch {
                FileHandle.standardError.write("GPURawRenderer Metal compile error: \(error)\n".data(using: .utf8)!)
            }
        }
        self.device = dev
        self.queue = dev?.makeCommandQueue()
        self.pipeline = rawPipe
        self.sharpenPipeline = sharpPipe
        self.histogramPipeline = histPipe
        self.orientPipeline = orientPipe
    }

    var isAvailable: Bool { device != nil && queue != nil && pipeline != nil && sharpenPipeline != nil }

    /// Classic 2×2 Bayer CFA detection (Canon/Nikon/DNG/Bayer Fuji etc. supported by
    /// the Metal kernel). X-Trans, Foveon or linear DNG return false and are routed to
    /// the CPU LibRaw / embedded-preview fallback. Cached per path.
    func supports(_ url: URL) -> Bool {
        guard let info = DecodeService.rawInspection(url), info.supportsGPU else { return false }
#if DEBUG || FRAMEPICK_INTERNAL_TESTING
        // Diagnostics-only: allow neutral GPU measurement of unprofiled Bayer brands.
        if TestHooks.env(.gpuNeutral) == "1" { return true }
#endif
        // Default: LibRaw GPU only where a verified profile exists (currently Sony).
        if CameraExposureProfile.usesAppleRAWDefault { return false }
        if CameraExposureProfile.isGPUBlocked(make: info.make, model: info.model) {
            CameraExposureProfile.noteUncalibratedOnce(make: info.make, model: info.model)
            return false
        }
        if CameraExposureProfile.gpuProfile(forMake: info.make, model: info.model) == nil {
            // Gate 6A-2: no trustworthy generic GPU exposure reference yet. Do NOT
            // ship a dark single-sample/neutral GPU tone for uncalibrated modern Bayer:
            // keep the embedded-JPEG preview quickly, then let the existing Apple RAW
            // path produce the high-quality final texture. Calibrated Sony/table models
            // continue on the GPU. (No UI/AppState change; this is existing routing.)
            CameraExposureProfile.noteUncalibratedOnce(make: info.make, model: info.model)
            return false
        }
        return true
    }

    private func cachedBayer(_ key: String) -> BayerCacheEntry? {
        bayerLock.lock(); defer { bayerLock.unlock() }
        guard let entry = bayerCache[key] else { return nil }
        if let i = bayerOrder.firstIndex(of: key) { bayerOrder.remove(at: i); bayerOrder.append(key) }
        return entry
    }

    private func storeBayer(_ key: String, _ entry: BayerCacheEntry) {
        bayerLock.lock(); defer { bayerLock.unlock() }
        bayerCache[key] = entry
        if let i = bayerOrder.firstIndex(of: key) { bayerOrder.remove(at: i) }
        bayerOrder.append(key)
        while bayerOrder.count > bayerCacheLimit {
            let victim = bayerOrder.removeFirst()
            bayerCache.removeValue(forKey: victim)
        }
    }

    /// Renders `url` with GPU RAW and returns the finished GPU texture directly.
    /// `maxPixel` nil = full visible resolution.
    /// `cacheBayer` is true for main/user-initiated renders: the unpacked Bayer texture
    /// is kept (2-entry LRU) so zoom preview and 100% full render reuse it without
    /// LibRaw open/unpack or another 100MB upload. Prefetch renders pass false.
    func renderTexture(_ url: URL, maxPixel: Int? = nil, cacheBayer: Bool = false,
                       exposureEV: Float = 0, usmEnabled: Bool = true, contrastGrade: Int = 0) -> GPURawTexture? {
        guard supports(url) else { return nil }
        guard let device = device, let queue = queue, let pipeline = pipeline else { return nil }
        let timingOn = TestHooks.env(.gpuTiming) == "1"
        let tStart = CFAbsoluteTimeGetCurrent()
        let rawW: Int, rawH: Int, imgW: Int, imgH: Int, leftInt: Int, topInt: Int
        let filtersRaw: UInt32, blackRaw: Float, whiteRaw: Float
        let flip: Int
        let preMulRaw: [Float], rgbCamRaw: [Float]
        let inTex: MTLTexture
        var unpackMilliseconds = 0

        if let hit = cachedBayer(url.path) {
            rawW = hit.rawW; rawH = hit.rawH; imgW = hit.imgW; imgH = hit.imgH
            leftInt = hit.left; topInt = hit.top; filtersRaw = hit.filters
            blackRaw = hit.black; whiteRaw = hit.white
            preMulRaw = hit.preMul; rgbCamRaw = hit.rgbCam; inTex = hit.texture
            flip = hit.flip
        } else {
            let t0 = CFAbsoluteTimeGetCurrent()
            var bayer = url.withUnsafeFileSystemRepresentation { path -> CBRawBayer in
                guard let path = path else { return CBRawBayer() }
                return cb_unpack_raw(path)
            }
            defer { cb_free_bayer(&bayer) }
            guard bayer.data != nil, bayer.rawWidth > 0, bayer.rawHeight > 0,
                  bayer.width > 0, bayer.height > 0 else { return nil }
            rawW = Int(bayer.rawWidth); rawH = Int(bayer.rawHeight)
            imgW = Int(bayer.width); imgH = Int(bayer.height)
            leftInt = Int(bayer.left); topInt = Int(bayer.top)
            filtersRaw = UInt32(bayer.filters); blackRaw = bayer.black; whiteRaw = bayer.white
            flip = Int(bayer.flip)
            preMulRaw = [bayer.preMul.0, bayer.preMul.1, bayer.preMul.2]
            var cam = [Float](repeating: 0, count: 9)
            let rgbPtr = UnsafeRawPointer(&bayer.rgbCam).assumingMemoryBound(to: Float.self)
            for i in 0..<9 { cam[i] = rgbPtr[i] }
            rgbCamRaw = cam
            // Upload the Bayer plane to a 16-bit unsigned R texture (aliases the
            // LibRaw allocation; no CPU copy into a Swift array).
            let inDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Uint, width: rawW, height: rawH, mipmapped: false)
            inDesc.usage = [.shaderRead]
            inDesc.storageMode = .shared
            guard let tex = device.makeTexture(descriptor: inDesc) else { return nil }
            tex.replace(
                region: MTLRegionMake2D(0, 0, rawW, rawH), mipmapLevel: 0,
                withBytes: UnsafeRawPointer(bayer.data), bytesPerRow: rawW * 2
            )
            inTex = tex
            unpackMilliseconds = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
            if cacheBayer {
                storeBayer(url.path, BayerCacheEntry(
                    texture: tex, rawW: rawW, rawH: rawH, imgW: imgW, imgH: imgH,
                    left: leftInt, top: topInt, filters: filtersRaw, black: blackRaw,
                    white: whiteRaw, preMul: preMulRaw, rgbCam: rgbCamRaw, flip: flip
                ))
            }
        }
        let tUnpack = CFAbsoluteTimeGetCurrent()
        let tUpload = tUnpack
        var outW = imgW
        var outH = imgH
        if let mp = maxPixel, max(imgW, imgH) > mp {
            let scale = Float(mp) / Float(max(imgW, imgH))
            outW = max(1, Int((Float(imgW) * scale).rounded()))
            outH = max(1, Int((Float(imgH) * scale).rounded()))
        }

        let outDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: outW, height: outH, mipmapped: false)
        outDesc.usage = [.shaderRead, .shaderWrite]
        outDesc.storageMode = .shared
        guard let outTex = device.makeTexture(descriptor: outDesc),
              let cb = queue.makeCommandBuffer(),
              let enc = cb.makeComputeCommandEncoder() else { return nil }

        enc.setComputePipelineState(pipeline)
        enc.setTexture(inTex, index: 0)
        enc.setTexture(outTex, index: 1)
        var rw = UInt32(rawW), rh = UInt32(rawH), ow = UInt32(outW), oh = UInt32(outH)
        var left = UInt32(max(0, leftInt)), top = UInt32(max(0, topInt))
        var filters = filtersRaw
        var stepX = Float(imgW) / Float(outW)
        var stepY = Float(imgH) / Float(outH)
        var black = blackRaw
        var invRange = 1.0 / max(1.0, whiteRaw - blackRaw)
        // Camera-WB (cam_mul, G=1) + LibRaw's per-file adjust_maximum + this fixed gain
        // matches the CPU RAW path (bright=2.1 baseline). Calibrated against
        // cb_decode_raw half AHD on A1/A7C II: mean error ≈1–3/255, RMSE ≈5.5/255.
        // Gate 4.5: decouple camera exposure from the Sony tone curve. Sony keeps
        // exact old values; uncalibrated Bayer uses neutral sRGB (LibRaw preMul/rgbCam,
        // black/white), never silently the Sony gain/S-curve.
        let inspect = DecodeService.rawInspection(url)
        let tone = CameraExposureProfile.gpuTone(forMake: inspect?.make ?? "", model: inspect?.model ?? "")
        var gain: Float = tone.gain
        var toneGain: Float = tone.toneGain
        var contrastK: Float = max(0.30, min(1.50, tone.contrastK + Float(contrastGrade) * 0.08))
        if tone.contrastK == 0 { contrastK = 0 }
        var tonePivot: Float = tone.tonePivot
        var saturation: Float = tone.saturation
        var exposureGain: Float = powf(2.0, exposureEV)
        var preMul = preMulRaw
        var rgbCam = rgbCamRaw
        enc.setBytes(&rw, length: 4, index: 0); enc.setBytes(&rh, length: 4, index: 1)
        enc.setBytes(&ow, length: 4, index: 2); enc.setBytes(&oh, length: 4, index: 3)
        enc.setBytes(&left, length: 4, index: 4); enc.setBytes(&top, length: 4, index: 5)
        enc.setBytes(&stepX, length: 4, index: 6); enc.setBytes(&stepY, length: 4, index: 7)
        enc.setBytes(&filters, length: 4, index: 8); enc.setBytes(&black, length: 4, index: 9)
        enc.setBytes(&invRange, length: 4, index: 10); enc.setBytes(&gain, length: 4, index: 11)
        enc.setBytes(&preMul, length: 12, index: 12); enc.setBytes(&rgbCam, length: 36, index: 13)
        enc.setBytes(&toneGain, length: 4, index: 14); enc.setBytes(&contrastK, length: 4, index: 15)
        enc.setBytes(&tonePivot, length: 4, index: 16); enc.setBytes(&saturation, length: 4, index: 17)
        enc.setBytes(&exposureGain, length: 4, index: 18)
        let tw = 16, th = 16
        enc.dispatchThreadgroups(
            MTLSize(width: (outW + tw - 1) / tw, height: (outH + th - 1) / th, depth: 1),
            threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1)
        )
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        if cb.status == .error { return nil }
        let tRawGPU = CFAbsoluteTimeGetCurrent()

        // Second Metal pass: light unsharp mask for display (FRV's Screen sharpening).
        // radius 1px cross blur (center + 4 neighbours, 5 taps instead of 3×3's 9),
        // amount 0.35 — same crispness with roughly half the memory traffic (full-size
        // sharpen measured ~52ms with 3×3 vs ~30ms with cross).
        var finalTex = outTex
        if usmEnabled, let sharpen = sharpenPipeline, let cb2 = queue.makeCommandBuffer(),
           let enc2 = cb2.makeComputeCommandEncoder(),
           let sharpTex = device.makeTexture(descriptor: outDesc) {
            var sharpenAmount: Float = 0.35
            enc2.setComputePipelineState(sharpen)
            enc2.setTexture(outTex, index: 0)
            enc2.setTexture(sharpTex, index: 1)
            enc2.setBytes(&sharpenAmount, length: 4, index: 0)
            enc2.setBytes(&ow, length: 4, index: 1); enc2.setBytes(&oh, length: 4, index: 2)
            enc2.dispatchThreadgroups(
                MTLSize(width: (outW + tw - 1) / tw, height: (outH + th - 1) / th, depth: 1),
                threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1)
            )
            enc2.endEncoding()
            cb2.commit()
            cb2.waitUntilCompleted()
            if cb2.status == .error { return nil }
            finalTex = sharpTex
        }
        // Apply camera orientation (portrait photos): LibRaw sizes.flip 3=180°,
        // 5=90° CCW, 6=90° CW. Baked into a new texture so zoom/pan/EXIF geometry
        // and the histogram all see the upright image.
        var finalW = outW, finalH = outH
        var orientedPixelSize = CGSize(width: imgW, height: imgH)
        if (flip == 3 || flip == 5 || flip == 6), let orient = orientPipeline,
           let cb3 = queue.makeCommandBuffer(), let enc3 = cb3.makeComputeCommandEncoder() {
            let swapped = flip == 5 || flip == 6
            finalW = swapped ? outH : outW
            finalH = swapped ? outW : outH
            if swapped { orientedPixelSize = CGSize(width: imgH, height: imgW) }
            let od = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: finalW, height: finalH, mipmapped: false)
            od.usage = [.shaderRead, .shaderWrite]; od.storageMode = .shared
            if let orientedTex = device.makeTexture(descriptor: od) {
                var mode: UInt32 = flip == 3 ? 2 : (flip == 5 ? 1 : 3)
                enc3.setComputePipelineState(orient)
                enc3.setTexture(finalTex, index: 0); enc3.setTexture(orientedTex, index: 1)
                enc3.setBytes(&mode, length: 4, index: 0)
                enc3.dispatchThreadgroups(
                    MTLSize(width: (finalW + tw - 1) / tw, height: (finalH + th - 1) / th, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1))
                enc3.endEncoding(); cb3.commit(); cb3.waitUntilCompleted()
                if cb3.status == .error { return nil }
                finalTex = orientedTex
            }
        }
        let tSharp = CFAbsoluteTimeGetCurrent()
        let tEnd = CFAbsoluteTimeGetCurrent()
        if timingOn {
            let parts = [
                "unpack+scan=\(Int((tUnpack - tStart) * 1000))ms",
                "upload=\(Int((tUpload - tUnpack) * 1000))ms",
                "demosaic=\(Int((tRawGPU - tUpload) * 1000))ms",
                "sharpen=\(Int((tSharp - tRawGPU) * 1000))ms",
                "readback=0ms",
                "cg=0ms",
                "total=\(Int((tEnd - tStart) * 1000))ms",
            ].joined(separator: " ")
            FileHandle.standardError.write("GPU_TIMING_TEX \(url.lastPathComponent) \(outW)x\(outH) \(parts)\n".data(using: .utf8)!)
        }
        let hist = makeHistogram(texture: finalTex, device: device, queue: queue)
        return GPURawTexture(texture: finalTex, width: finalW, height: finalH,
                             pixelSize: orientedPixelSize, histogram: hist)
    }

    func histogram(for texture: MTLTexture) -> HistogramData? {
        guard let device = device, let queue = queue else { return nil }
        return makeHistogram(texture: texture, device: device, queue: queue)
    }

    private func makeHistogram(texture: MTLTexture, device: MTLDevice, queue: MTLCommandQueue) -> HistogramData? {
        guard let pipe = histogramPipeline,
              let buffer = device.makeBuffer(length: 768 * MemoryLayout<UInt32>.stride, options: .storageModeShared),
              let cb = queue.makeCommandBuffer(), let enc = cb.makeComputeCommandEncoder() else { return nil }
        memset(buffer.contents(), 0, 768 * MemoryLayout<UInt32>.stride)
        let w = texture.width, h = texture.height
        guard w > 0, h > 0 else { return nil }
        let step = max(1, Int(sqrt(Double(w * h) / 120_000.0)))
        let sx = (w + step - 1) / step, sy = (h + step - 1) / step
        var ww = UInt32(w), hh = UInt32(h), ss = UInt32(step)
        enc.setComputePipelineState(pipe)
        enc.setTexture(texture, index: 0)
        enc.setBuffer(buffer, offset: 0, index: 0)
        enc.setBytes(&ww, length: 4, index: 1); enc.setBytes(&hh, length: 4, index: 2)
        enc.setBytes(&ss, length: 4, index: 3)
        let tw = 16, th = 16
        enc.dispatchThreadgroups(
            MTLSize(width: (sx + tw - 1) / tw, height: (sy + th - 1) / th, depth: 1),
            threadsPerThreadgroup: MTLSize(width: tw, height: th, depth: 1)
        )
        enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        if cb.status == .error { return nil }
        let ptr = buffer.contents().bindMemory(to: UInt32.self, capacity: 768)
        let r = Array(UnsafeBufferPointer(start: ptr, count: 256))
        let g = Array(UnsafeBufferPointer(start: ptr + 256, count: 256))
        let b = Array(UnsafeBufferPointer(start: ptr + 512, count: 256))
        return HistogramData(r: r, g: g, b: b)
    }

    /// Compatibility path: render to GPU texture, then read back to a CGImage. Used
    /// only by CPU/fallback callers and the RAW-OFF embedded JPEG mode (which doesn't
    /// use this renderer at all). The primary FRV-like path uses renderTexture().
    func render(_ url: URL, maxPixel: Int? = nil) -> GPURawOutput? {
        guard let gpu = renderTexture(url, maxPixel: maxPixel) else { return nil }
        let outW = gpu.width, outH = gpu.height
        let timingOn = TestHooks.env(.gpuTiming) == "1"
        let t0 = CFAbsoluteTimeGetCurrent()
        var data = Data(count: outW * outH * 4)
        data.withUnsafeMutableBytes { p in
            guard let base = p.baseAddress else { return }
            gpu.texture.getBytes(base, bytesPerRow: outW * 4,
                                 from: MTLRegionMake2D(0, 0, outW, outH), mipmapLevel: 0)
        }
        let tRead = CFAbsoluteTimeGetCurrent()
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
        let image = CGImage(
            width: outW, height: outH, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: outW * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: info, provider: provider, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent
        )
        guard let image = image else { return nil }
        if timingOn {
            let tEnd = CFAbsoluteTimeGetCurrent()
            FileHandle.standardError.write(
                "GPU_TIMING_READBACK \(url.lastPathComponent) \(outW)x\(outH) readback=\(Int((tRead - t0) * 1000))ms total=\(Int((tEnd - t0) * 1000))ms\n".data(using: .utf8)!)
        }
        return GPURawOutput(image: image, pixelSize: gpu.pixelSize)
    }

    private static let kernelSource = """
    #include <metal_stdlib>
    using namespace metal;
    inline uint cfa(uint filters, uint row, uint col) {
        uint shift = (((row << 1) & 14) | (col & 1)) << 1;
        return (filters >> shift) & 3;
    }
    inline float rv(texture2d<uint, access::read> b, int x, int y, uint rw, uint rh) {
        x = clamp(x, 0, int(rw) - 1);
        y = clamp(y, 0, int(rh) - 1);
        return float(b.read(uint2(uint(x), uint(y))).r);
    }
    kernel void rawDemosaic(texture2d<uint, access::read> bayer [[texture(0)]],
                           texture2d<float, access::write> out [[texture(1)]],
                           constant uint &raw_w [[buffer(0)]], constant uint &raw_h [[buffer(1)]],
                           constant uint &out_w [[buffer(2)]], constant uint &out_h [[buffer(3)]],
                           constant uint &left [[buffer(4)]], constant uint &top [[buffer(5)]],
                           constant float &stepX [[buffer(6)]], constant float &stepY [[buffer(7)]],
                           constant uint &filters [[buffer(8)]], constant float &black [[buffer(9)]],
                           constant float &invRange [[buffer(10)]], constant float &gain [[buffer(11)]],
                           constant float *pre_mul [[buffer(12)]], constant float *rgb_cam [[buffer(13)]],
                           constant float &toneGain [[buffer(14)]], constant float &contrastK [[buffer(15)]],
                           constant float &tonePivot [[buffer(16)]], constant float &saturation [[buffer(17)]],
                           constant float &exposureGain [[buffer(18)]],
                           uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= out_w || gid.y >= out_h) return;
        int ix = int(left) + int(round(float(gid.x) * stepX));
        int iy = int(top) + int(round(float(gid.y) * stepY));
        float v = rv(bayer, ix, iy, raw_w, raw_h);
        uint c = cfa(filters, uint(iy), uint(ix));
        float R = 0.0, G = 0.0, B = 0.0;
        float g4 = (rv(bayer, ix-1, iy, raw_w, raw_h) + rv(bayer, ix+1, iy, raw_w, raw_h)
                  + rv(bayer, ix, iy-1, raw_w, raw_h) + rv(bayer, ix, iy+1, raw_w, raw_h)) * 0.25;
        float diag = (rv(bayer, ix-1, iy-1, raw_w, raw_h) + rv(bayer, ix+1, iy-1, raw_w, raw_h)
                    + rv(bayer, ix-1, iy+1, raw_w, raw_h) + rv(bayer, ix+1, iy+1, raw_w, raw_h)) * 0.25;
        if (c == 0) { R = v; G = g4; B = diag; }
        else if (c == 2) { B = v; G = g4; R = diag; }
        else {
            G = v;
            int lx = ix > 0 ? ix - 1 : ix + 1;
            uint cSide = cfa(filters, uint(iy), uint(lx));
            if (cSide == 0 || cSide == 2) {
                float h = (rv(bayer, ix-1, iy, raw_w, raw_h) + rv(bayer, ix+1, iy, raw_w, raw_h)) * 0.5;
                float ve = (rv(bayer, ix, iy-1, raw_w, raw_h) + rv(bayer, ix, iy+1, raw_w, raw_h)) * 0.5;
                if (cSide == 0) { R = h; B = ve; } else { B = h; R = ve; }
            }
        }
        R = max(R - black, 0.0) * invRange * pre_mul[0];
        G = max(G - black, 0.0) * invRange * pre_mul[1];
        B = max(B - black, 0.0) * invRange * pre_mul[2];
        float sr = rgb_cam[0]*R + rgb_cam[1]*G + rgb_cam[2]*B;
        float sg = rgb_cam[3]*R + rgb_cam[4]*G + rgb_cam[5]*B;
        float sb = rgb_cam[6]*R + rgb_cam[7]*G + rgb_cam[8]*B;
        float3 lin = max(float3(sr, sg, sb) * gain * exposureGain, 0.0);
        float3 clamped = min(lin, 1.0);
        float3 s = select(clamped * 12.92, 1.055 * pow(clamped, float3(1.0/2.4)) - 0.055, clamped > 0.0031308);
        // FRV-like display tone: S-curve contrast + hidden-exposure lift + slight saturation.
        float3 tone = min(s * toneGain, 1.0);
        tone = clamp(tone + contrastK * tone * (1.0 - tone) * (tone - tonePivot), 0.0, 1.0);
        float luma = dot(tone, float3(0.2126, 0.7152, 0.0722));
        tone = clamp(mix(float3(luma), tone, saturation), 0.0, 1.0);
        out.write(float4(tone, 1.0), gid);
    }
    inline float3 rgbAt(texture2d<float, access::read> src, int x, int y, uint w, uint h) {
        x = clamp(x, 0, int(w) - 1);
        y = clamp(y, 0, int(h) - 1);
        return src.read(uint2(uint(x), uint(y))).rgb;
    }
    kernel void unsharp(texture2d<float, access::read> src [[texture(0)]],
                        texture2d<float, access::write> dst [[texture(1)]],
                        constant float &amount [[buffer(0)]],
                        constant uint &w [[buffer(1)]], constant uint &h [[buffer(2)]],
                        uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= w || gid.y >= h) return;
        int x = int(gid.x), y = int(gid.y);
        float3 c = rgbAt(src, x, y, w, h);
        float3 n = rgbAt(src, x-1, y, w, h) + rgbAt(src, x+1, y, w, h)
                 + rgbAt(src, x, y-1, w, h) + rgbAt(src, x, y+1, w, h);
        float3 blur = (c * 4.0 + n) / 8.0;
        float3 outc = clamp(c + amount * (c - blur), 0.0, 1.0);
        dst.write(float4(outc, 1.0), gid);
    }
    kernel void histogram(texture2d<float, access::read> src [[texture(0)]],
                          device atomic_uint *hist [[buffer(0)]],
                          constant uint &w [[buffer(1)]], constant uint &h [[buffer(2)]],
                          constant uint &stride [[buffer(3)]],
                          uint2 gid [[thread_position_in_grid]]) {
        uint x = gid.x * stride, y = gid.y * stride;
        if (x >= w || y >= h) return;
        float3 c = clamp(src.read(uint2(x, y)).rgb, 0.0, 1.0);
        uint r = uint(c.r * 255.0 + 0.5);
        uint g = uint(c.g * 255.0 + 0.5);
        uint b = uint(c.b * 255.0 + 0.5);
        atomic_fetch_add_explicit(&hist[r], 1, memory_order_relaxed);
        atomic_fetch_add_explicit(&hist[256 + g], 1, memory_order_relaxed);
        atomic_fetch_add_explicit(&hist[512 + b], 1, memory_order_relaxed);
    }
    kernel void orient(texture2d<float, access::read> src [[texture(0)]],
                       texture2d<float, access::write> dst [[texture(1)]],
                       constant uint &mode [[buffer(0)]],
                       uint2 gid [[thread_position_in_grid]]) {
        uint w = src.get_width(), h = src.get_height();
        uint2 p = uint2(0);
        if (mode == 1) { p = uint2(w - 1 - gid.y, gid.x); }          // 90° CCW
        else if (mode == 2) { p = uint2(w - 1 - gid.x, h - 1 - gid.y); } // 180°
        else { p = uint2(gid.y, h - 1 - gid.x); }                   // 90° CW
        dst.write(src.read(p), gid);
    }
    """
}
