import Foundation
import AppKit

/// On-demand DxO PureRAW handoff (v0.41). Only passes RAW URLs to PureRAW via
/// LaunchServices; never edits RAW or writes XMP, never starts PureRAW processing.
extension AppState {
    func sendCurrentToPureRaw(copy: Bool) {
        guard let url = currentURL else { setTransferNotice("当前没有照片"); return }
        sendToPureRaw([url], copy: copy)
    }

    func sendPickedToPureRaw(copy: Bool) {
        let picks = files.filter { flags[$0.path] == .pick }
        guard !picks.isEmpty else {
            setTransferNotice("没有已保留（Pick）的 RAW：先按 P 标记要交给 PureRAW 的照片")
            return
        }
        sendToPureRaw(picks, copy: copy)
    }

    /// UI / selftest entry point. `copy == false` hands the original RAW paths to
    /// PureRAW; `copy == true` copies RAW files into a timestamped batch folder under
    /// ~/Pictures/FramePick Handoff first (original folders untouched).
    func sendToPureRaw(_ urls: [URL], copy: Bool) {
        guard !urls.isEmpty else { return }
        guard let appURL = PureRawHandoff.findApplication() else {
            setTransferNotice("未找到 DxO PureRAW：请安装 PureRAW 6+，或设置 FRAMEPICK_PURERAW_APP 指向应用")
            return
        }
        let supported = PureRawHandoff.filterSupported(urls, appURL: appURL)
        let skipped = urls.count - supported.count
        guard !supported.isEmpty else {
            setTransferNotice("没有可发送给 DxO PureRAW 的 RAW（已跳过 XMP / 不支持的格式）")
            return
        }
        let appLabel = PureRawHandoff.appName(appURL)
        if !copy {
            launchInPureRaw(supported, appURL: appURL, appLabel: appLabel,
                            skipped: skipped, modeLabel: "原文件", copyRoot: nil)
            return
        }
        let root = PureRawHandoff.copyRoot(config: AppConfigStore.shared.config)
        setTransferNotice("正在复制 \(supported.count) 张 RAW 到 PureRAW 工作副本…")
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                PureRawHandoff.copyFiles(supported, toRoot: root)
            }.value
            guard let self = self else { return }
            guard !result.copied.isEmpty else {
                self.setTransferNotice("复制 PureRAW 副本失败（\(result.failed) 张）；原照片未改动")
                return
            }
            self.launchInPureRaw(result.copied, appURL: appURL, appLabel: appLabel,
                                 skipped: skipped + result.failed, modeLabel: "副本",
                                 copyRoot: root, copiedCount: result.copied.count,
                                 copyFailed: result.failed)
        }
    }

    private func launchInPureRaw(_ urls: [URL], appURL: URL, appLabel: String, skipped: Int,
                                 modeLabel: String, copyRoot: URL?, copiedCount: Int? = nil,
                                 copyFailed: Int = 0) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: config) { [weak self] _, error in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if let error = error {
                    self.setTransferNotice("启动 DxO PureRAW 失败：\(error.localizedDescription)")
                    return
                }
                let count = copiedCount ?? urls.count
                var notice = "已发送 \(count) 张\(modeLabel)到 \(appLabel)；请在 PureRAW 中确认并开始处理"
                if skipped > 0 { notice += "（跳过 \(skipped) 张）" }
                if let root = copyRoot {
                    let rootLabel = (root.path as NSString).abbreviatingWithTildeInPath
                    notice += "。副本目录：\(rootLabel)"
                }
                self.setTransferNotice(notice)
            }
        }
    }
}
