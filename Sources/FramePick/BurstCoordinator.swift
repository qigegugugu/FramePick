import Foundation
import Combine
import CoreGraphics

/// v0.42: preview-first burst grouping. Detection uses EXIF capture time + camera +
/// pixel similarity; applying marks requires explicit user confirmation in the review
/// sheet. Never deletes/trashes files; only writes pick/reject flags (undoable).
@MainActor
final class BurstCoordinator: ObservableObject {
    @Published var groups: [SmartBurstGroup] = []
    @Published var scanning = false
    @Published var lastScanNote = ""
    @Published private(set) var canUndo = false
    private var undoFlags: [(url: URL, flag: String)] = []
    private var scanGeneration = 0
    weak var host: AppState?

    var isEnabled: Bool { AppConfigStore.shared.config.enableBurstGrouping }

    func scan() async {
        guard let host = host else { return }
        guard isEnabled else {
            groups = []; lastScanNote = "连拍分组已关闭（可在「配置」菜单开启）"; scanning = false; return
        }
        scanning = true
        scanGeneration &+= 1
        let myGen = scanGeneration
        lastScanNote = "正在读取拍摄时间并比较相邻画面…"
        let files = host.files
        let maxSize = AppConfigStore.shared.config.burstMaxSize
        let result = await BurstDetector.detect(urls: files, maxSize: maxSize,
                                                fastFingerprint: { BurstDetector.fastFingerprint(for: $0) }) { url in
            await host.thumbnail(for: url, maxPixel: 64)
        }
        guard self.host != nil, myGen == scanGeneration else { if myGen == scanGeneration { scanning = false }; return }
        groups = result
        scanning = false
        if result.isEmpty {
            lastScanNote = "没有发现可信的连拍组：需要相同相机、EXIF 拍摄时间相近且有可比较缩略图的照片；缺少拍摄时间的照片不会自动分组。"
        } else {
            lastScanNote = "发现 \(result.count) 组连拍 / 共 \(result.reduce(0) { $0 + $1.count }) 张；请逐组确认保留哪一张。不会自动删除文件。"
        }
    }

    /// Applies explicit user choice: keep one Pick, mark all other group members Reject.
    /// Only XMP flags are changed; original ratings/colors untouched; no file deletion.
    func applyKeep(in group: SmartBurstGroup, keep: URL) {
        guard let host = host, isEnabled, group.urls.contains(where: { $0.path == keep.path }) else { return }
        undoFlags = group.urls.map { ($0, host.flags[$0.path]?.rawValue ?? "") }
        for url in group.urls {
            host.setFlag(url.path == keep.path ? .pick : .reject, for: url)
        }
        canUndo = true
        host.setTransferNotice("连拍组已打组：保留 \(keep.lastPathComponent)，其余 \(group.count - 1) 张标为拒绝（未删除；可撤销本次打组）")
    }

    func undoLastGroupMark() {
        guard let host = host, canUndo else { return }
        for entry in undoFlags {
            let flag = entry.flag.isEmpty ? nil : PhotoFlag(rawValue: entry.flag)
            host.setFlag(flag, for: entry.url)
        }
        undoFlags = []
        canUndo = false
        host.setTransferNotice("已撤销上次连拍打组标记（恢复打组前的旗标）")
    }

    func cancelScan() { scanGeneration &+= 1; scanning = false }
    func clear() { cancelScan(); groups = []; undoFlags = []; canUndo = false; lastScanNote = "" }
}
