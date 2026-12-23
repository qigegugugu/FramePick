import Foundation
import ImageIO
import CoreGraphics
import CoreImage
import Metal
import CLibRaw

/// Lock-protected selection epoch shared synchronously with detached GPU tasks.
/// Lets queued/stale jobs (especially slow Apple RAW renders) skip before doing work.
final class DecodeEpoch: @unchecked Sendable {
    static let shared = DecodeEpoch()
    private let lock = NSLock()
    private var value = 0
    @discardableResult func bump() -> Int {
        lock.lock(); value += 1; let v = value; lock.unlock(); return v
    }
    func isCurrent(_ epoch: Int) -> Bool {
        lock.lock(); let v = value; lock.unlock(); return v == epoch
    }
    func current() -> Int {
        lock.lock(); let v = value; lock.unlock(); return v
    }
}

/// Two display sizes for one photo:
///  - full: the whole embedded JPEG (used at 100% or any manual zoom)
///  - fit : a screen-sized (~3072 px) copy used while fit-to-window is active.
/// Handing Core Animation a 3072px image instead of a 50MP one removes the
/// ~60 ms main-thread stall observed when swapping the layer contents.
struct PreviewBundle {
    let full: CGImage
    let fit: CGImage
}

/// Fit-view-only preview used for fast culling: the embedded JPEG is decoded once
/// straight to ~2048px (≈45–55ms for A1) instead of also decoding a 50MP full JPEG
/// (≈80–90ms + 199MB) that the fit view cannot even display.
/// P2-1: single-flight gate for Apple RAW full-resolution decodes (96MP = ~384MB RGBA).
actor AppleFullDecodeGate {
    static let shared = AppleFullDecodeGate()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func acquire() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func release() {
        if waiters.isEmpty { busy = false }
        else { waiters.removeFirst().resume() }
    }
}

struct FastFitPreview {
    let image: CGImage
    let pixelSize: CGSize
}

struct ExtractedPreview {
    let data: Data
    let pixelSize: CGSize
    let flip: Int
}

struct RawInspection {
    let ok: Bool
    let supportsGPU: Bool
    let flip: Int
    let width: Int
    let height: Int
    let hasPreview: Bool
    let previewWidth: Int
    let previewHeight: Int
    let previewFormat: Int
    let previewBytes: Int
    let make: String
    let model: String
    let errorCode: Int
    let error: String
}

/// Decodes Sony ARW embedded JPEG previews via LibRaw and ordinary JPEGs via ImageIO.
/// Owns a strict-LRU cache sized from physical memory and de-duplicates in-flight work.
actor DecodeService {
    private static let inspectionLock = NSLock()
    private static var inspectionCache: [String: RawInspection] = [:]
    private static let rawOrientationContext = CIContext(options: [.cacheIntermediates: false])

    private nonisolated static func fileCacheKey(_ url: URL) -> String {
        let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let mtime = v?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let size = v?.fileSize ?? 0
        return "\(url.path)|\(Int64(mtime * 1000))|\(size)"
    }

    private nonisolated static func rawInspectionUncached(_ url: URL) -> RawInspection? {
        var info = CBRawInspectInfo()
        url.withUnsafeFileSystemRepresentation { p in
            if let p = p { info = cb_inspect_raw(p) }
        }
        return RawInspection(ok: info.ok != 0, supportsGPU: info.supportsGPU != 0,
                             flip: Int(info.flip), width: Int(info.width), height: Int(info.height),
                             hasPreview: info.hasPreview != 0, previewWidth: Int(info.previewWidth),
                             previewHeight: Int(info.previewHeight), previewFormat: Int(info.previewFormat),
                             previewBytes: Int(info.previewBytes),
                             make: { var copy = info.make; return withUnsafePointer(to: &copy) { $0.withMemoryRebound(to: CChar.self, capacity: 64) { String(cString: $0) } } }(),
                             model: { var copy = info.model; return withUnsafePointer(to: &copy) { $0.withMemoryRebound(to: CChar.self, capacity: 64) { String(cString: $0) } } }(),
                             errorCode: Int(info.errorCode),
                             error: { () -> String in
                                 var copy = info.error
                                 return withUnsafePointer(to: &copy) { $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) } }
                             }())
    }

    /// Lightweight cached inspection for GPU support/flip. The C LibRaw call is
    /// executed on a worker when called from MainActor; it does NOT unpack the
    /// thumbnail (preview extraction is on-demand via extractPreview).
    static func rawInspection(_ url: URL) -> RawInspection? {
        let key = fileCacheKey(url)
        inspectionLock.lock()
        if let hit = inspectionCache[key] { inspectionLock.unlock(); return hit }
        inspectionLock.unlock()
        func compute() -> RawInspection? {
            guard let value = rawInspectionUncached(url) else { return nil }
            inspectionLock.lock(); inspectionCache[key] = value; inspectionLock.unlock()
            return value
        }
        if Thread.isMainThread {
            let sem = DispatchSemaphore(value: 0)
            var result: RawInspection?
            Task.detached(priority: .userInitiated) { result = compute(); sem.signal() }
            sem.wait()
            return result
        }
        return compute()
    }

    /// Camera orientation from LibRaw's `sizes.flip` (0 none, 3 180°, 5 90° CCW,
    /// 6 90° CW). This metadata helper does not run its own LibRaw open anymore.
    nonisolated static func rawFlip(for url: URL) -> Int {
        rawInspection(url)?.flip ?? 0
    }

    /// Rotate embedded previews/thumbnails to match camera orientation. LibRaw's
    /// embedded JPEG often loses its EXIF orientation, so ImageIO's thumbnail
    /// transform alone is not enough for portrait RAW files.
    nonisolated static func rotateCGImage(_ image: CGImage, flip: Int) -> CGImage? {
        let orientation: CGImagePropertyOrientation
        switch flip {
        case 3: orientation = .down
        case 5: orientation = .left
        case 6: orientation = .right
        default: return image
        }
        let ci = CIImage(cgImage: image).oriented(orientation)
        return rawOrientationContext.createCGImage(ci, from: ci.extent)
    }

    private let cacheBudgetBytes: Int
    private let rawHalfBudgetBytes: Int
    private let cacheCountLimit = 6
    private let rawHalfCountLimit = 14
    private let fitPreviewBudgetBytes: Int
    private let fitPreviewCountLimit = 64
    private let zoomPreviewBudgetBytes: Int
    private let zoomPreviewCountLimit = 48
    private let gpuRawBudgetBytes: Int
    // fit texture 2048×1368 ≈ 11MB: 96 entries fit the whole 63-photo A1 folder in the
    // 2GB GPU RAW budget, so revisiting any viewed photo is an instant cache hit.
    private let gpuRawCountLimit = 96
    private let gpuTexConcurrency: Int
    private var cache: [String: PreviewBundle] = [:]
    private var lru: [String] = []          // oldest first
    private var cacheBytes: Int = 0
    private var inFlight: [URL: Task<PreviewBundle?, Never>] = [:]
    private var rawHalfCache: [String: CGImage] = [:]
    private var rawHalfLRU: [String] = []
    private var rawHalfBytes: Int = 0
    private var rawHalfInFlight: [URL: Task<CGImage?, Never>] = [:]
    private var fitPreviewCache: [String: FastFitPreview] = [:]
    private var fitPreviewLRU: [String] = []
    private var fitPreviewBytes: Int = 0
    private var fitPreviewInFlight: [URL: Task<FastFitPreview?, Never>] = [:]
    private var zoomPreviewCache: [String: FastFitPreview] = [:]
    private var zoomPreviewLRU: [String] = []
    private var zoomPreviewBytes: Int = 0
    private var zoomPreviewInFlight: [URL: Task<FastFitPreview?, Never>] = [:]
    private var gpuRawCache: [String: FastFitPreview] = [:]
    private var gpuRawLRU: [String] = []
    private var gpuRawBytes: Int = 0
    private var gpuRawInFlight: [String: Task<FastFitPreview?, Never>] = [:]
    private var gpuTexCache: [String: GPURawTexture] = [:]
    private var gpuTexLRU: [String] = []
    private var gpuTexBytes: Int = 0
    private var gpuTexInFlight: [String: Task<GPURawTexture?, Never>] = [:]
    private var gpuTexActive = 0
    private var gpuTexHighWaiters: [CheckedContinuation<Void, Never>] = []
    private var gpuTexLowWaiters: [CheckedContinuation<Void, Never>] = []

    init() {
        let physical = Int(ProcessInfo.processInfo.physicalMemory)
        // 16 GB Mac -> 1.6 GB; clamp to 1 GB ... 2.5 GB. Each A1 bundle is ~224 MB
        // (full ~199 MB + fit ~25 MB), so about 6–7 A1 previews fit.
        cacheBudgetBytes = min(max(physical / 10, 1024 * 1024 * 1024), 2560 * 1024 * 1024)
        // Half-size RAW renders: A1 4330×2892 RGBA = 50 MB each. 16 GB → 1 GB/14 images.
        rawHalfBudgetBytes = min(max(physical / 16, 512 * 1024 * 1024), 1536 * 1024 * 1024)
        fitPreviewBudgetBytes = min(max(physical / 16, 512 * 1024 * 1024), 1536 * 1024 * 1024)
        zoomPreviewBudgetBytes = min(max(physical / 16, 512 * 1024 * 1024), 1536 * 1024 * 1024)
        var rawBudget = min(max(physical / 8, 1024 * 1024 * 1024), 2048 * 1024 * 1024)
        if let rec = MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize, rec > 0 {
            rawBudget = min(rawBudget, max(256 * 1024 * 1024, Int(rec / 4)))
        }
        gpuRawBudgetBytes = rawBudget
        let envWorkers = TestHooks.env(.gpuWorkers).flatMap { Int($0) } ?? 3
        gpuTexConcurrency = max(1, min(6, envWorkers))
    }

    private func cached(_ url: URL) -> PreviewBundle? {
        let key = url.path
        guard let bundle = cache[key] else { return nil }
        if let i = lru.firstIndex(of: key) {
            lru.remove(at: i)
            lru.append(key)
        }
        return bundle
    }

    private func store(_ url: URL, _ bundle: PreviewBundle) {
        let key = url.path
        let cost = (bundle.full.width * bundle.full.height + bundle.fit.width * bundle.fit.height) * 4
        if cache[key] == nil {
            cache[key] = bundle
            cacheBytes += cost
        }
        if let i = lru.firstIndex(of: key) {
            lru.remove(at: i)
        }
        lru.append(key)

        // Strict LRU eviction under both the byte budget and the item cap.
        while lru.count > cacheCountLimit || (cacheBytes > cacheBudgetBytes && lru.count > 1) {
            let victim = lru.removeFirst()
            if let old = cache.removeValue(forKey: victim) {
                cacheBytes -= (old.full.width * old.full.height + old.fit.width * old.fit.height) * 4
            }
        }
    }

    /// Returns the preview bundle for `url`, decoding once and caching it.
    /// Concurrent callers for the same URL share a single detached decode.
    func images(for url: URL, priority: TaskPriority = .userInitiated) async -> PreviewBundle? {
        if let hit = cached(url) {
            trace("cache \(url.lastPathComponent)")
            return hit
        }
        if let existing = inFlight[url] {
            trace("join \(url.lastPathComponent)")
            return await existing.value
        }
        trace("decode \(url.lastPathComponent)")

        let task = Task.detached(priority: priority) {
            await DecodeService.makeBundle(url)
        }
        inFlight[url] = task
        let bundle = await task.value
        inFlight[url] = nil
        trace("decoded \(url.lastPathComponent)")
        if let bundle {
            store(url, bundle)
        }
        return bundle
    }

    func clearCache() {
        cache.removeAll()
        lru.removeAll()
        cacheBytes = 0
        rawHalfCache.removeAll()
        rawHalfLRU.removeAll()
        rawHalfBytes = 0
        fitPreviewCache.removeAll()
        fitPreviewLRU.removeAll()
        fitPreviewBytes = 0
        zoomPreviewCache.removeAll()
        zoomPreviewLRU.removeAll()
        zoomPreviewBytes = 0
        gpuRawCache.removeAll()
        gpuRawLRU.removeAll()
        gpuRawBytes = 0
        gpuTexCache.removeAll()
        gpuTexLRU.removeAll()
        gpuTexBytes = 0
    }

    // MARK: - Metal GPU RAW (unpack in LibRaw, demosaic + colour on Apple GPU)

    private func cachedGpuRaw(_ key: String) -> FastFitPreview? {
        guard let value = gpuRawCache[key] else { return nil }
        if let i = gpuRawLRU.firstIndex(of: key) {
            gpuRawLRU.remove(at: i)
            gpuRawLRU.append(key)
        }
        return value
    }

    private func storeGpuRaw(_ key: String, _ value: FastFitPreview) {
        if gpuRawCache[key] == nil {
            gpuRawCache[key] = value
            gpuRawBytes += value.image.width * value.image.height * 4
        }
        if let i = gpuRawLRU.firstIndex(of: key) { gpuRawLRU.remove(at: i) }
        gpuRawLRU.append(key)
        while gpuRawLRU.count > gpuRawCountLimit
            || (gpuRawBytes > gpuRawBudgetBytes && gpuRawLRU.count > 1) {
            let victim = gpuRawLRU.removeFirst()
            if let old = gpuRawCache.removeValue(forKey: victim) {
                gpuRawBytes -= old.image.width * old.image.height * 4
            }
        }
    }

    private func gpuRaw(for url: URL, maxPixel: Int?, priority: TaskPriority) async -> FastFitPreview? {
        let info = DecodeService.rawInspection(url)
        let key = RawCacheKey.make(url: url, info: info, maxPixel: maxPixel, colorSpace: "sRGB",
                                   exposureEV: 0, usmEnabled: true, contrastGrade: 0)
        if let hit = cachedGpuRaw(key) { return hit }
        if let existing = gpuRawInFlight[key] { return await existing.value }
        guard GPURawRenderer.shared.supports(url) else { return nil }
        let task = Task.detached(priority: priority) { () -> FastFitPreview? in
            guard let out = GPURawRenderer.shared.render(url, maxPixel: maxPixel) else { return nil }
            return FastFitPreview(image: out.image, pixelSize: out.pixelSize)
        }
        gpuRawInFlight[key] = task
        let started = CFAbsoluteTimeGetCurrent()
        let value = await task.value
        let ms = (CFAbsoluteTimeGetCurrent() - started) * 1000
        self.trace("gpuRaw \(maxPixel.map(String.init) ?? "full") \(url.lastPathComponent) \(Int(ms))ms")
        gpuRawInFlight[key] = nil
        if let value = value { storeGpuRaw(key, value) }
        return value
    }

    /// RAW colour directly from the GPU: fit view (2048px), zoomed culling (2560px),
    /// and full visible resolution. Returns nil for non-Bayer / unsupported files so
    /// callers can fall back to the embedded-JPEG or CPU RAW paths.
    func gpuRawFit(for url: URL, priority: TaskPriority = .utility) async -> FastFitPreview? {
        // Viewport-sized GPU RAW (A1: 2048×1366). A 1280×800 window's fit photo is
        // ~2012×1344 Retina pixels, so 2048 is sharp enough while cutting GPU readback
        // from 50MB to 11MB; measured internal-SSD GPU RAW culling: 28.9 fps at 2048
        // vs 19.9 fps at 4320. Full-resolution RAW is still used for 100%.
        let override = TestHooks.env(.gpuFitPixel).flatMap { Int($0) }
        return await gpuRaw(for: url, maxPixel: override ?? 2048, priority: priority)
    }

    func gpuRawZoom(for url: URL, priority: TaskPriority = .utility) async -> FastFitPreview? {
        await gpuRaw(for: url, maxPixel: 2560, priority: priority)
    }

    func gpuRawFull(for url: URL, priority: TaskPriority = .utility) async -> FastFitPreview? {
        await gpuRaw(for: url, maxPixel: nil, priority: priority)
    }

    // MARK: - GPU RAW textures for direct Metal display (no readback, no CGImage)

    private func cachedGpuTex(_ key: String) -> GPURawTexture? {
        guard let value = gpuTexCache[key] else { return nil }
        if let i = gpuTexLRU.firstIndex(of: key) {
            gpuTexLRU.remove(at: i); gpuTexLRU.append(key)
        }
        return value
    }

    private func storeGpuTex(_ key: String, _ value: GPURawTexture) {
        if gpuTexCache[key] == nil {
            gpuTexCache[key] = value
            gpuTexBytes += value.byteSize
        }
        if let i = gpuTexLRU.firstIndex(of: key) { gpuTexLRU.remove(at: i) }
        gpuTexLRU.append(key)
        while gpuTexLRU.count > gpuRawCountLimit
            || (gpuTexBytes > gpuRawBudgetBytes && gpuTexLRU.count > 1) {
            let victim = gpuTexLRU.removeFirst()
            if let old = gpuTexCache.removeValue(forKey: victim) { gpuTexBytes -= old.byteSize }
        }
    }

    func gpuRawTexture(for url: URL, maxPixel: Int?, priority: TaskPriority = .utility,
                       exposureEV: Float = 0, usmEnabled: Bool = true, contrastGrade: Int = 0,
                       epoch: Int? = nil) async -> GPURawTexture? {
        // v0.39 audit: key deliberately excludes pixelSize/output extent. fit 2048,
        // zoom 2560 and full (nil) are distinct buckets; a 1–5px display-metadata
        // rounding difference never changes this key, so cache hits are unaffected.
        let info = DecodeService.rawInspection(url)
        let key = RawCacheKey.make(url: url, info: info, maxPixel: maxPixel, colorSpace: "sRGB",
                                   exposureEV: exposureEV, usmEnabled: usmEnabled, contrastGrade: contrastGrade)
        if let hit = cachedGpuTex(key) {
            let timingOn = TestHooks.env(.gpuTiming) == "1"
                || ProcessInfo.processInfo.environment["FRAMEPICK_TIMING"] == "1"
            if timingOn {
                FileHandle.standardError.write("TIMING gpuCacheHit \(url.lastPathComponent) maxPixel=\(maxPixel.map(String.init) ?? "full")\n".data(using: .utf8)!)
            }
            return hit
        }
        let flightKey = epoch.map { "\(key)#\($0)" } ?? key
        if let existing = gpuTexInFlight[flightKey] { return await existing.value }
        let started = CFAbsoluteTimeGetCurrent()
        let task = Task.detached(priority: priority) { [weak self] () -> GPURawTexture? in
            guard let self = self else { return nil }
            // A real concurrency gate: detached tasks survive AppState prefetch
            // cancellation, so without this every hold frame spawned up to 8 more
            // unpack/GPU jobs (dozens in flight → disk thrash + hundreds of MB raw).
            let isMainPriority = priority.rawValue >= TaskPriority.userInitiated.rawValue
            await self.acquireGpuSlot(high: isMainPriority)
            if let hit = await self.cachedGpuTex(key) {
                await self.releaseGpuSlot()
                return hit
            }
            if let epoch = epoch, !DecodeEpoch.shared.isCurrent(epoch) {
                await self.releaseGpuSlot()
                return nil
            }
            let usesGPU = GPURawRenderer.shared.supports(url)
            // P2-1: at most one Apple RAW full decode at a time (96MP full is ~384MB
            // RGBA intermediate); zoom/fit still use the normal bounded gpu slot.
            let isAppleFull = !usesGPU && maxPixel == nil
            if isAppleFull {
                await AppleFullDecodeGate.shared.acquire()
                // A queued full request may have become stale while waiting; drop it
                // before doing the expensive CIRAWFilter render, then release the gate.
                if let epoch = epoch, !DecodeEpoch.shared.isCurrent(epoch) {
                    await AppleFullDecodeGate.shared.release()
                    await self.releaseGpuSlot()
                    return nil
                }
            }
            let value: GPURawTexture?
            if usesGPU {
                value = GPURawRenderer.shared.renderTexture(url, maxPixel: maxPixel, cacheBayer: isMainPriority,
                                                             exposureEV: exposureEV, usmEnabled: usmEnabled, contrastGrade: contrastGrade)
            } else {
                value = AppleRawRenderer.shared.renderTexture(url, maxPixel: maxPixel, exposureEV: exposureEV,
                                                              usmEnabled: usmEnabled, contrastGrade: contrastGrade)
            }
            if isAppleFull { await AppleFullDecodeGate.shared.release() }
            if let epoch = epoch, !DecodeEpoch.shared.isCurrent(epoch) {
                await self.releaseGpuSlot()
                return nil
            }
            await self.finishGpuTex(key, value: value, started: started, maxPixel: maxPixel, url: url)
            return value
        }
        gpuTexInFlight[flightKey] = task
        let value = await task.value
        gpuTexInFlight[flightKey] = nil
        return value
    }

    private func acquireGpuSlot(high: Bool) async {
        if gpuTexActive < gpuTexConcurrency {
            gpuTexActive += 1
            return
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            if high { gpuTexHighWaiters.append(cont) } else { gpuTexLowWaiters.append(cont) }
        }
    }

    private func releaseGpuSlot() {
        gpuTexActive -= 1
        if !gpuTexHighWaiters.isEmpty {
            let cont = gpuTexHighWaiters.removeFirst()
            gpuTexActive += 1
            cont.resume()
        } else if !gpuTexLowWaiters.isEmpty {
            let cont = gpuTexLowWaiters.removeFirst()
            gpuTexActive += 1
            cont.resume()
        }
    }

    private func finishGpuTex(_ key: String, value: GPURawTexture?, started: Double, maxPixel: Int?, url: URL) {
        releaseGpuSlot()
        let ms = (CFAbsoluteTimeGetCurrent() - started) * 1000
        trace("gpuTex \(maxPixel.map(String.init) ?? "full") \(url.lastPathComponent) \(Int(ms))ms")
        if let value = value { storeGpuTex(key, value) }
    }

    /// Synchronous cache probe used by non-Bayer preview-first scheduling: if the
    /// final Apple texture is already cached, settle almost immediately instead of
    /// waiting the normal 260ms dwell. Returns false for uncached/other parameter keys.
    func hasCachedFitTexture(for url: URL, exposureEV: Float, usmEnabled: Bool, contrastGrade: Int) -> Bool {
        let override = TestHooks.env(.gpuFitPixel).flatMap { Int($0) }
        let mp = override ?? 2048
        let info = DecodeService.rawInspection(url)
        let key = RawCacheKey.make(url: url, info: info, maxPixel: mp, colorSpace: "sRGB",
                                   exposureEV: exposureEV, usmEnabled: usmEnabled, contrastGrade: contrastGrade)
        return gpuTexCache[key] != nil
    }

    func gpuTextureFit(for url: URL, priority: TaskPriority = .utility,
                       exposureEV: Float = 0, usmEnabled: Bool = true, contrastGrade: Int = 0,
                       epoch: Int? = nil) async -> GPURawTexture? {
        let override = TestHooks.env(.gpuFitPixel).flatMap { Int($0) }
        return await gpuRawTexture(for: url, maxPixel: override ?? 2048, priority: priority,
                                   exposureEV: exposureEV, usmEnabled: usmEnabled, contrastGrade: contrastGrade, epoch: epoch)
    }

    func gpuTextureZoom(for url: URL, priority: TaskPriority = .utility,
                        exposureEV: Float = 0, usmEnabled: Bool = true, contrastGrade: Int = 0,
                        epoch: Int? = nil) async -> GPURawTexture? {
        await gpuRawTexture(for: url, maxPixel: 2560, priority: priority, exposureEV: exposureEV, usmEnabled: usmEnabled, contrastGrade: contrastGrade, epoch: epoch)
    }

    func gpuTextureFull(for url: URL, priority: TaskPriority = .utility,
                        exposureEV: Float = 0, usmEnabled: Bool = true, contrastGrade: Int = 0,
                        epoch: Int? = nil) async -> GPURawTexture? {
        await gpuRawTexture(for: url, maxPixel: nil, priority: priority, exposureEV: exposureEV, usmEnabled: usmEnabled, contrastGrade: contrastGrade, epoch: epoch)
    }

    // MARK: - Zoomed culling preview (full embedded JPEG, not RAW)

    private func cachedZoomPreview(_ key: String) -> FastFitPreview? {
        guard let image = zoomPreviewCache[key] else { return nil }
        if let i = zoomPreviewLRU.firstIndex(of: key) {
            zoomPreviewLRU.remove(at: i)
            zoomPreviewLRU.append(key)
        }
        return image
    }

    private func storeZoomPreview(_ key: String, _ image: FastFitPreview) {
        if zoomPreviewCache[key] == nil {
            zoomPreviewCache[key] = image
            zoomPreviewBytes += image.image.width * image.image.height * 4
        }
        if let i = zoomPreviewLRU.firstIndex(of: key) { zoomPreviewLRU.remove(at: i) }
        zoomPreviewLRU.append(key)
        while zoomPreviewLRU.count > zoomPreviewCountLimit
            || (zoomPreviewBytes > zoomPreviewBudgetBytes && zoomPreviewLRU.count > 1) {
            let victim = zoomPreviewLRU.removeFirst()
            if let old = zoomPreviewCache.removeValue(forKey: victim) {
                zoomPreviewBytes -= old.image.width * old.image.height * 4
            }
        }
    }

    /// Zoomed culling preview: the embedded JPEG scaled directly to ~2560px. The full
    /// 50MP (199MB RGBA) JPEG made Core Animation uploads cost ~60ms per frame on A1
    /// (zoomed culling dropped to ~10fps even though decode was ready); a 2560px frame
    /// is ~17MB and keeps zoomed culling near 30fps, while the settled frame is replaced
    /// by full RAW. `pixelSize` still reports the true 8640×5760 / 7008×4672 geometry.
    func zoomPreview(for url: URL, priority: TaskPriority = .utility) async -> FastFitPreview? {
        let key = url.path
        if let hit = cachedZoomPreview(key) { return hit }
        if let existing = zoomPreviewInFlight[url] { return await existing.value }
        let task = Task.detached(priority: priority) {
            DecodeService.decodeFastFit(url, maxPixel: 2560)
        }
        zoomPreviewInFlight[url] = task
        let image = await task.value
        zoomPreviewInFlight[url] = nil
        if let image { storeZoomPreview(key, image) }
        return image
    }

    // MARK: - Fit-only fast preview (culling)

    private func cachedFitPreview(_ key: String) -> FastFitPreview? {
        guard let image = fitPreviewCache[key] else { return nil }
        if let i = fitPreviewLRU.firstIndex(of: key) {
            fitPreviewLRU.remove(at: i)
            fitPreviewLRU.append(key)
        }
        return image
    }

    private func storeFitPreview(_ key: String, _ image: FastFitPreview) {
        if fitPreviewCache[key] == nil {
            fitPreviewCache[key] = image
            fitPreviewBytes += image.image.width * image.image.height * 4
        }
        if let i = fitPreviewLRU.firstIndex(of: key) { fitPreviewLRU.remove(at: i) }
        fitPreviewLRU.append(key)
        while fitPreviewLRU.count > fitPreviewCountLimit
            || (fitPreviewBytes > fitPreviewBudgetBytes && fitPreviewLRU.count > 1) {
            let victim = fitPreviewLRU.removeFirst()
            if let old = fitPreviewCache.removeValue(forKey: victim) {
                fitPreviewBytes -= old.image.width * old.image.height * 4
            }
        }
    }

    /// ARW fit-view preview decoded directly to ~2048px; full-resolution JPEG is
    /// deferred until the user actually zooms in. Three prefetch lanes can decode
    /// these in parallel, unlike LibRaw's serialized half-RAW path.
    func fitPreview(for url: URL, priority: TaskPriority = .utility) async -> FastFitPreview? {
        let key = url.path
        if let hit = cachedFitPreview(key) { return hit }
        if let existing = fitPreviewInFlight[url] { return await existing.value }
        let task = Task.detached(priority: priority) {
            DecodeService.decodeFastFit(url, maxPixel: 2048)
        }
        fitPreviewInFlight[url] = task
        let image = await task.value
        fitPreviewInFlight[url] = nil
        if let image { storeFitPreview(key, image) }
        return image
    }

    nonisolated static func decodeFastFit(_ url: URL, maxPixel: Int) -> FastFitPreview? {
        guard RAWFormats.isRAW(url) else { return nil }
        if let preview = extractPreview(url),
           let image = decodeImageDownscaled(preview.data, maxPixel: maxPixel) {
            let flip = preview.flip
            let rotated = rotateCGImage(image, flip: flip) ?? image
            let swapped = flip == 5 || flip == 6
            let size = swapped ? CGSize(width: preview.pixelSize.height, height: preview.pixelSize.width) : preview.pixelSize
            let fit = FastFitPreview(image: rotated, pixelSize: size)
            if max(preview.pixelSize.width, preview.pixelSize.height) >= 512 { return fit }
            // Some RAW/DNG only embed a 160–320px thumbnail. Return it immediately as a
            // placeholder (do NOT wait for ImageIO's slow full RAW decode). Prefer the
            // real file pixel size from the container metadata so fit geometry is right.
            if let full = imageFilePixelSize(url), full.width > 0, full.height > 0 {
                let fullSize = swapped ? CGSize(width: full.height, height: full.width) : full
                return FastFitPreview(image: rotated, pixelSize: fullSize)
            }
            return fit
        }
        // Non-JPEG thumbnail / non-Sony RAW: let macOS ImageIO's RAW engine produce a
        // fit-sized rendering (LibRaw CPU RAW still handles zoom fallback).
        return decodeImageFileFitPreview(url, maxPixel: maxPixel)
    }

    /// Fast container pixel dimensions (no image decode), used to give a tiny embedded
    /// preview the correct display geometry while the full RAW is rendering.
    nonisolated static func imageFilePixelSize(_ url: URL) -> CGSize? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
        let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
        return w > 0 && h > 0 ? CGSize(width: w, height: h) : nil
    }

    nonisolated static func decodeImageFileFitPreview(_ url: URL, maxPixel: Int) -> FastFitPreview? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else { return nil }
        var pixelSize = CGSize.zero
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
            let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
            if w > 0 && h > 0 { pixelSize = CGSize(width: w, height: h) }
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        if pixelSize.width < 1 || pixelSize.height < 1 {
            pixelSize = CGSize(width: image.width, height: image.height)
        }
        return FastFitPreview(image: image, pixelSize: pixelSize)
    }

    // MARK: - Half-size RAW (primary fit view when RAW mode is on)

    private func cachedRawHalf(_ key: String) -> CGImage? {
        guard let image = rawHalfCache[key] else { return nil }
        if let i = rawHalfLRU.firstIndex(of: key) {
            rawHalfLRU.remove(at: i)
            rawHalfLRU.append(key)
        }
        return image
    }

    private func storeRawHalf(_ key: String, _ image: CGImage) {
        if rawHalfCache[key] == nil {
            rawHalfCache[key] = image
            rawHalfBytes += image.width * image.height * 4
        }
        if let i = rawHalfLRU.firstIndex(of: key) { rawHalfLRU.remove(at: i) }
        rawHalfLRU.append(key)
        while rawHalfLRU.count > rawHalfCountLimit
            || (rawHalfBytes > rawHalfBudgetBytes && rawHalfLRU.count > 1) {
            let victim = rawHalfLRU.removeFirst()
            if let old = rawHalfCache.removeValue(forKey: victim) {
                rawHalfBytes -= old.width * old.height * 4
            }
        }
    }

    /// LibRaw half-size AHD render with the fixed exposure baseline (real RAW colour,
    /// camera WB, sRGB). A1 ≈91 ms, 4330×2892. Cached separately from JPEG previews.
    func rawHalf(for url: URL, priority: TaskPriority = .utility) async -> CGImage? {
        let key = url.path
        if let hit = cachedRawHalf(key) { return hit }
        if let existing = rawHalfInFlight[url] { return await existing.value }
        let task = Task.detached(priority: priority) {
            DecodeService.decodeRawFull(url, halfSize: true)
        }
        rawHalfInFlight[url] = task
        let image = await task.value
        rawHalfInFlight[url] = nil
        if let image { storeRawHalf(key, image) }
        return image
    }

    nonisolated static func trace(_ message: String) {
        guard TestHooks.env(.trace) == "1" else { return }
        let t = CFAbsoluteTimeGetCurrent().truncatingRemainder(dividingBy: 1000) * 1000
        let line = String(format: "TRACE %.1f ds %@\n", t, TestHooks.sanitizeTrace(message))
        FileHandle.standardError.write(line.data(using: .utf8)!)
    }
    private func trace(_ message: String) { Self.trace(message) }

    // MARK: - Off-actor decode

    nonisolated static func makeBundle(_ url: URL) async -> PreviewBundle? {
        if RAWFormats.isRAW(url) {
            guard let preview = extractPreview(url) else { return nil }
            let data = preview.data
            async let fullTask = Task.detached { decodeImageData(data) }.value
            async let fitTask = Task.detached { decodeImageDownscaled(data, maxPixel: 3072) }.value
            let full = await fullTask
            let fit = await fitTask
            guard let full = full else { return nil }
            let rotatedFull = rotateCGImage(full, flip: preview.flip) ?? full
            let rotatedFit = rotateCGImage(fit ?? full, flip: preview.flip) ?? rotatedFull
            return PreviewBundle(full: rotatedFull, fit: rotatedFit)
        }
        async let fullTask = Task.detached { decodeImageFile(url) }.value
        async let fitTask = Task.detached { decodeImageFileDownscaled(url, maxPixel: 3072) }.value
        let full = await fullTask
        let fit = await fitTask
        guard let full = full else { return nil }
        return PreviewBundle(full: full, fit: fit ?? full)
    }

    /// The largest embedded preview as JPEG bytes (full-resolution on Sony A1/A7C II).
    nonisolated static func extractPreviewData(_ url: URL) -> Data? {
        extractPreview(url)?.data
    }

    /// Embedded full-resolution JPEG bytes plus its pixel dimensions (the dimensions
    /// remain correct when we decode the JPEG straight to a 2048px fit preview).
    // v0.42: LibRaw preview extraction is globally serialized by the C mutex. Cache a
    // few recently extracted embedded previews so the filmstrip thumbnail and the main
    // fit/full decode of the same file do not pay the extraction cost twice (Canon CR3
    // preview extraction is notably slower than Fuji RAF).
    private static let previewCacheLock = NSLock()
    private static var previewCache: [String: ExtractedPreview] = [:]
    private static var previewCacheOrder: [String] = []

    nonisolated static func extractPreview(_ url: URL) -> ExtractedPreview? {
        let cacheKey = fileCacheKey(url)
        previewCacheLock.lock()
        if let hit = previewCache[cacheKey] {
            previewCacheOrder.removeAll { $0 == cacheKey }
            previewCacheOrder.append(cacheKey)
            previewCacheLock.unlock()
            return hit
        }
        previewCacheLock.unlock()
        var preview = CBRawPreview()
        url.withUnsafeFileSystemRepresentation { path in
            if let path = path {
                preview = cb_extract_preview(path)
            }
        }
        defer { cb_free_preview(&preview) }
        guard let bytes = preview.data, preview.length > 0,
              preview.width > 0, preview.height > 0 else { return nil }
        let data = Data(bytes: bytes, count: preview.length)
        let result = ExtractedPreview(data: data, pixelSize: CGSize(width: CGFloat(preview.width), height: CGFloat(preview.height)), flip: Int(preview.flip))
        previewCacheLock.lock()
        previewCache[cacheKey] = result
        previewCacheOrder.removeAll { $0 == cacheKey }
        previewCacheOrder.append(cacheKey)
        while previewCacheOrder.count > 4 {
            let victim = previewCacheOrder.removeFirst()
            previewCache.removeValue(forKey: victim)
        }
        previewCacheLock.unlock()
        return result
    }

    nonisolated static func decodeImageData(_ data: Data) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let imageOptions: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceShouldAllowFloat: false,
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, imageOptions as CFDictionary)
    }

    nonisolated static func decodeImageDownscaled(_ data: Data, maxPixel: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    nonisolated static func decodeImageFile(_ url: URL) -> CGImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let imageOptions: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceShouldAllowFloat: false,
        ]
        return CGImageSourceCreateImageAtIndex(source, 0, imageOptions as CFDictionary)
    }

    nonisolated static func decodeImageFileDownscaled(_ url: URL, maxPixel: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// True RAW render: LibRaw demosaic (camera WB, sRGB, 8-bit), returned as RGBA8.
    /// Fixed exposure baseline (no auto-bright), so brightness doesn't jump per photo.
    /// A1 full-size AHD takes ~0.7 s, A7C II ~0.37 s on this M5. Call from a background task.
    nonisolated static func decodeRawFull(_ url: URL, halfSize: Bool = false) -> CGImage? {
        var rendered = CBRawImage()
        url.withUnsafeFileSystemRepresentation { path in
            if let path = path {
                rendered = cb_decode_raw(path, halfSize ? 1 : 0, 3)
            }
        }
        defer { cb_free_image(&rendered) }
        guard let bytes = rendered.data, rendered.length > 0,
              rendered.width > 0, rendered.height > 0 else { return nil }

        let data = Data(bytes: bytes, count: rendered.length)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
        let width = Int(rendered.width)
        let height = Int(rendered.height)
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
