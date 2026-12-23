import Foundation
import Combine

/// Real child store migration (v0.39; boundary reviewed v0.40): owns the XMP sync
/// assistant state (scan results, conflicts, pending action, last result, busy/status),
/// sidecar scanning/readback/write logic AND host-aware mark application helpers
/// (setRating/setFlag/persistMarks/refreshVisibilityIfNeeded/loadRatings/marksSnapshot/
/// emptyFilterMessage). MarksStore stays a pure in-memory store without AppState/filter
/// dependencies; XMPWriteCoordinator remains the serialized debounced disk writer.
/// Moving host-aware mark commands into MarksStore would require injecting UI/filter
/// callbacks there and is intentionally deferred (recorded in docs §16.2).
@MainActor
final class XMPCoordinator: ObservableObject {
    enum PendingAction: Equatable { case readBack, writeMemory }

    @Published var files: [URL] = []
    @Published var existingCount = 0
    @Published var conflicts: [XMPConflict] = []
    @Published var scanning = false
    @Published var busy = false
    @Published var status = "准备扫描当前文件夹"
    @Published var pendingAction: PendingAction?
    @Published var lastResult = ""

    let marksStore: MarksStore
    weak var host: AppState?
    private var xmpErrorObserver: NSObjectProtocol?
    private var loadRatingsTask: Task<Void, Never>?

    init(marksStore: MarksStore) {
        self.marksStore = marksStore
        xmpErrorObserver = NotificationCenter.default.addObserver(forName: .xmpWriteFailed, object: nil, queue: .main) { [weak self] note in
            let message = note.userInfo?["message"] as? String ?? "未知错误"
            let path = note.userInfo?["path"] as? String ?? ""
            Task { @MainActor [weak self] in
                self?.host?.setTransferNotice(ErrorCopy.xmpFailure(path: path, message: message))
            }
        }
    }

    // MARK: - Sidecar loading / persistence

    static func marksSnapshot(for files: [URL], marksStore: MarksStore) -> [String: PhotoMarks] {
        var result: [String: PhotoMarks] = [:]
        for file in files { result[file.path] = marksStore.marks(for: file.path) }
        return result
    }

    func cancelPendingWork() {
        loadRatingsTask?.cancel(); loadRatingsTask = nil
        scanning = false; busy = false; pendingAction = nil
    }

    func loadRatings(for files: [URL], gen: Int) {
        loadRatingsTask?.cancel()
        loadRatingsTask = Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) {
                RatingStore.readMetadata(for: files)
            }.value
            guard !Task.isCancelled, let self = self, let host = self.host, gen == host.folderGeneration else { return }
            self.marksStore.applyLoaded(loaded)
            if host.hasActiveFilter {
                let preferred = host.pendingSelectionName.flatMap { name in
                    files.first { $0.lastPathComponent == name }
                } ?? host.currentURL
                host.pendingSelectionName = nil
                host.rebuildFilteredFiles(prefer: preferred)
            }
        }
    }

    func persistMarks(for target: URL) {
        marksStore.markSidecarKnown(target.path)
        let marks = marksStore.marks(for: target.path)
        let expected = RatingStore.fingerprint(for: target)
        Task { await XMPWriteCoordinator.shared.enqueue(url: target, marks: marks, expectedFingerprint: expected) }
    }

    func setRating(_ value: Int, for target: URL) {
        let clamped = max(0, min(5, value))
        guard marksStore.ratings[target.path] != clamped else { return }
        marksStore.markRatingTouched(target.path)
        marksStore.ratings[target.path] = clamped
        persistMarks(for: target)
        refreshVisibilityIfNeeded(for: target)
    }

    func setFlag(_ value: PhotoFlag?, for target: URL) {
        guard marksStore.flags[target.path] != value else { return }
        marksStore.markFlagTouched(target.path)
        if let value = value { marksStore.flags[target.path] = value }
        else { marksStore.flags.removeValue(forKey: target.path) }
        persistMarks(for: target)
        refreshVisibilityIfNeeded(for: target)
    }

    func refreshVisibilityIfNeeded(for target: URL, prefer: URL? = nil) {
        guard let host = host, host.hasActiveFilter else { return }
        let wasVisible = host.files.contains { $0.path == target.path }
        let nowVisible = SelectionRules.matches(url: target, ratings: marksStore.ratings,
                                                flags: marksStore.flags, colors: marksStore.colors,
                                                minRating: host.ratingFilter, flagFilter: host.flagFilter,
                                                colorFilter: host.colorFilter)
        if nowVisible != wasVisible || (target.path == host.currentURL?.path && !nowVisible) {
            host.rebuildFilteredFiles(prefer: prefer ?? target)
        }
    }

    // MARK: - Sync assistant (scan → confirm → read/write)

    func scanConflicts(for files: [URL]) async -> (existing: Int, conflicts: [XMPConflict]) {
        let memory = Self.marksSnapshot(for: files, marksStore: marksStore)
        let loaded = await Task.detached(priority: .userInitiated) {
            RatingStore.readMetadata(for: files)
        }.value
        var conflicts: [XMPConflict] = []
        var existing = 0
        for file in files {
            guard let sidecar = loaded[file.path] else { continue }
            existing += 1
            let mem = memory[file.path] ?? PhotoMarks()
            if sidecar != mem {
                conflicts.append(XMPConflict(path: file.path, name: file.lastPathComponent, sidecar: sidecar, memory: mem))
            }
        }
        return (existing, conflicts)
    }

    /// Explicit user action: sidecar wins. Reads rating/flag/colour into MarksStore.
    func readBack(_ files: [URL]) async -> Int {
        let loaded = await Task.detached(priority: .userInitiated) { RatingStore.readMetadata(for: files) }.value
        let keep = host?.currentURL
        for file in files {
            let key = file.path
            let marks = loaded[key] ?? PhotoMarks()
            marksStore.ratings[key] = marks.rating
            if let flag = marks.flag { marksStore.flags[key] = flag } else { marksStore.flags.removeValue(forKey: key) }
            if let color = marks.color { marksStore.colors[key] = color } else { marksStore.colors.removeValue(forKey: key) }
        }
        if let host = host {
            if host.hasActiveFilter { host.rebuildFilteredFiles(prefer: keep) } else { host.objectWillChange.send() }
            host.fileOperationSerial += 1
            host.setTransferNotice("已从 XMP 读回 \(files.count) 张照片的评分/旗标/颜色")
        }
        return files.count
    }

    /// Explicit user action: app wins. Writes marks, preserving unknown XMP fields.
    func writeMemoryToSidecars(_ files: [URL]) async -> (written: Int, failed: Int) {
        let memory = Self.marksSnapshot(for: files, marksStore: marksStore)
        // ALL XMP disk writes go through the single XMPWriteCoordinator actor, including
        // this explicit app-wins sync action (previously it bypassed the queue).
        let result = await XMPWriteCoordinator.shared.writeBatch(urls: files, marksByPath: memory)
        if let host = host {
            host.fileOperationSerial += 1
            var notice = "已写入 XMP \(result.0) 张照片"
            if result.1 > 0 { notice += "，\(result.1) 张失败" }
            host.setTransferNotice(notice)
        }
        return result
    }

    func rescanCurrentFolder() async {
        scanning = true
        status = "正在扫描当前文件夹的 sidecar…"
        guard let folder = host?.folderURL else {
            files = []; existingCount = 0; conflicts = []; scanning = false; return
        }
        files = await Task.detached(priority: .userInitiated) { AppState.scanFolder(folder).files }.value
        await rescan(files: files)
    }

    func rescan(files newFiles: [URL]) async {
        scanning = true
        status = "正在扫描当前文件夹的 sidecar…"
        files = newFiles
        let result = await scanConflicts(for: newFiles)
        existingCount = result.existing
        conflicts = result.conflicts
        pendingAction = nil
        scanning = false
        status = "扫描完成：\(newFiles.count) 张照片，\(result.existing) 个 sidecar，\(result.conflicts.count) 个字段冲突"
    }

    func requestAction(_ action: PendingAction) async {
        pendingAction = nil
        if conflicts.isEmpty {
            await perform(action)
        } else {
            pendingAction = action
            status = "请先确认冲突处理方向"
        }
    }

    /// Empty-filter hint when XMP sidecars are missing (moved from AppState v0.39).
    func emptyFilterMessage(files: [URL], knownSidecars: Set<String>, filterLabel: String) -> String {
        let missingXMP = files.filter { !knownSidecars.contains($0.path) }.count
        var text = "没有符合筛选条件的照片（\(filterLabel)）"
        if missingXMP > 0 {
            text += "\n当前文件夹有 \(missingXMP) 张照片没有 XMP sidecar：可能尚未评分/打标，或 sidecar 未随照片一起复制。"
            text += "\n可以清除筛选，或用「照片 → XMP 同步助手」从 XMP 读回；XMP 缺失时不会凭空生成评分。"
        } else {
            text += "\n可以清除筛选或调整星级 / 旗标 / 颜色条件；不会删除任何文件。"
        }
        return text
    }

    func cancelPendingAction() { pendingAction = nil }

    func perform(_ action: PendingAction) async {
        busy = true
        pendingAction = nil
        status = action == .readBack ? "正在从 XMP 读回…" : "正在写入 XMP…"
        if action == .readBack {
            let n = await readBack(files)
            lastResult = "已从 XMP 读回 \(n) 张照片的星级、旗标、颜色；当前列表已刷新。"
            status = "读回完成"
        } else {
            let r = await writeMemoryToSidecars(files)
            lastResult = "已写入 \(r.written) 个 sidecar，失败 \(r.failed) 个。原有未知 XMP 字段保留。"
            status = "写入完成"
        }
        busy = false
        await rescan(files: files)
    }
}
