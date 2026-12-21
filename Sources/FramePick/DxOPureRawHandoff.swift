import Foundation
import AppKit

/// Hand-off to the installed DxO PureRAW standalone app via LaunchServices.
/// PureRAW has no public CLI to start processing, so FramePick only opens the
/// selected RAW files in PureRAW; confirmation/processing stays in PureRAW's UI.
enum PureRawHandoff {
    /// Fallback when the app's Info.plist cannot be read. Includes current PureRAW 6
    /// RAW extensions; the live list is read from the installed app when available.
    static let fallbackExtensions: Set<String> = [
        "3fr", "ari", "arw", "bay", "cap", "cr2", "cr3", "crw", "dcr", "dcs", "dng",
        "drf", "eip", "erf", "fff", "iiq", "k25", "kdc", "mef", "mos", "mrw", "nef",
        "nrw", "orf", "pef", "raf", "raw", "rw2", "rwl", "rwz", "sr2", "srf", "srw", "x3f"
    ]

    static func findApplication() -> URL? {
        let fm = FileManager.default
        if let override = ProcessInfo.processInfo.environment["FRAMEPICK_PURERAW_APP"], !override.isEmpty {
            let url = URL(fileURLWithPath: override)
            if fm.fileExists(atPath: url.path) { return url }
        }
        let bundleIDs = [
            "com.dxo-labs.PureRAWv7.standalone", "com.dxo-labs.PureRAWv6.standalone",
            "com.dxo-labs.PureRAWv5.standalone", "com.dxo-labs.PureRAWv4.standalone",
            "com.dxo-labs.PureRAWv3.standalone", "com.dxo-labs.PureRAWv2.standalone"
        ]
        for id in bundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return url }
        }
        var candidates: [URL] = []
        for dir in ["/Applications", NSHomeDirectory() + "/Applications"] {
            if let items = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil) {
                candidates.append(contentsOf: items.filter { url in
                    let name = url.lastPathComponent
                    return name.hasPrefix("DxO PureRAW") && name.hasSuffix(".app")
                })
            }
        }
        return candidates.sorted { $0.lastPathComponent > $1.lastPathComponent }.first
    }

    static func appName(_ appURL: URL) -> String {
        appURL.deletingPathExtension().lastPathComponent
    }

    static func supportedExtensions(for appURL: URL?) -> Set<String> {
        guard let appURL = appURL,
              let plist = NSDictionary(contentsOf: appURL.appendingPathComponent("Contents/Info.plist")),
              let types = plist["CFBundleDocumentTypes"] as? [[String: Any]] else {
            return fallbackExtensions
        }
        var out = Set<String>()
        for type in types {
            if let extensions = type["CFBundleTypeExtensions"] as? [String] {
                out.formUnion(extensions.map { $0.lowercased() })
            }
        }
        return out.isEmpty ? fallbackExtensions : out
    }

    static func filterSupported(_ urls: [URL], appURL: URL?) -> [URL] {
        let exts = supportedExtensions(for: appURL)
        return urls.filter { url in
            FileManager.default.fileExists(atPath: url.path) && exts.contains(url.pathExtension.lowercased())
        }
    }

    /// Root for optional handoff copies. Default is outside the photo folders and
    /// never inside the library scan path: ~/Pictures/FramePick Handoff.
    static func copyRoot(config: AppConfig) -> URL {
        if !config.pureRawCopyDirectory.isEmpty {
            return URL(fileURLWithPath: (config.pureRawCopyDirectory as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures", isDirectory: true)
            .appendingPathComponent("FramePick Handoff", isDirectory: true)
    }

    static func uniqueDestination(named name: String, in directory: URL) -> URL {
        let fm = FileManager.default
        let first = directory.appendingPathComponent(name)
        if !fm.fileExists(atPath: first.path) { return first }
        let url = URL(fileURLWithPath: name)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var index = 2
        while true {
            let candidate = directory.appendingPathComponent(ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)")
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    /// Copies only the RAW originals into a new batch folder inside root, never
    /// overwriting. XMP sidecars are intentionally not copied. Returns copied URLs
    /// (the paths passed to PureRAW) and failure count.
    static func copyFiles(_ urls: [URL], toRoot root: URL) -> (copied: [URL], failed: Int) {
        let fm = FileManager.default
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let batch = root.appendingPathComponent("handoff-\(formatter.string(from: Date()))-\(UUID().uuidString.prefix(6))", isDirectory: true)
        do { try fm.createDirectory(at: batch, withIntermediateDirectories: true) }
        catch { return ([], urls.count) }
        var copied: [URL] = []
        var failed = 0
        for url in urls {
            let dest = uniqueDestination(named: url.lastPathComponent, in: batch)
            do {
                try fm.copyItem(at: url, to: dest)
                copied.append(dest)
            } catch { failed += 1 }
        }
        if copied.isEmpty { try? fm.removeItem(at: batch) }
        return (copied, failed)
    }
}
