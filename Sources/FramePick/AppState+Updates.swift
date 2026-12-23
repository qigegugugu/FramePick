import Foundation
import AppKit

extension AppState {
    func checkForUpdates(silent: Bool = false) {
        Task { [weak self] in
            do {
                let latest = try await UpdateChecker.fetchLatest()
                let current = UpdateChecker.currentVersion()
                if UpdateChecker.isNewer(latest.version, than: current) {
                    await MainActor.run {
                        let alert = NSAlert()
                        alert.messageText = L10n.t("发现 FramePick 新版本 v\(latest.version)")
                        alert.informativeText = "当前版本：v\(current)。\n点击“打开下载页面”会在浏览器打开 GitHub Releases；下载 DMG 后把 FramePick.app 拖入「应用程序」替换旧版。\n为了安全，不会自动下载或自动覆盖 app。"
                        alert.addButton(withTitle: "打开下载页面")
                        alert.addButton(withTitle: "稍后")
                        if alert.runModal() == .alertFirstButtonReturn {
                            NSWorkspace.shared.open(latest.page)
                        }
                    }
                } else {
                    await MainActor.run {
                        if !silent { self?.setTransferNotice("已是最新版本 v\(current)") }
                    }
                }
            } catch {
                await MainActor.run {
                    if !silent { self?.setTransferNotice("检查更新失败：\(error.localizedDescription)") }
                }
            }
        }
    }

    func toggleAutoCheckUpdates() {
        var cfg = AppConfigStore.shared.config
        cfg.autoCheckUpdates.toggle()
        _ = AppConfigStore.shared.replace(with: cfg)
        objectWillChange.send()
        setTransferNotice(cfg.autoCheckUpdates ? "已开启：启动时检查 GitHub Releases 更新" : "已关闭：启动时自动检查更新（仍可在照片/配置菜单手动检查）")
    }
}
