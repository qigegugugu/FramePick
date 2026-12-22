import Foundation

/// Gate P2-1f: only titled, non-panel, visible, non-minimized main windows count as
/// competing main windows. FolderPicker/FileManagement/Shortcuts/tooltips (NSPanel or
/// non-titled popups) must not disable prefetch for the real main window.
enum PrefetchWindowPolicy {
    static func isMainWindow(isPanel: Bool, isVisible: Bool, isMiniaturized: Bool, isTitled: Bool) -> Bool {
        !isPanel && isVisible && !isMiniaturized && isTitled
    }
    static func shouldPrefetch(appActive: Bool, mainWindowCount: Int) -> Bool {
        appActive && mainWindowCount <= 1
    }
}
