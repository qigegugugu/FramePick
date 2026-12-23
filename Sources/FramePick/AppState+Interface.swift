import Foundation
import AppKit

extension AppState {
    /// Restores persisted UI toggles saved in AppConfig. Called once during AppState
    /// init before folder loading; environment overrides in bootstrap still win.
    func applyInterfaceSettingsFromConfig() {
        let c = AppConfigStore.shared.config
        showHistogram = c.showHistogram
        showExif = c.showExif
        showFocusPoint = c.showFocusPoint
        showSidebar = c.showSidebar
        showFilmstrip = c.showFilmstrip
        usmEnabled = c.usmEnabled
        focusPeakingMode = max(0, min(3, c.focusPeakingMode))
    }

    var interfaceFingerprint: String {
        "\(showHistogram)|\(showExif)|\(showFocusPoint)|\(showSidebar)|\(showFilmstrip)|\(usmEnabled)|\(focusPeakingMode)"
    }

    /// Saves current interface choices whenever the user toggles panels/tools so the
    /// next launch opens with the same UI (instead of resetting to defaults).
    func persistInterfaceSettings() {
        var c = AppConfigStore.shared.config
        c.showHistogram = showHistogram
        c.showExif = showExif
        c.showFocusPoint = showFocusPoint
        c.showSidebar = showSidebar
        c.showFilmstrip = showFilmstrip
        c.usmEnabled = usmEnabled
        c.focusPeakingMode = max(0, min(3, focusPeakingMode))
        _ = AppConfigStore.shared.replace(with: c)
    }

    func toggleBurstGrouping() {
        var c = AppConfigStore.shared.config
        c.enableBurstGrouping.toggle()
        _ = AppConfigStore.shared.replace(with: c)
        burstCoordinator.groups = []
        if !c.enableBurstGrouping { burstCoordinator.clear() }
        objectWillChange.send()
        setTransferNotice(c.enableBurstGrouping ? "已开启连拍分组（EXIF 拍摄时间 + 画面相似度）" : "已关闭连拍分组；不会自动分组或改动旗标")
    }

    func openBurstReview() {
        guard AppConfigStore.shared.config.enableBurstGrouping else {
            setTransferNotice("连拍分组已关闭；请在「配置」菜单开启后再使用")
            return
        }
        showBurstReview = true
        Task { await burstCoordinator.scan() }
    }

    /// Confirms resetting interface + settings to defaults. Does not delete photos,
    /// XMP marks, caches, or user files.
    func resetInterfaceAndSettingsToDefaults() {
        let alert = NSAlert()
        alert.messageText = L10n.t("恢复默认界面与设置？")
        alert.informativeText = "将重置面板显示（侧栏/胶片条/直方图/EXIF/焦点/USM/峰值）、窗口尺寸、默认筛选、缓存模式、连拍分组开关与更新检查设置。\n不会删除照片、XMP 评分/旗标/颜色或缓存文件。"
        alert.addButton(withTitle: "恢复默认")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        _ = AppConfigStore.shared.resetToDefaults()
        applyInterfaceSettingsFromConfig()
        burstCoordinator.clear()
        CacheLocation.shared.configure(config: AppConfigStore.shared.config, projectFolder: folderURL)
        objectWillChange.send()
        setTransferNotice("已恢复默认界面与设置（照片与 XMP 未改动）")
    }
}

extension AppState {
    func togglePreferFinalNonBayer() {
        var c = AppConfigStore.shared.config
        c.preferFinalNonBayer.toggle()
        _ = AppConfigStore.shared.replace(with: c)
        objectWillChange.send()
        setTransferNotice(c.preferFinalNonBayer ? "已开启高质量优先：RAF 等非 Bayer 跳过长占位，Bayer 稳定缩放直接等最终 full RAW；相邻非 Bayer 最终纹理后台预取" : "已关闭高质量优先：恢复预览占位/2560 zoom 预览后替换最终 RAW")
    }
}

extension AppState {
    var followFocusWhenZoomed: Bool { AppConfigStore.shared.config.followFocusWhenZoomed }

    func toggleFollowFocusWhenZoomed() {
        var c = AppConfigStore.shared.config
        c.followFocusWhenZoomed.toggle()
        _ = AppConfigStore.shared.replace(with: c)
        objectWillChange.send()
        setTransferNotice(c.followFocusWhenZoomed ? "已开启：放大状态下切图自动以对焦点为中心（无对焦点则保持原位置）" : "已关闭：放大状态下切图保持当前视口位置")
    }
}
