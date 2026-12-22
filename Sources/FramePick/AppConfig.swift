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
    var autoCheckUpdates: Bool = true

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
        if c.cacheMode == .global, !c.cacheDirectory.isEmpty,
           CacheLocation.validatedGlobalRoot(path: c.cacheDirectory) == nil {
            // Unsafe paths must never reach CacheLocation/clearDiskCache. Keep the
            // app safe by falling back to memory-only; AppConfigStore surfaces a notice.
            c.cacheMode = .memoryOnly
            c.cacheDirectory = ""
        }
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
    private var pendingNotice: String?
    private let directory: URL

    private init() {
        self.directory = Self.supportDirectory
        self.stored = AppConfig()
    }

    /// Testing seam: keeps tests away from the real Application Support config.
    init(testingDirectory: URL) {
        self.directory = testingDirectory
        self.stored = AppConfig()
    }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("local.yuze.culler", isDirectory: true).appendingPathComponent("FramePick", isDirectory: true)
    }

    static var configURL: URL { supportDirectory.appendingPathComponent("config.json") }
    var configFileURL: URL { directory.appendingPathComponent("config.json") }

    /// A human-readable notice set when a persisted/imported cache path was rejected
    /// (fallback memoryOnly) or a corrupt config was backed up. Caller consumes once.
    func takePendingConfigNotice() -> String? {
        lock.lock(); defer { lock.unlock() }
        let n = pendingNotice; pendingNotice = nil; return n
    }

    private static func cacheFallbackNotice(raw: AppConfig, normalized: AppConfig) -> String? {
        let hadPath = raw.cacheMode == .global && !raw.cacheDirectory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hadPath, normalized.cacheMode == .memoryOnly else { return nil }
        return "缓存目录路径不安全，已回退为仅内存缓存（不会读/写/清空该目录）：\(raw.cacheDirectory)"
    }

    var config: AppConfig {
        lock.lock(); defer { lock.unlock() }
        if !loaded {
            let result = Self.loadFromDisk(at: configFileURL)
            stored = result.config ?? AppConfig()
            if let notice = result.notice { pendingNotice = notice }
            loaded = true
        }
        return stored
    }

    private static func loadFromDisk(at url: URL) -> (config: AppConfig?, notice: String?) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return (nil, nil) }
        guard let data = try? Data(contentsOf: url) else {
            return (nil, "无法读取配置文件，已使用默认设置")
        }
        guard let raw = try? JSONDecoder().decode(AppConfig.self, from: data), raw.schemaVersion == 1 else {
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = url.deletingLastPathComponent().appendingPathComponent("config.corrupt-\(stamp)-\\(UUID().uuidString.prefix(6)).json")
            let backedUp = (try? fm.copyItem(at: url, to: backup)) != nil
            return (nil, backedUp ? "配置文件损坏，已备份为 \(backup.lastPathComponent) 并恢复默认设置" : "配置文件损坏，恢复默认设置（损坏文件备份失败）")
        }
        let normalized = raw.normalized()
        return (normalized, cacheFallbackNotice(raw: raw, normalized: normalized))
    }

    /// Must be called with `lock` held; serializes config writes with the in-memory update.
    private func saveToDiskLocked(_ config: AppConfig) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(config).write(to: configFileURL, options: .atomic)
        } catch {
            FileHandle.standardError.write("FramePick: config save failed: \(error.localizedDescription)\n".data(using: .utf8)!)
            let msg = "配置保存失败：\(error.localizedDescription)"
            pendingNotice = [pendingNotice, msg].compactMap { $0 }.joined(separator: "；")
        }
    }

    @discardableResult
    func replace(with newConfig: AppConfig) -> AppConfig {
        let normalized = newConfig.normalized()
        let fallback = Self.cacheFallbackNotice(raw: newConfig, normalized: normalized)
        lock.lock()
        stored = normalized
        loaded = true
        if let fallback = fallback { pendingNotice = fallback }
        saveToDiskLocked(normalized)
        lock.unlock()
        return normalized
    }

    func resetToDefaults() -> AppConfig { replace(with: AppConfig()) }

    func exportData() throws -> Data {
        lock.lock(); defer { lock.unlock() }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(stored)
    }

    /// Validates schemaVersion == 1 and enum fields; returns normalized config without writing.
    static func decodeForImport(_ data: Data) throws -> AppConfig {
        try inspectImport(data).0
    }

    private static func inspectImport(_ data: Data) throws -> (AppConfig, String?) {
        let raw = try JSONDecoder().decode(AppConfig.self, from: data)
        guard raw.schemaVersion == 1 else {
            throw NSError(domain: "FramePick.Config", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "不支持的配置 schemaVersion：\(raw.schemaVersion)（需要 1）"])
        }
        let normalized = raw.normalized()
        return (normalized, cacheFallbackNotice(raw: raw, normalized: normalized))
    }

    func importJSON(_ data: Data) throws -> AppConfig {
        let (normalized, fallback) = try Self.inspectImport(data)
        lock.lock()
        stored = normalized
        loaded = true
        if let fallback = fallback { pendingNotice = fallback }
        saveToDiskLocked(normalized)
        lock.unlock()
        return normalized
    }
}

/// Resolves where optional persistent thumbnail cache lives. Default is memory-only;
/// `.project` must be explicitly chosen in config before anything is written inside a
/// photo folder (`.framepick-cache`).
final class CacheLocation: @unchecked Sendable {
    static let shared = CacheLocation()
    static let markerName = ".framepick-cache-marker"
    static let projectCacheDirectoryName = ".framepick-cache"
    private let lock = NSLock()
    private var root: URL?

    private init() {}

    static var defaultGlobalRoot: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
        return base.appendingPathComponent("local.yuze.culler", isDirectory: true)
            .appendingPathComponent("FramePick", isDirectory: true)
    }

    private static func isInsideOrEqual(_ candidate: URL, _ base: URL) -> Bool {
        let cp = candidate.standardizedFileURL.path
        let bp = base.standardizedFileURL.path
        return cp == bp || cp.hasPrefix(bp.hasSuffix("/") ? bp : bp + "/")
    }

    /// Validate a global cache root. Only app-specific roots are accepted:
    /// - the default `~/Library/Caches/local.yuze.culler/FramePick` (or a child)
    /// - a named `.framepick-cache` root (marker required before clear)
    /// Root, home and ancestors of home are always rejected. Paths are canonicalized
    /// before evaluation, so a symlink pointing at a user directory is rejected.
    static func validatedGlobalRoot(path: String, projectFolder: URL? = nil) -> URL? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return nil }
        let candidate = URL(fileURLWithPath: expanded, isDirectory: true)
            .standardizedFileURL.resolvingSymlinksInPath()
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.resolvingSymlinksInPath()
        let defaultRoot = defaultGlobalRoot.standardizedFileURL.resolvingSymlinksInPath()
        let cpath = candidate.path
        guard cpath != "/", cpath != home.path else { return nil }
        // Never allow a cache root that is an ancestor of the user's home.
        guard !home.path.hasPrefix(cpath.hasSuffix("/") ? cpath : cpath + "/") else { return nil }
        let allowedByDefault = isInsideOrEqual(candidate, defaultRoot)
        let allowedByName = candidate.lastPathComponent == projectCacheDirectoryName
        guard allowedByDefault || allowedByName else { return nil }
        if let project = projectFolder?.standardizedFileURL.resolvingSymlinksInPath() {
            if cpath == project.path { return nil }
            if project.path.hasPrefix(cpath + "/") { return nil } // cache root is an ancestor of photos
            if cpath.hasPrefix(project.path + "/") && candidate.lastPathComponent != projectCacheDirectoryName { return nil }
        }
        return candidate
    }

    /// Computes root for a config/folder without applying it. Returns nil for any
    /// unsafe/unrecognized path; `AppConfig.normalized()` turns that into memoryOnly.
    static func resolveRoot(config: AppConfig, projectFolder: URL?) -> URL? {
        switch config.cacheMode {
        case .memoryOnly:
            return nil
        case .global:
            let dir = config.cacheDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
            if dir.isEmpty {
                return defaultGlobalRoot.standardizedFileURL.resolvingSymlinksInPath()
            }
            return validatedGlobalRoot(path: dir, projectFolder: projectFolder)
        case .project:
            guard let folder = projectFolder?.standardizedFileURL.resolvingSymlinksInPath() else { return nil }
            let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.resolvingSymlinksInPath()
            guard folder.path != "/", folder.path != home.path else { return nil }
            let root = folder.appendingPathComponent(projectCacheDirectoryName, isDirectory: true)
            return validatedGlobalRoot(path: root.path, projectFolder: folder)
        }
    }

    private static func markerURL(for root: URL) -> URL {
        root.appendingPathComponent(markerName, isDirectory: false)
    }

    func configure(config: AppConfig, projectFolder: URL?) {
        let resolved = Self.resolveRoot(config: config, projectFolder: projectFolder)
        var applied: URL?
        if let resolved = resolved {
            do {
                try FileManager.default.createDirectory(at: resolved, withIntermediateDirectories: true)
                let marker = Self.markerURL(for: resolved)
                if !FileManager.default.fileExists(atPath: marker.path) {
                    try "FramePick app cache root v1\n".data(using: .utf8)!.write(to: marker, options: .atomic)
                }
                applied = resolved
            } catch { applied = nil }
        }
        lock.lock(); root = applied; lock.unlock()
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

    /// Clear ONLY `root/thumbnails/`. The root, its marker and any other files are
    /// never deleted. Extra checks protect against swapped/symlinked roots or dirs.
    @discardableResult
    func clearDiskCache() -> Bool {
        guard let root = currentRoot else { return false }
        let canonical = root.standardizedFileURL.resolvingSymlinksInPath()
        guard canonical.path == root.standardizedFileURL.path else { return false }
        let marker = Self.markerURL(for: root)
        guard FileManager.default.fileExists(atPath: marker.path) else { return false }
        let thumbs = root.appendingPathComponent("thumbnails", isDirectory: true)
        let values = try? thumbs.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        if values?.isSymbolicLink == true || values?.isDirectory != true { return false }
        guard FileManager.default.fileExists(atPath: thumbs.path) else { return false }
        do {
            try FileManager.default.removeItem(at: thumbs)
            return true
        } catch { return false }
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
        autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? true
    }
}
