import Foundation
import Combine

/// Real child store migration (v0.38): owns transfer progress, the cancellable
/// transfer task and the last-file-operation Undo record. AppState keeps the
/// user-facing forwarding entry points and applies view/state consequences through
/// its internal applyTransferCompletion/applyUndoCompletion helpers, but no longer
/// stores these @Published properties or implements the copy/move/undo orchestration.
@MainActor
final class TransferCoordinator: ObservableObject {
    @Published var transferProgress: TransferProgress?
    @Published private(set) var canUndoFileOp: Bool = false
    private var activeTransferTask: Task<TransferOutcome, Never>?

    var undoRecord: FileUndoRecord? {
        didSet { canUndoFileOp = undoRecord?.canUndo ?? false }
    }
    var isTransferActive: Bool { activeTransferTask != nil }

    weak var host: AppState?

    func transferCurrentPhoto(to folder: URL, move: Bool) {
        guard let src = host?.currentURL else { return }
        transferPhotos([src], to: folder, move: move)
    }

    func cancelActiveTransfer() {
        activeTransferTask?.cancel()
    }

    /// Quit path: cooperatively cancel; wait for the current item to reach its safe
    /// boundary and for the completion task to publish its outcome.
    func cancelAndWaitForTransferIfActive() async -> Bool {
        guard let task = activeTransferTask else { return false }
        task.cancel()
        _ = await task.value
        return true
    }

    /// Batch copy/move with progress + cooperative cancellation. Orchestration lives
    /// here; AppState.applyTransferCompletion only updates its view/list state.
    func transferPhotos(_ urls: [URL], to folder: URL, move: Bool) {
        guard !urls.isEmpty, let host = host else { return }
        if activeTransferTask != nil {
            host.setTransferNotice("已有复制/移动任务在进行，请等待完成或取消")
            return
        }
        let wasIndex = host.index
        let wasCurrent = host.currentURL
        let verb = move ? "移动" : "复制"
        let title = "\(verb) \(urls.count) 项 → \(folder.lastPathComponent)"
        transferProgress = TransferProgress(done: 0, total: urls.count, title: title)
        let task = Task.detached(priority: .userInitiated) { () -> TransferOutcome in
            FileOps.performTransfer(urls, to: folder, move: move, progress: { done, total in
                Task { @MainActor [weak self] in
                    guard let self = self, self.transferProgress != nil else { return }
                    self.transferProgress = TransferProgress(done: done, total: total, title: title)
                }
            }, journalURL: FileOps.transferJournalURL)
        }
        activeTransferTask = task
        Task { [weak self, weak host] in
            let result = await task.value
            guard let self = self, let host = host else { return }
            self.activeTransferTask = nil
            self.transferProgress = nil
            let movedSrc = result.transferred.filter { $0.pathExtension.lowercased() != "xmp" }
            let movedDirs = movedSrc.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false }
            host.applyTransferCompletion(result, movedSrc: movedSrc, movedDirs: movedDirs,
                                         folder: folder, move: move, wasIndex: wasIndex, wasCurrent: wasCurrent)
            if move && !result.pairs.isEmpty {
                self.undoRecord = FileUndoRecord(kind: .move(result.pairs), label: "移动")
            }
            var notice: String
            if movedSrc.count == 1, let only = movedSrc.first {
                notice = "已\(verb) \(only.lastPathComponent) → \(folder.lastPathComponent)"
            } else if movedDirs.isEmpty {
                notice = "已\(verb) \(movedSrc.count) 张照片 → \(folder.lastPathComponent)"
            } else {
                notice = "已\(verb) \(movedSrc.count) 项 → \(folder.lastPathComponent)"
            }
            if result.cancelled { notice = "已取消：\(verb)完成 \(movedSrc.count) 项 → \(folder.lastPathComponent)" }
            if result.failed > 0 { notice += "，\(result.failed) 项失败" }
            if !result.failureDetails.isEmpty {
                notice += "：" + result.failureDetails.prefix(2).joined(separator: "；")
            }
            if movedSrc.isEmpty && result.failed > 0 && !result.cancelled { notice = "\(verb)失败：\(result.failed) 项" }
            host.setTransferNotice(notice)
            host.fileOperationSerial += 1
        }
    }

    /// Runs FileOps undo off the main actor and clears the undo record. AppState
    /// applies refresh/notice consequences in applyUndoCompletion.
    func performUndo() async -> (record: FileUndoRecord, result: (restored: Int, failed: Int, message: String?))? {
        guard let record = undoRecord, record.canUndo else { return nil }
        let result = await Task.detached(priority: .userInitiated) { FileOps.undo(record) }.value
        undoRecord = nil
        return (record, result)
    }
}
