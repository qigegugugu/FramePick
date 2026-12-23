import Foundation
import Combine

/// P2-2a: single source of truth for user-adjustable display settings.
/// Persisted fields mirror AppConfigStore. EV/contrast are session-only by design.
final class SettingsStore: ObservableObject {
    @Published var showHistogram: Bool { didSet { saveIfChanged() } }
    @Published var showExif: Bool { didSet { saveIfChanged() } }
    @Published var showFocusPoint: Bool { didSet { saveIfChanged() } }
    @Published var showSidebar: Bool { didSet { saveIfChanged() } }
    @Published var showFilmstrip: Bool { didSet { saveIfChanged() } }
    @Published var usmEnabled: Bool { didSet { saveIfChanged() } }
    @Published var focusPeakingMode: Int { didSet { saveIfChanged() } }
    @Published var exposureEV: Double = 0
    @Published var contrastGrade: Int = 0

    private var lastSaved: [String: String] = [:]
    private var isLoading = true

    init() {
        let c = AppConfigStore.shared.config
        showHistogram = c.showHistogram
        showExif = c.showExif
        showFocusPoint = c.showFocusPoint
        showSidebar = c.showSidebar
        showFilmstrip = c.showFilmstrip
        usmEnabled = c.usmEnabled
        focusPeakingMode = max(0, min(3, c.focusPeakingMode))
        isLoading = false
        lastSaved = currentFingerprint()
    }

    func reloadFromConfig() {
        let c = AppConfigStore.shared.config
        isLoading = true
        showHistogram = c.showHistogram
        showExif = c.showExif
        showFocusPoint = c.showFocusPoint
        showSidebar = c.showSidebar
        showFilmstrip = c.showFilmstrip
        usmEnabled = c.usmEnabled
        focusPeakingMode = max(0, min(3, c.focusPeakingMode))
        isLoading = false
        lastSaved = currentFingerprint()
    }

    private func value(_ v: Bool) -> String { v ? "1" : "0" }
    private func currentFingerprint() -> [String: String] {
        ["h": value(showHistogram), "e": value(showExif), "f": value(showFocusPoint),
         "s": value(showSidebar), "l": value(showFilmstrip), "u": value(usmEnabled),
         "p": String(focusPeakingMode)]
    }
    private func saveIfChanged() {
        guard !isLoading else { return }
        let fp = currentFingerprint()
        guard fp != lastSaved else { return }
        var c = AppConfigStore.shared.config
        c.showHistogram = showHistogram
        c.showExif = showExif
        c.showFocusPoint = showFocusPoint
        c.showSidebar = showSidebar
        c.showFilmstrip = showFilmstrip
        c.usmEnabled = usmEnabled
        c.focusPeakingMode = max(0, min(3, focusPeakingMode))
        _ = AppConfigStore.shared.replace(with: c)
        lastSaved = fp
    }
}
