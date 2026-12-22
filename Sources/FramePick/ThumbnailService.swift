import Foundation
import ImageIO
import CoreGraphics

/// Small lazy thumbnails for the filmstrip. Uses ImageIO's embedded preview
/// (for Sony ARW this is the ~1616×1080 JPEG preview) instead of decoding the full frame,
/// so a thumbnail costs roughly 10–20 ms and very little memory.
actor ThumbnailService {
    private var cache: [String: CGImage] = [:]
    private var order: [String] = []
    private let maxItems = 500
    private var inFlight: [String: Task<CGImage?, Never>] = [:]
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    // v0.42: keep fewer thumbnail previews in the shared LibRaw gate so the first
    // main RAW decode is not queued behind three slow Canon CR3 preview extractions.
    private let maxConcurrent = 2
    private var generation: Int = 0

    /// Called when the folder changes: queued thumbnails from the old folder skip
    /// their RAW/JPEG decoding instead of blocking the new filmstrip behind a long
    /// backlog (rapid folder clicks used to feel laggy).
    func beginFolder() {
        generation &+= 1
    }

    /// Cancel queued/in-flight thumbnails and wait for their current decode to finish.
    func cancelAllAndWait() async {
        generation &+= 1
        let tasks = Array(inFlight.values)
        inFlight.removeAll()
        for t in tasks { t.cancel() }
        for t in tasks { _ = await t.value }
    }

    private func acquireSlot() async {
        if active < maxConcurrent { active += 1; return }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in waiters.append(c) }
    }

    private func releaseSlot() {
        active -= 1
        if !waiters.isEmpty {
            let c = waiters.removeFirst()
            active += 1
            c.resume()
        }
    }

    func thumbnail(for url: URL, maxPixel: Int = 360) async -> CGImage? {
        // v0.42.2: include maxPixel so a tiny burst-fingerprint thumbnail (64px)
        // never poisons the filmstrip's 360px cache entry for the same path.
        let key = "\(url.path)|\(maxPixel)"
        if let image = cache[key] {
            touch(key)
            return image
        }
        let diskKey = CacheLocation.shared.currentRoot == nil ? nil : ThumbnailDiskCache.key(url: url, maxPixel: maxPixel)
        if let diskKey = diskKey, let disk = ThumbnailDiskCache.load(key: diskKey) {
            cache[key] = disk
            order.append(key)
            return disk
        }
        if let existing = inFlight[key] {
            return await existing.value
        }
        let gen = generation
        await acquireSlot()
        if gen != generation {
            releaseSlot()
            return nil
        }
        let task = Task.detached(priority: .utility) {
            ThumbnailService.syncThumbnail(url, maxPixel: maxPixel)
        }
        inFlight[key] = task
        let image = await task.value
        releaseSlot()
        inFlight[key] = nil
        if let image {
            cache[key] = image
            order.append(key)
            while order.count > maxItems {
                let victim = order.removeFirst()
                cache.removeValue(forKey: victim)
            }
            if let diskKey = diskKey {
                Task.detached(priority: .utility) { ThumbnailDiskCache.store(image, key: diskKey) }
            }
        }
        return image
    }

    private func touch(_ key: String) {
        if let i = order.firstIndex(of: key) {
            order.remove(at: i)
        }
        order.append(key)
    }

    nonisolated static func syncThumbnail(_ url: URL, maxPixel: Int) -> CGImage? {
        if RAWFormats.isRAW(url) {
            // Never let ImageIO full-decode a RAW for a tiny filmstrip thumbnail:
            // on ORF/other big folders that spawned dozens of 50MP RAW decodes and
            // froze the UI. Use LibRaw's embedded JPEG preview instead.
            if let data = DecodeService.extractPreviewData(url),
               let image = DecodeService.decodeImageDownscaled(data, maxPixel: maxPixel) {
                // Embedded RAW previews usually carry no EXIF orientation; rotate by
                // LibRaw's sizes.flip so portrait thumbnails become upright and the
                // filmstrip can size their cells as portrait.
                return DecodeService.rotateCGImage(image, flip: DecodeService.rawFlip(for: url)) ?? image
            }
            // If LibRaw has no JPEG preview, try ImageIO's embedded thumbnail only
            // (FromImageAlways:false), never a full RAW decode.
            let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else { return nil }
            let embedded: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: false,
                kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, embedded as CFDictionary)
        }
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        // Prefer the embedded preview: fast and no full decode.
        let embedded: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: false,
            kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, embedded as CFDictionary) {
            return image
        }
        // Some JPEGs lack an embedded thumbnail; let ImageIO make one.
        let generated: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, generated as CFDictionary)
    }
}
