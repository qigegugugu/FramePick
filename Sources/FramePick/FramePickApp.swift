import SwiftUI
import AppKit
import Darwin

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let topBarMonitor = TopBarMonitor()
    private var terminationInProgress = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        topBarMonitor.install()
    }

    /// Gate 2: ordinary NSApplication termination after cooperative task cancellation.
    /// If a transfer is active, ask before cancelling it. The async preparation
    /// cancels+awaits tasks and flushes XMP, then replies normally (no _exit).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppState.shared?.settings.flush()
        guard let state = AppState.shared else { return .terminateNow }
        if terminationInProgress { return .terminateCancel }
        if state.isTransferActive {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.t("正在复制/移动照片，仍要退出？")
            alert.informativeText = "退出会取消传输；当前项目会在取消点完成，已经复制/移动的项目保留，可用撤销记录恢复（本次会话内）。"
            alert.addButton(withTitle: "取消传输并退出")
            alert.addButton(withTitle: "继续等待")
            guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        }
        terminationInProgress = true
        Task { @MainActor in
            await state.prepareToQuitAsync()
            if let message = state.quitFlushFailureMessage {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = L10n.t("退出前收尾未完成")
                alert.informativeText = message + "\n默认返回应用稍后重试；也可以仍然退出。"
                alert.addButton(withTitle: "返回应用")
                alert.addButton(withTitle: "仍然退出")
                if alert.runModal() == .alertFirstButtonReturn {
                    self.terminationInProgress = false
                    NSApp.reply(toApplicationShouldTerminate: false)
                    return
                }
            }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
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
                .environmentObject(state.settings)
                .environmentObject(state.marksStore)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: AppConfigStore.shared.config.windowWidth,
                     height: AppConfigStore.shared.config.windowHeight)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L10n.t("打开文件夹…")) {
                    state.requestSourceFolderPicker()
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(replacing: .undoRedo) {
                Button(L10n.t("撤销上一步文件操作")) {
                    Task { await state.undoLastFileOperation() }
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!state.canUndoFileOp)
            }
            CommandGroup(replacing: .pasteboard) {
                Button(L10n.t("全选照片")) {
                    state.selectAllForActions()
                }
                .keyboardShortcut("a", modifiers: .command)
                .disabled(state.files.isEmpty)
            }
            CommandMenu(L10n.t("照片")) {
                Button(L10n.t("连拍分组审阅…")) { state.openBurstReview() }
                    .disabled(!AppConfigStore.shared.config.enableBurstGrouping)
                Divider()
                Menu(L10n.t("发送到 DxO PureRAW")) {
                    Button(L10n.t("当前照片 · 原文件")) { state.sendCurrentToPureRaw(copy: false) }
                    Button(L10n.t("当前照片 · 副本（原片不动）")) { state.sendCurrentToPureRaw(copy: true) }
                    Divider()
                    Button(L10n.t("所有保留（Pick）· 原文件")) { state.sendPickedToPureRaw(copy: false) }
                    Button(L10n.t("所有保留（Pick）· 副本（原片不动）")) { state.sendPickedToPureRaw(copy: true) }
                }
                Divider()
                Button(L10n.t("在 Finder 中显示 DxO PureRAW 副本目录")) { state.revealPureRawCopyDirectory() }
            }
            CommandGroup(replacing: .help) {
                Button(L10n.t("键盘快捷键…")) { state.showShortcuts = true }
                    .keyboardShortcut("/", modifiers: .command)
            }
            CommandMenu(L10n.t("配置")) {
                Button(AppConfigStore.shared.config.enableBurstGrouping ? "✓ 启用连拍分组（EXIF + 相似度）" : "启用连拍分组（EXIF + 相似度）") {
                    state.toggleBurstGrouping()
                }
                Button(AppConfigStore.shared.config.autoCheckUpdates ? "✓ 启动时检查更新" : "启动时检查更新") {
                    state.toggleAutoCheckUpdates()
                }
                Button(L10n.t("检查更新…")) { state.checkForUpdates() }
                Button(AppConfigStore.shared.config.preferFinalNonBayer ? "✓ 高质量优先（直出最终 RAW，无占位/低清中间图）" : "高质量优先（直出最终 RAW，无占位/低清中间图）") {
                    state.togglePreferFinalNonBayer()
                }
                Button(AppConfigStore.shared.config.followFocusWhenZoomed ? "✓ 放大切图跟随对焦点" : "放大切图跟随对焦点") {
                    state.toggleFollowFocusWhenZoomed()
                }
                Divider()
                Button(L10n.t("恢复默认界面与设置…")) { state.resetInterfaceAndSettingsToDefaults() }
                Divider()
                Button(L10n.t("导出配置…")) { state.chooseExportConfig() }
                Button(L10n.t("导入配置…")) { state.chooseImportConfig() }
                Divider()
                Button(AppConfigStore.shared.config.showApproxFocusGrid ? "✓ 显示近似对焦网格（Nikon AFPointsUsed 估算）" : "显示近似对焦网格（Nikon AFPointsUsed 估算）") {
                    state.toggleApproxFocusGrid()
                }
                Button(L10n.t("清空磁盘缩略图缓存")) { state.clearThumbnailDiskCache() }
                Button(L10n.t("在 Finder 中显示 DxO PureRAW 副本目录")) { state.revealPureRawCopyDirectory() }
                Button(L10n.t("在 Finder 中显示配置目录")) {
                    let dir = AppConfigStore.supportDirectory
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([AppConfigStore.configURL])
                }
            }
        }
    }
}
