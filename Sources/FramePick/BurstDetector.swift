import Foundation
import ImageIO
import CoreGraphics

struct SmartBurstGroup: Identifiable, Equatable {
    let id: String
    let urls: [URL]
    let start: Date
    let end: Date
    let maxGap: TimeInterval
    let averageSimilarity: Double
    var count: Int { urls.count }
}

struct BurstMediaInfo: Equatable {
    let captureDate: Date?
    let camera: String
}

enum BurstDetector {
    static let defaultMaxGap: TimeInterval = 1.5
    static let defaultMinSimilarity: Double = 0.75
    static let defaultMaxSize = 500

    /// Reads lightweight container metadata (no full raw decode) using ImageIO.
    static func mediaInfo(for url: URL) -> BurstMediaInfo {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
            return BurstMediaInfo(captureDate: nil, camera: "")
        }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let camera = "\(tiff[kCGImagePropertyTIFFMake] as? String ?? "")|\(tiff[kCGImagePropertyTIFFModel] as? String ?? "")"
        guard let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String else {
            return BurstMediaInfo(captureDate: nil, camera: camera)
        }
        let sub = exif[kCGImagePropertyExifSubsecTimeOriginal] as? String ?? (exif[kCGImagePropertyExifSubsecTimeDigitized] as? String ?? "")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        guard let base = formatter.date(from: raw) else { return BurstMediaInfo(captureDate: nil, camera: camera) }
        let frac = Double("0." + sub.filter(\.isNumber)) ?? 0
        return BurstMediaInfo(captureDate: base.addingTimeInterval(frac), camera: camera)
    }

    /// Fast burst-only fingerprint: asks ImageIO for an embedded 64px thumbnail,
    /// bypassing LibRaw's global preview mutex so many files can be fingerprinted in
    /// parallel during grouping. Falls back to ThumbnailService if unavailable.
    static func fastFingerprint(for url: URL) -> [Float]? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: false,
            kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let fp = fingerprint(img)
        return fp.isEmpty ? nil : fp
    }

    static func fingerprint(_ image: CGImage) -> [Float] {
        let n = 16
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &bytes, width: n, height: n, bitsPerComponent: 8,
                                  bytesPerRow: n * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        var out: [Float] = []
        out.reserveCapacity(n * n)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let y = 0.299 * Float(bytes[i]) + 0.587 * Float(bytes[i + 1]) + 0.114 * Float(bytes[i + 2])
            out.append(y / 255)
        }
        return out
    }

    /// 1 = identical, 0 = maximally different (mean absolute luminance difference).
    static func similarity(_ a: [Float], _ b: [Float]) -> Double {
        guard !a.isEmpty, a.count == b.count else { return 0 }
        var sum: Float = 0
        for i in 0..<a.count { sum += abs(a[i] - b[i]) }
        return max(0, 1 - Double(sum / Float(a.count)))
    }

    /// Trusted grouping: capture time + same camera + similar pixels; missing capture
    /// time or missing thumbnail leaves the file ungrouped (never guessed by mtime).
    static func detect(urls: [URL],
                       maxGap: TimeInterval = defaultMaxGap,
                       minSimilarity: Double = defaultMinSimilarity,
                       maxSize: Int = defaultMaxSize,
                       info: ((URL) -> BurstMediaInfo)? = nil,
                       fastFingerprint: ((URL) -> [Float]?)? = nil,
                       thumbnail: ((URL) async -> CGImage?)? = nil) async -> [SmartBurstGroup] {
        let infoFn = info ?? { BurstDetector.mediaInfo(for: $0) }
        let items: [(url: URL, info: BurstMediaInfo, date: Date)] = urls.compactMap { url in
            let i = infoFn(url)
            guard let d = i.captureDate else { return nil }
            return (url, i, d)
        }.sorted { ($0.date, $0.url.lastPathComponent) < ($1.date, $1.url.lastPathComponent) }
        guard items.count >= 2 else { return [] }
        var result: [SmartBurstGroup] = []
        var current: [(url: URL, info: BurstMediaInfo, date: Date)] = []
        var prints: [String: [Float]] = [:]
        // Prefetch fingerprints concurrently; ThumbnailService bounds actual decode
        // concurrency. Real 5k-photo OM folders took ~3m sequential; parallel prefetch
        // roughly halves that while keeping the same deterministic grouping pass.
        if thumbnail != nil || fastFingerprint != nil {
            await withTaskGroup(of: (String, [Float]).self) { group in
                for item in items {
                    group.addTask {
                        if let fast = fastFingerprint, let fp = fast(item.url) {
                            return (item.url.path, fp)
                        }
                        if let thumb = thumbnail, let img = await thumb(item.url) {
                            return (item.url.path, BurstDetector.fingerprint(img))
                        }
                        return (item.url.path, [])
                    }
                }
                for await pair in group { prints[pair.0] = pair.1 }
            }
        }
        var gaps: [TimeInterval] = []
        var sims: [Double] = []
        func flush() {
            guard current.count >= 2 else { current = []; gaps = []; sims = []; return }
            let u = current.map(\.url)
            result.append(SmartBurstGroup(id: u[0].path, urls: u, start: current[0].date,
                                          end: current[current.count - 1].date,
                                          maxGap: gaps.max() ?? 0,
                                          averageSimilarity: sims.isEmpty ? 0 : sims.reduce(0, +) / Double(sims.count)))
            current = []; gaps = []; sims = []
        }
        for item in items {
            guard let prev = current.last else { current = [item]; continue }
            let gap = abs(item.date.timeIntervalSince(prev.date))
            var canJoin = gap <= maxGap && current.count < max(2, maxSize) && !prev.info.camera.isEmpty && prev.info.camera == item.info.camera
            if canJoin, thumbnail != nil || fastFingerprint != nil {
                let sim = similarity(prints[prev.url.path] ?? [], prints[item.url.path] ?? [])
                canJoin = sim >= minSimilarity
                if canJoin { sims.append(sim) }
            }
            if canJoin {
                current.append(item); gaps.append(gap)
            } else {
                flush(); current = [item]
            }
        }
        flush()
        return result
    }
}
