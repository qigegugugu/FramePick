import Foundation
import CoreGraphics
import ImageIO
import CryptoKit

enum ExifToolStrategy: String, Codable, CaseIterable, Sendable {
    case bundledFirst
    case systemFirst
    case bundledOnly

    var title: String {
        switch self {
        case .bundledFirst: return "内置优先（推荐）"
        case .systemFirst: return "系统 exiftool 优先"
        case .bundledOnly: return "仅内置 ExifTool"
        }
    }
}

enum CacheMode: String, Codable, CaseIterable, Sendable {
    case memoryOnly
    case global
    case project

    var title: String {
        switch self {
        case .memoryOnly: return "仅内存（默认，不写照片目录）"
        case .global: return "全局缓存目录"
        case .project: return "项目缓存（照片目录/.framepick-cache）"
        }
    }
}

/// Portable user configuration. Deliberately contains NO ratings/flags/colours –
/// those live in per-photo XMP sidecars and move with the photos. Export/import is
/// pure JSON; importing validates the schema, clamps values and never touches RAW.
struct AppConfig: Codable, Equatable, Sendable {
    var schemaVersion: Int = 1
    var defaultRatingFilter: Int = 0
    var defaultFlagFilter: String = FlagFilter.all.rawValue
    var defaultColorFilter: String = "" // "" = all, "none" = no colour, or ColorLabel rawValue
    var cacheMode: CacheMode = .memoryOnly
    var cacheDirectory: String = ""
    var exifToolStrategy: ExifToolStrategy = .bundledFirst
    var windowWidth: Double = 1280
    var windowHeight: Double = 800
    /// Nikon AFPointsUsed grid is an approximation until calibrated on real files.
    var showApproxFocusGrid: Bool = true
    var firstApproxFocusNoticeShown: Bool = false
    /// Optional root for DxO PureRAW handoff copies (empty = ~/Pictures/FramePick Handoff).
    var pureRawCopyDirectory: String = ""
    // v0.42 interface/settings persistence (remember what the user opened/toggled).
    var showHistogram: Bool = true
    var showExif: Bool = true
    var showFocusPoint: Bool = true
    var showSidebar: Bool = true
    var showFilmstrip: Bool = true
    var usmEnabled: Bool = true
    var focusPeakingMode: Int = 0
    /// v0.43 FRV-like quality-first: RAF/other non-Bayer fit & zoom show final Apple
    /// RAW directly (no camera-JPEG placeholder) and prefetch neighbor final textures;
    /// calm Bayer zoom also requests full GPU RAW directly instead of a 2560px preview.
    /// Linear DNG keeps its fast placeholder because final rendering is ~5s.
    var preferFinalNonBayer: Bool = true
    /// v0.43: when zoomed, switching photos centers the viewport on the new photo's
    /// focus point (falls back to previous center if no AF metadata).
    var followFocusWhenZoomed: Bool = true
    // v0.42 trusted burst grouping (EXIF capture time + similarity) toggle.
    var enableBurstGrouping: Bool = false // opt-in: most users are not bird/burst shooters
    /// Hard safety cap for one burst group (A1 20–30 fps bird bursts can be 100+ frames).
    var burstMaxSize: Int = 500
    // v0.42 optional launch-time GitHub release check (manual check is always available).
    var autoCheckUpdates: Bool = false

    var defaultSelectionFilter: (rating: Int, flag: FlagFilter, color: ColorFilter) {
        let r = max(0, min(5, defaultRatingFilter))
        let f = FlagFilter(rawValue: defaultFlagFilter) ?? .all
        let c: ColorFilter
        if defaultColorFilter == "none" { c = .none }
        else if let label = ColorLabel(loose: defaultColorFilter) { c = .label(label) }
        else { c = .all }
        return (r, f, c)
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, defaultRatingFilter, defaultFlagFilter, defaultColorFilter
        case cacheMode, cacheDirectory, exifToolStrategy, windowWidth, windowHeight
        case showApproxFocusGrid, firstApproxFocusNoticeShown, pureRawCopyDirectory
        case showHistogram, showExif, showFocusPoint, showSidebar, showFilmstrip, usmEnabled, focusPeakingMode, preferFinalNonBayer, followFocusWhenZoomed
        case enableBurstGrouping, autoCheckUpdates, burstMaxSize
    }

    func normalized() -> AppConfig {
        var c = self
        c.schemaVersion = 1
        c.defaultRatingFilter = max(0, min(5, defaultRatingFilter))
        if FlagFilter(rawValue: defaultFlagFilter) == nil { c.defaultFlagFilter = FlagFilter.all.rawValue }
        if defaultColorFilter != "", defaultColorFilter != "none", ColorLabel(loose: defaultColorFilter) == nil {
            c.defaultColorFilter = ""
        }
        c.windowWidth = max(720, min(5000, windowWidth))
        c.windowHeight = max(460, min(4000, windowHeight))
        c.cacheDirectory = cacheDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        c.pureRawCopyDirectory = pureRawCopyDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        c.focusPeakingMode = max(0, min(3, focusPeakingMode))
        c.burstMaxSize = max(2, min(2000, burstMaxSize))
        return c
    }
}

/// JSON config persistence in Application Support and file export/import helpers.
final class AppConfigStore: @unchecked Sendable {
    static let shared = AppConfigStore()
    private let lock = NSLock()
    private var stored: AppConfig
    private var loaded = false

    private init() { stored = AppConfig() }

    var config: AppConfig {
        lock.lock(); defer { lock.unlock() }
        if !loaded { stored = Self.loadFromDisk() ?? AppConfig(); loaded = true }
        return stored
    }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("local.yuze.culler", isDirectory: true).appendingPathComponent("FramePick", isDirectory: true)
    }

    static var configURL: URL { supportDirectory.appendingPathComponent("config.json") }

    private static func loadFromDisk() -> AppConfig? {
        guard let data = try? Data(contentsOf: configURL) else { return nil }
        guard let cfg = try? JSONDecoder().decode(AppConfig.self, from: data), cfg.schemaVersion == 1 else { return nil }
        return cfg.normalized()
    }

    private func saveToDisk(_ config: AppConfig) {
        do {
            try FileManager.default.createDirectory(at: Self.supportDirectory, withIntermediateDirectories: true)
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(config).write(to: Self.configURL, options: .atomic)
        } catch {
            FileHandle.standardError.write("FramePick: config save failed: \(error.localizedDescription)\n".data(using: .utf8)!)
        }
    }

    @discardableResult
    func replace(with newConfig: AppConfig) -> AppConfig {
        let normalized = newConfig.normalized()
        lock.lock(); stored = normalized; loaded = true; lock.unlock()
        saveToDisk(normalized)
        return normalized
    }

    func resetToDefaults() -> AppConfig { replace(with: AppConfig()) }

    func exportData() throws -> Data {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(config)
    }

    /// Validates schemaVersion == 1 and enum fields; returns normalized config without writing.
    static func decodeForImport(_ data: Data) throws -> AppConfig {
        let cfg = try JSONDecoder().decode(AppConfig.self, from: data)
        guard cfg.schemaVersion == 1 else {
            throw NSError(domain: "FramePick.Config", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "不支持的配置 schemaVersion：\(cfg.schemaVersion)（需要 1）"])
        }
        return cfg.normalized()
    }

    func importJSON(_ data: Data) throws -> AppConfig {
        let cfg = try Self.decodeForImport(data)
        return replace(with: cfg)
    }
}

/// Resolves where optional persistent thumbnail cache lives. Default is memory-only;
/// `.project` must be explicitly chosen in config before anything is written inside a
/// photo folder (`.framepick-cache`).
final class CacheLocation: @unchecked Sendable {
    static let shared = CacheLocation()
    private let lock = NSLock()
    private var root: URL?

    private init() {}

    static var defaultGlobalRoot: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
        return base.appendingPathComponent("local.yuze.culler", isDirectory: true).appendingPathComponent("FramePick", isDirectory: true)
    }

    /// Computes root for a config/folder without applying it (testable).
    static func resolveRoot(config: AppConfig, projectFolder: URL?) -> URL? {
        switch config.cacheMode {
        case .memoryOnly:
            return nil
        case .global:
            if !config.cacheDirectory.isEmpty {
                let expanded = (config.cacheDirectory as NSString).expandingTildeInPath
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
            return defaultGlobalRoot
        case .project:
            guard let folder = projectFolder else { return nil }
            return folder.appendingPathComponent(".framepick-cache", isDirectory: true)
        }
    }

    func configure(config: AppConfig, projectFolder: URL?) {
        let resolved = Self.resolveRoot(config: config, projectFolder: projectFolder)
        if let root = resolved { try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        lock.lock(); root = resolved; lock.unlock()
    }

    var currentRoot: URL? {
        lock.lock(); defer { lock.unlock() }
        return root
    }

    func thumbnailRoot() -> URL? {
        guard let root = currentRoot else { return nil }
        let dir = root.appendingPathComponent("thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Clear disk thumbnails; memory caches are unaffected until restart/folder switch.
    /// Returns true if a configured cache directory was removed.
    @discardableResult
    func clearDiskCache() -> Bool {
        guard let root = currentRoot, FileManager.default.fileExists(atPath: root.path) else { return false }
        do { try FileManager.default.removeItem(at: root); try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true); return true }
        catch { return false }
    }
}

/// Tiny on-disk PNG thumbnail cache, keyed by path + mtime + size + maxPixel so moved
/// disks / edited files automatically miss and rebuild. Only active when CacheLocation
/// resolves a directory (explicit config); default memory-only writes nothing.
enum ThumbnailDiskCache {
    static func key(url: URL, maxPixel: Int) -> String {
        let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let mtime = vals?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let size = vals?.fileSize ?? 0
        let raw = "\(url.path)|\(Int64(mtime))|\(size)|\(maxPixel)"
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func load(key: String) -> CGImage? {
        guard let dir = CacheLocation.shared.thumbnailRoot() else { return nil }
        let file = dir.appendingPathComponent(key + ".png")
        guard let src = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    static func store(_ image: CGImage, key: String) {
        guard let dir = CacheLocation.shared.thumbnailRoot() else { return }
        let file = dir.appendingPathComponent(key + ".png")
        guard let dest = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}


extension AppConfig {
    /// Custom decoder with defaults so configs exported before v0.38 (without
    /// showApproxFocusGrid / firstApproxFocusNoticeShown) still import cleanly.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        defaultRatingFilter = try c.decodeIfPresent(Int.self, forKey: .defaultRatingFilter) ?? 0
        defaultFlagFilter = try c.decodeIfPresent(String.self, forKey: .defaultFlagFilter) ?? FlagFilter.all.rawValue
        defaultColorFilter = try c.decodeIfPresent(String.self, forKey: .defaultColorFilter) ?? ""
        cacheMode = try c.decodeIfPresent(CacheMode.self, forKey: .cacheMode) ?? .memoryOnly
        cacheDirectory = try c.decodeIfPresent(String.self, forKey: .cacheDirectory) ?? ""
        exifToolStrategy = try c.decodeIfPresent(ExifToolStrategy.self, forKey: .exifToolStrategy) ?? .bundledFirst
        windowWidth = try c.decodeIfPresent(Double.self, forKey: .windowWidth) ?? 1280
        windowHeight = try c.decodeIfPresent(Double.self, forKey: .windowHeight) ?? 800
        showApproxFocusGrid = try c.decodeIfPresent(Bool.self, forKey: .showApproxFocusGrid) ?? true
        firstApproxFocusNoticeShown = try c.decodeIfPresent(Bool.self, forKey: .firstApproxFocusNoticeShown) ?? false
        pureRawCopyDirectory = try c.decodeIfPresent(String.self, forKey: .pureRawCopyDirectory) ?? ""
        showHistogram = try c.decodeIfPresent(Bool.self, forKey: .showHistogram) ?? true
        showExif = try c.decodeIfPresent(Bool.self, forKey: .showExif) ?? true
        showFocusPoint = try c.decodeIfPresent(Bool.self, forKey: .showFocusPoint) ?? true
        showSidebar = try c.decodeIfPresent(Bool.self, forKey: .showSidebar) ?? true
        showFilmstrip = try c.decodeIfPresent(Bool.self, forKey: .showFilmstrip) ?? true
        usmEnabled = try c.decodeIfPresent(Bool.self, forKey: .usmEnabled) ?? true
        focusPeakingMode = try c.decodeIfPresent(Int.self, forKey: .focusPeakingMode) ?? 0
        preferFinalNonBayer = try c.decodeIfPresent(Bool.self, forKey: .preferFinalNonBayer) ?? true
        followFocusWhenZoomed = try c.decodeIfPresent(Bool.self, forKey: .followFocusWhenZoomed) ?? true
        enableBurstGrouping = try c.decodeIfPresent(Bool.self, forKey: .enableBurstGrouping) ?? false
        burstMaxSize = try c.decodeIfPresent(Int.self, forKey: .burstMaxSize) ?? 500
        autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? false
    }
}
