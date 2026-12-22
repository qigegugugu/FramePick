import Foundation

/// Gate 5A: Release build must contain zero YUZE_* literals. Every former environment
/// key is now a compile-time enum token; the actual key text exists only inside
/// `#if DEBUG || FRAMEPICK_INTERNAL_TESTING` in this file.
enum TestHookKey: Int {
    case autotest, autotestImportConfig, autotestPickerRequest, autotestScanBench
    case autoClose, clip, compareZoom, empty, focus, focusNoSystem, focusTiming, folder
    case gpuFitPixel, gpuTiming, gpuWorkers, lanes, noFilm, raw, resizeWindow
    case showFileManager, showFolderPicker, showXmpSync, startCompare, startCompareIndices
    case startContrast, startEv, testToast, trace, zoomStart
}

enum TestHooks {
#if DEBUG || FRAMEPICK_INTERNAL_TESTING
    private static let keyNames: [TestHookKey: String] = [
        .autotest: "YUZE_AUTOTEST", .autotestImportConfig: "YUZE_AUTOTEST_IMPORT_CONFIG",
        .autotestPickerRequest: "YUZE_AUTOTEST_PICKER_REQUEST", .autotestScanBench: "YUZE_AUTOTEST_SCAN_BENCH",
        .autoClose: "YUZE_AUTO_CLOSE", .clip: "YUZE_CLIP", .compareZoom: "YUZE_COMPARE_ZOOM",
        .empty: "YUZE_EMPTY", .focus: "YUZE_FOCUS", .focusNoSystem: "YUZE_FOCUS_NO_SYSTEM",
        .focusTiming: "YUZE_FOCUS_TIMING", .folder: "YUZE_FOLDER", .gpuFitPixel: "YUZE_GPU_FIT_PIXEL",
        .gpuTiming: "YUZE_GPU_TIMING", .gpuWorkers: "YUZE_GPU_WORKERS", .lanes: "YUZE_LANES",
        .noFilm: "YUZE_NO_FILM", .raw: "YUZE_RAW", .resizeWindow: "YUZE_RESIZE_WINDOW",
        .showFileManager: "YUZE_SHOW_FILE_MANAGER", .showFolderPicker: "YUZE_SHOW_FOLDER_PICKER",
        .showXmpSync: "YUZE_SHOW_XMP_SYNC", .startCompare: "YUZE_START_COMPARE",
        .startCompareIndices: "YUZE_START_COMPARE_INDICES", .startContrast: "YUZE_START_CONTRAST",
        .startEv: "YUZE_START_EV", .testToast: "YUZE_TEST_TOAST", .trace: "YUZE_TRACE",
        .zoomStart: "YUZE_ZOOM_START"
    ]
    static func env(_ key: TestHookKey) -> String? {
        guard let name = keyNames[key] else { return nil }
        return ProcessInfo.processInfo.environment[name]
    }
    /// Trace is opt-in even in InternalTest; strip absolute-path tokens to basenames.
    static func sanitizeTrace(_ message: String) -> String {
        guard let re = try? NSRegularExpression(pattern: "/[^\\s]+") else { return message }
        let ns = message as NSString
        let matches = re.matches(in: message, range: NSRange(location: 0, length: ns.length)).reversed()
        var out = message
        for m in matches {
            let token = ns.substring(with: m.range)
            let base = (token as NSString).lastPathComponent
            out = (out as NSString).replacingCharacters(in: m.range, with: base)
        }
        return out
    }
#else
    static func env(_ key: TestHookKey) -> String? { nil }
    static func sanitizeTrace(_ message: String) -> String { message }
#endif
}
