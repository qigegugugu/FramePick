import Foundation
import Combine

/// Real child store migration (v0.37; boundary reviewed v0.40): ratings/pick-reject
/// flags/colour labels and the known-sidecar set are owned here, not by AppState.
/// This type is deliberately a pure in-memory store (apply/rename/remove/snapshot of
/// state); host-aware mark commands + sidecar persistence/visibility live in
/// XMPCoordinator, and serialized disk writes live in XMPWriteCoordinator.
@MainActor
final class MarksStore: ObservableObject {
    @Published var ratings: [String: Int] = [:]
    @Published var flags: [String: PhotoFlag] = [:]
    @Published var colors: [String: ColorLabel] = [:]
    var knownSidecars: Set<String> = []
    private var touchedRatings: Set<String> = []
    private var touchedFlags: Set<String> = []
    private var touchedColors: Set<String> = []

    func marks(for path: String) -> PhotoMarks {
        PhotoMarks(rating: ratings[path] ?? 0, flag: flags[path], color: colors[path])
    }

    func marks(for url: URL?) -> PhotoMarks {
        guard let url = url else { return PhotoMarks() }
        return marks(for: url.path)
    }
    func rating(for url: URL?) -> Int { guard let url = url else { return 0 }; return ratings[url.path] ?? 0 }
    func flag(for url: URL?) -> PhotoFlag? { guard let url = url else { return nil }; return flags[url.path] }
    func colorLabel(for url: URL?) -> ColorLabel? { guard let url = url else { return nil }; return colors[url.path] }

    func reset() {
        ratings = [:]
        flags = [:]
        colors = [:]
        knownSidecars = []
        touchedRatings = []; touchedFlags = []; touchedColors = []
    }

    func markRatingTouched(_ path: String) { touchedRatings.insert(path) }
    func markFlagTouched(_ path: String) { touchedFlags.insert(path) }
    func markColorTouched(_ path: String) { touchedColors.insert(path) }

    /// Fills only missing entries from XMP readback: in-memory marks the user changed
    /// meanwhile win. Records which files actually had a sidecar on disk.
    func applyLoaded(_ loaded: [String: PhotoMarks]) {
        knownSidecars = Set(loaded.keys)
        for (key, marks) in loaded {
            // User edits while loadRatings is in flight win; clearing a flag/color
            // removes the key, so use tombstones instead of a nil check.
            if !touchedRatings.contains(key), ratings[key] == nil { ratings[key] = marks.rating }
            if !touchedFlags.contains(key), flags[key] == nil, let flag = marks.flag { flags[key] = flag }
            if !touchedColors.contains(key), colors[key] == nil, let color = marks.color { colors[key] = color }
        }
    }

    func markSidecarKnown(_ path: String) { knownSidecars.insert(path) }

    /// Move all metadata keys for a renamed photo (oldPath → newPath).
    func renamePath(from oldPath: String, to newPath: String) {
        if let r = ratings.removeValue(forKey: oldPath) { ratings[newPath] = r }
        if let f = flags.removeValue(forKey: oldPath) { flags[newPath] = f }
        if let c = colors.removeValue(forKey: oldPath) { colors[newPath] = c }
        if knownSidecars.remove(oldPath) != nil { knownSidecars.insert(newPath) }
    }

    func remove(paths: Set<String>) {
        for p in paths { ratings[p] = nil; flags[p] = nil; colors[p] = nil; knownSidecars.remove(p) }
    }
}
