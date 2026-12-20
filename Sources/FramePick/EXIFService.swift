import Foundation
import ImageIO
import CoreGraphics

/// A small, pre-formatted set of shooting metadata for the on-canvas info panel.
struct PhotoEXIF: Equatable {
    let camera: String
    let lens: String
    let focal: String
    let aperture: String
    let shutter: String
    let iso: String
    let exposureBias: String
    let dateTime: String
    let fileType: String

    var cameraLine: String {
        [camera, lens].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    var settingsLine: String {
        [focal, aperture, shutter, iso.isEmpty ? "" : "ISO \(iso)", exposureBias]
            .filter { !$0.isEmpty }
            .joined(separator: "  ·  ")
    }

    var footerLine: String {
        [dateTime, fileType].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }
}

/// Reads camera/lens/exposure metadata through ImageIO's metadata (EXIF) dictionaries.
/// The first read on a cold Sony ARW may initialize RawCamera (~100–150ms once); later
/// reads are ~2ms, so this always runs off the main actor and is cached per URL.
actor EXIFService {
    private var cache: [String: PhotoEXIF] = [:]
    private var order: [String] = []
    private let maxItems = 400
    private var inFlight: [URL: Task<PhotoEXIF?, Never>] = [:]

    func exif(for url: URL) async -> PhotoEXIF? {
        let key = url.path
        if let hit = cache[key] { return hit }
        if let existing = inFlight[url] { return await existing.value }
        let task = Task.detached(priority: .utility) {
            EXIFService.syncExif(url)
        }
        inFlight[url] = task
        let value = await task.value
        inFlight[url] = nil
        if let value = value {
            cache[key] = value
            order.append(key)
            while order.count > maxItems {
                let victim = order.removeFirst()
                cache.removeValue(forKey: victim)
            }
        }
        return value
    }

    nonisolated static func syncExif(_ url: URL) -> PhotoEXIF? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary),
              let rawProps = CGImageSourceCopyPropertiesAtIndex(source, 0, sourceOptions as CFDictionary),
              let props = rawProps as? [CFString: Any] else { return nil }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let aux = props[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] ?? [:]

        let make = (tiff[kCGImagePropertyTIFFMake] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let model = (tiff[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var camera = [make, model].filter { !$0.isEmpty }.joined(separator: " ")
        if camera.isEmpty { camera = "未知相机" }

        var lens = (exif[kCGImagePropertyExifLensModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if lens.isEmpty {
            lens = (aux[kCGImagePropertyExifAuxLensModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }

        let focalValue = (exif[kCGImagePropertyExifFocalLength] as? NSNumber)?.doubleValue
        let focal35 = (exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber)?.doubleValue
        var focal = ""
        if let f = focalValue {
            focal = "\(formatNumber(f))mm"
            if let f35 = focal35, abs(f35 - f) > 1 {
                focal += " (35mm: \(formatNumber(f35))mm)"
            }
        } else if let f35 = focal35 {
            focal = "\(formatNumber(f35))mm"
        }

        var aperture = ""
        if let f = (exif[kCGImagePropertyExifFNumber] as? NSNumber)?.doubleValue, f > 0 {
            aperture = "f/\(formatNumber(f, decimals: 1))"
        }

        var shutter = ""
        if let t = (exif[kCGImagePropertyExifExposureTime] as? NSNumber)?.doubleValue, t > 0 {
            if t >= 1 {
                shutter = "\(formatNumber(t, decimals: 1))s"
            } else {
                shutter = "1/\(Int((1.0 / t).rounded()))s"
            }
        }

        var iso = ""
        if let values = exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber], let first = values.first {
            iso = "\(first.intValue)"
        } else if let n = exif[kCGImagePropertyExifISOSpeedRatings] as? NSNumber {
            iso = "\(n.intValue)"
        }

        var exposureBias = ""
        if let b = (exif[kCGImagePropertyExifExposureBiasValue] as? NSNumber)?.doubleValue {
            if abs(b) < 0.001 {
                exposureBias = "EV 0"
            } else {
                exposureBias = String(format: "EV %+.1f", b)
            }
        }

        var dateTime = ""
        if let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String, !raw.isEmpty {
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.dateFormat = "yyyy:MM:dd HH:mm:ss"
            if let date = parser.date(from: raw) {
                let out = DateFormatter()
                out.locale = Locale(identifier: "en_US_POSIX")
                out.dateFormat = "yyyy-MM-dd HH:mm:ss"
                dateTime = out.string(from: date)
            } else {
                dateTime = raw
            }
        }

        return PhotoEXIF(
            camera: camera,
            lens: lens,
            focal: focal,
            aperture: aperture,
            shutter: shutter,
            iso: iso,
            exposureBias: exposureBias,
            dateTime: dateTime,
            fileType: url.pathExtension.uppercased()
        )
    }

    nonisolated private static func formatNumber(_ value: Double, decimals: Int = 1) -> String {
        var text = String(format: "%.\(decimals)f", value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text
    }
}
