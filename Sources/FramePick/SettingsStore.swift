import Foundation
import Combine

/// P2-2a: single source of truth for user-adjustable display settings.
/// Persisted fields mirror AppConfigStore. EV/contrast are session-only by design.
final class SettingsStore: ObservableObject {
    @Published var showHistogram: Bool { didSet { scheduleSave() } }
    @Published var showExif: Bool { didSet { scheduleSave() } }
    @Published var showFocusPoint: Bool { didSet { scheduleSave() } }
    @Published var showSidebar: Bool { didSet { scheduleSave() } }
    @Published var showFilmstrip: Bool { didSet { scheduleSave() } }
    @Published var usmEnabled: Bool { didSet { scheduleSave() } }
    @Published var focusPeakingMode: Int { didSet { scheduleSave() } }
    @Published var exposureEV: Double = 0
    @Published var contrastGrade: Int = 0

    private var lastSaved: [String: String] = [:]
    private var isLoading = true
    private var pendingSave: DispatchWorkItem?
    /// Number of actual AppConfigStore writes; exposed for the debounce unit test.
    private(set) var persistCount = 0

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
    private func scheduleSave() {
        guard !isLoading else { return }
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.pendingSave = nil
            self.commitIfChanged()
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    /// Called on app termination and by tests: do not lose the final 250ms window.
    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        commitIfChanged()
    }

    private func commitIfChanged() {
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
        persistCount += 1
        lastSaved = fp
    }
}
