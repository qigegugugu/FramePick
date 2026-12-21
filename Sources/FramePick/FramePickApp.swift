import SwiftUI
import AppKit
import Darwin

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let topBarMonitor = TopBarMonitor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        topBarMonitor.install()
    }

    /// Avoid a libomp/libraw teardown crash when background decodes are still alive:
    /// cancel pending work, give tiny atomic writes a moment, then leave via _exit(0).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppState.shared?.prepareToQuit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            Darwin._exit(0)
        }
        return .terminateCancel
    }

    /// Single-window tool: closing the red button quits instead of leaving a dead Dock icon.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    /// If the app is still running without a visible window (e.g. hidden), clicking the
    /// Dock icon brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            if let window = sender.windows.first(where: { $0.canBecomeMain }) {
                window.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }
}

@main
struct FramePickApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(state)
                .environmentObject(state.viewer)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: AppConfigStore.shared.config.windowWidth,
                     height: AppConfigStore.shared.config.windowHeight)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开文件夹…") {
                    state.requestSourceFolderPicker()
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("撤销上一步文件操作") {
                    Task { await state.undoLastFileOperation() }
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!state.canUndoFileOp)
            }
            CommandGroup(replacing: .pasteboard) {
                Button("全选照片") {
                    state.selectAllForActions()
                }
                .keyboardShortcut("a", modifiers: .command)
                .disabled(state.files.isEmpty)
            }
            CommandMenu("照片") {
                Button("连拍分组审阅…") { state.openBurstReview() }
                    .disabled(!AppConfigStore.shared.config.enableBurstGrouping)
                Divider()
                Menu("发送到 DxO PureRAW") {
                    Button("当前照片 · 原文件") { state.sendCurrentToPureRaw(copy: false) }
                    Button("当前照片 · 副本（原片不动）") { state.sendCurrentToPureRaw(copy: true) }
                    Divider()
                    Button("所有保留（Pick）· 原文件") { state.sendPickedToPureRaw(copy: false) }
                    Button("所有保留（Pick）· 副本（原片不动）") { state.sendPickedToPureRaw(copy: true) }
                }
                Divider()
                Button("在 Finder 中显示 DxO PureRAW 副本目录") { state.revealPureRawCopyDirectory() }
            }
            CommandGroup(replacing: .help) {
                Button("键盘快捷键…") { state.showShortcuts = true }
                    .keyboardShortcut("/", modifiers: .command)
            }
            CommandMenu("配置") {
                Button(AppConfigStore.shared.config.enableBurstGrouping ? "✓ 启用连拍分组（EXIF + 相似度）" : "启用连拍分组（EXIF + 相似度）") {
                    state.toggleBurstGrouping()
                }
                Button(AppConfigStore.shared.config.autoCheckUpdates ? "✓ 启动时检查更新" : "启动时检查更新") {
                    state.toggleAutoCheckUpdates()
                }
                Button("检查更新…") { state.checkForUpdates() }
                Button(AppConfigStore.shared.config.preferFinalNonBayer ? "✓ 高质量优先（直出最终 RAW，无占位/低清中间图）" : "高质量优先（直出最终 RAW，无占位/低清中间图）") {
                    state.togglePreferFinalNonBayer()
                }
                Button(AppConfigStore.shared.config.followFocusWhenZoomed ? "✓ 放大切图跟随对焦点" : "放大切图跟随对焦点") {
                    state.toggleFollowFocusWhenZoomed()
                }
                Divider()
                Button("恢复默认界面与设置…") { state.resetInterfaceAndSettingsToDefaults() }
                Divider()
                Button("导出配置…") { state.chooseExportConfig() }
                Button("导入配置…") { state.chooseImportConfig() }
                Divider()
                Button(AppConfigStore.shared.config.showApproxFocusGrid ? "✓ 显示近似对焦网格（Nikon AFPointsUsed 估算）" : "显示近似对焦网格（Nikon AFPointsUsed 估算）") {
                    state.toggleApproxFocusGrid()
                }
                Button("清空磁盘缩略图缓存") { state.clearThumbnailDiskCache() }
                Button("在 Finder 中显示 DxO PureRAW 副本目录") { state.revealPureRawCopyDirectory() }
                Button("在 Finder 中显示配置目录") {
                    let dir = AppConfigStore.supportDirectory
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([AppConfigStore.configURL])
                }
            }
        }
    }
}
