import Foundation
import AppKit

/// Config export/import/cache management kept in a small extension so the central
/// state file is not enlarged further. All methods are explicit user actions.
extension AppState {
    @discardableResult
    func exportConfig(to url: URL) -> String? {
        do {
            let data = try AppConfigStore.shared.exportData()
            try data.write(to: url, options: .atomic)
            setTransferNotice("已导出配置 → \(url.lastPathComponent)")
            return nil
        } catch {
            setTransferNotice("导出配置失败：\(error.localizedDescription)")
            return error.localizedDescription
        }
    }

    /// Validates then applies a JSON config; returns error message on failure. Does
    /// not touch ratings/flags/colours (they live in XMP sidecars). Cache mode takes
    /// effect immediately for this folder; window size applies to new windows/next launch.
    @discardableResult
    func importConfig(from url: URL) -> String? {
        do {
            let data = try Data(contentsOf: url)
            let cfg = try AppConfigStore.shared.importJSON(data)
            CacheLocation.shared.configure(config: cfg, projectFolder: folderURL)
            applyInterfaceSettingsFromConfig()
            burstCoordinator.clear()
            objectWillChange.send()
            let notice = AppConfigStore.shared.takePendingConfigNotice()
            setTransferNotice(notice ?? "已导入配置：默认筛选 \(cfg.defaultSelectionFilter.rating)★ / \(cfg.defaultSelectionFilter.flag.title) / 缓存 \(cfg.cacheMode.title) / ExifTool \(cfg.exifToolStrategy.title)")
            return nil
        } catch {
            let message = "导入配置失败：\(error.localizedDescription)"
            setTransferNotice(message)
            return message
        }
    }

    func chooseExportConfig() {
        let panel = NSSavePanel()
        panel.title = "导出 FramePick 配置"
        panel.nameFieldStringValue = "FramePick-config.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = exportConfig(to: url)
    }

    func chooseImportConfig() {
        let panel = NSOpenPanel()
        panel.title = "导入 FramePick 配置"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = importConfig(from: url)
    }

    func clearThumbnailDiskCache() {
        let cleared = CacheLocation.shared.clearDiskCache()
        setTransferNotice(cleared ? "已清空磁盘缩略图缓存；再次浏览会按需重建" : "当前缓存为内存模式或磁盘缓存为空，无需清理")
    }
}

extension AppState {
    /// Toggle approximate Nikon grid display; persisted in config. Real X/Y focus
    /// points and the focus box for Sony/Canon/Fuji/Panasonic/OM are unaffected.
    func toggleApproxFocusGrid() {
        var cfg = AppConfigStore.shared.config
        cfg.showApproxFocusGrid.toggle()
        _ = AppConfigStore.shared.replace(with: cfg)
        objectWillChange.send()
        setTransferNotice(cfg.showApproxFocusGrid ? "已开启近似对焦网格显示" : "已关闭近似网格显示；底栏显示「焦点≈已隐藏」，真实 X/Y 对焦点仍正常显示")
    }
}

extension AppState {
    func revealPureRawCopyDirectory() {
        let root = PureRawHandoff.copyRoot(config: AppConfigStore.shared.config)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([root])
    }
}
