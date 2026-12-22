import Foundation

// Mark actions (pick/reject/colour shortcuts + flag/colour filter setters) extracted
// from AppState.swift into an extension to keep the core state file smaller.
extension AppState {
    func togglePick(for url: URL? = nil) {
        guard let target = url ?? currentURL else { return }
        setFlag(flags[target.path] == .pick ? nil : .pick, for: target)
    }

    func toggleReject(for url: URL? = nil) {
        guard let target = url ?? currentURL else { return }
        setFlag(flags[target.path] == .reject ? nil : .reject, for: target)
    }

    func clearFlag(for url: URL? = nil) {
        guard let target = url ?? currentURL else { return }
        setFlag(nil, for: target)
    }

    /// Adobe-compatible colour label (xmp:Label). Pressing the same colour again clears it.
    func setColorLabel(_ value: ColorLabel?, for url: URL? = nil) {
        guard let target = url ?? currentURL else { return }
        if colors[target.path] == value { return }
        marksStore.markColorTouched(target.path)
        if let value = value { colors[target.path] = value } else { colors.removeValue(forKey: target.path) }
        xmpCoordinator.persistMarks(for: target)
        xmpCoordinator.refreshVisibilityIfNeeded(for: target)
    }

    func toggleColorLabel(_ value: ColorLabel, for url: URL? = nil) {
        guard let target = url ?? currentURL else { return }
        setColorLabel(colors[target.path] == value ? nil : value, for: target)
    }

    /// Single-hand marking keys while the canvas is focused:
    /// P = pick, X = reject, U = clear flag, R/Y/G/B/V = red/yellow/green/blue/violet
    /// (pressing the active colour again clears it). Returns true if the key was consumed.
    func handleMarkKey(_ key: String) -> Bool {
        guard currentURL != nil else { return false }
        switch key {
        case "p": togglePick(); return true
        case "x": toggleReject(); return true
        case "u": clearFlag(); return true
        case "r": toggleColorLabel(.red); return true
        case "y": toggleColorLabel(.yellow); return true
        case "g": toggleColorLabel(.green); return true
        case "b": toggleColorLabel(.blue); return true
        case "v": toggleColorLabel(.purple); return true
        default: return false
        }
    }

    func setFlagFilter(_ value: FlagFilter) {
        guard value != flagFilter else { return }
        let keep = currentURL
        flagFilter = value
        rebuildFilteredFiles(prefer: keep)
    }

    func setColorFilter(_ value: ColorFilter) {
        guard value != colorFilter else { return }
        let keep = currentURL
        colorFilter = value
        rebuildFilteredFiles(prefer: keep)
    }

    func clearAllFilters() {
        guard hasActiveFilter else { return }
        let keep = currentURL
        ratingFilter = 0
        flagFilter = .all
        colorFilter = .all
        rebuildFilteredFiles(prefer: keep)
    }

    // MARK: - Marks API compatibility (state and XMP persistence live in MarksStore/XMPCoordinator)

    func rating(for url: URL?) -> Int {
        guard let url = url else { return 0 }
        return ratings[url.path] ?? 0
    }

    var currentRating: Int {
        rating(for: currentURL)
    }

    func flag(for url: URL?) -> PhotoFlag? {
        guard let url = url else { return nil }
        return flags[url.path]
    }

    func colorLabel(for url: URL?) -> ColorLabel? {
        guard let url = url else { return nil }
        return colors[url.path]
    }

    var currentFlag: PhotoFlag? { flag(for: currentURL) }
    var currentColorLabel: ColorLabel? { colorLabel(for: currentURL) }

    func setRating(_ value: Int, for url: URL? = nil) {
        guard let target = url ?? currentURL else { return }
        xmpCoordinator.setRating(value, for: target)
    }

    func setFlag(_ value: PhotoFlag?, for url: URL? = nil) {
        guard let target = url ?? currentURL else { return }
        xmpCoordinator.setFlag(value, for: target)
    }

    /// Changes the star filter (0 = all, 1...5 = at least N stars). Non-destructive.
    func setRatingFilter(_ value: Int) {
        let clamped = max(0, min(5, value))
        guard clamped != ratingFilter else { return }
        let keep = currentURL
        ratingFilter = clamped
        rebuildFilteredFiles(prefer: keep)
    }


}
