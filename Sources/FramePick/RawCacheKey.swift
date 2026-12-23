import Foundation

/// Phase 3: RAW texture/raw cache identity. The same path must invalidate when the
/// file is replaced (mtime/size) or when geometry/orientation/color-space changes.
enum RawCacheKey {
    static func key(path: String, mtimeMs: Int64, size: Int, width: Int, height: Int,
                    flip: Int, maxPixel: Int?, colorSpace: String,
                    exposureEV: Float, usmEnabled: Bool, contrastGrade: Int) -> String {
        let mp = maxPixel.map(String.init) ?? "full"
        let ev = Int((exposureEV * 100).rounded())
        return "\(path)|m\(mtimeMs)|s\(size)|n\(width)x\(height)|f\(flip)|p\(mp)|cs\(colorSpace)|ev\(ev)|u\(usmEnabled ? 1 : 0)|c\(contrastGrade)"
    }

    static func make(url: URL, info: RawInspection?, maxPixel: Int?, colorSpace: String,
                     exposureEV: Float, usmEnabled: Bool, contrastGrade: Int) -> String {
        // FileManager attributes are not URL-cached: file replacement on the same path must
        // invalidate the cache immediately (URL.resourceValues can return stale values).
        let attrs = (try? FileManager.default.attributesOfItem(atPath: url.path)) ?? [:]
        let date = attrs[.modificationDate] as? Date
        let mtime = Int64((date?.timeIntervalSince1970 ?? 0) * 1000)
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        return key(path: url.path, mtimeMs: mtime, size: size,
                   width: info?.width ?? 0, height: info?.height ?? 0, flip: info?.flip ?? 0,
                   maxPixel: maxPixel, colorSpace: colorSpace, exposureEV: exposureEV,
                   usmEnabled: usmEnabled, contrastGrade: contrastGrade)
    }
}
