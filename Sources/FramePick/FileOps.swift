import Foundation

struct TransferProgress: Equatable, Sendable {
    let done: Int
    let total: Int
    let title: String
}

enum FileOpsError: LocalizedError, Equatable {
    case invalidName
    case alreadyExists(String)
    case underlying(String)

    var errorDescription: String? {
        switch self {
        case .invalidName: return "名称无效：不能为空，也不能包含 / : 等字符"
        case .alreadyExists(let name): return "已存在同名项目：\(name)"
        case .underlying(let message): return message
        }
    }
}

struct FileOpPair: Equatable {
    let original: URL
    let placed: URL
}

struct TransferOutcome: Equatable {
    let pairs: [FileOpPair]
    let failed: Int
    let cancelled: Bool
    var transferred: [URL] { pairs.map(\.original) }
}

struct RenameOutcome: Equatable {
    let original: URL
    let placed: URL
    let isDirectory: Bool
    let pairs: [FileOpPair]
}

struct TrashPair: Equatable {
    let original: URL
    let trashed: URL?
}

struct TrashOutcome: Equatable {
    let removed: [URL]
    let failed: Int
    let pairs: [TrashPair]
}

struct FileUndoRecord {
    enum Kind: Equatable {
        case move([FileOpPair])
        case rename([FileOpPair], isDirectory: Bool, original: URL, placed: URL)
        case trash([TrashPair])
    }
    let kind: Kind
    let label: String

    var canUndo: Bool {
        switch kind {
        case .move(let pairs): return !pairs.isEmpty
        case .rename(let pairs, _, _, _): return !pairs.isEmpty
        case .trash(let pairs): return pairs.contains { $0.trashed != nil }
        }
    }
}

/// Pure file-system operations with no UI/AppState dependencies. All methods refuse to
/// overwrite existing names, handle XMP sidecars with photos, and record exact pairs
/// suitable for the Undo stack. Nothing here ever writes to RAW/JPEG bytes.
enum FileOps {
    static func validName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != ".", name != ".." else { return nil }
        guard !name.contains("/"), !name.contains(":"), !name.contains("\0") else { return nil }
        return name
    }

    static func createFolder(named rawName: String, in parent: URL) -> Result<URL, FileOpsError> {
        guard let name = validName(rawName) else { return .failure(.invalidName) }
        let fm = FileManager.default
        let dest = parent.appendingPathComponent(name, isDirectory: true)
        if fm.fileExists(atPath: dest.path) { return .failure(.alreadyExists(name)) }
        do {
            try fm.createDirectory(at: dest, withIntermediateDirectories: false)
            return .success(dest)
        } catch { return .failure(.underlying(error.localizedDescription)) }
    }

    /// Copy/move photos (with sidecars) or subfolders. Collision naming: `name-1.ext`,
    /// `name-2.ext`, or `foldername-1`. Cancellation is cooperative between items.
    static func performTransfer(_ urls: [URL], to folder: URL, move: Bool,
                                progress: (@Sendable (Int, Int) -> Void)? = nil) -> TransferOutcome {
        let fm = FileManager.default
        var pairs: [FileOpPair] = []
        var failed = 0
        var cancelled = false
        let total = urls.count
        var processed = 0
        for src in urls {
            if Task.isCancelled { cancelled = true; break }
            let isDir = (try? src.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let srcSidecar = RatingStore.xmpURL(for: src)
            do {
                var dst = folder.appendingPathComponent(src.lastPathComponent, isDirectory: isDir)
                if fm.fileExists(atPath: dst.path) {
                    var n = 1
                    if isDir {
                        repeat {
                            dst = folder.appendingPathComponent("\(src.lastPathComponent)-\(n)", isDirectory: true)
                            n += 1
                        } while fm.fileExists(atPath: dst.path)
                    } else {
                        let base = src.deletingPathExtension().lastPathComponent
                        let ext = src.pathExtension
                        repeat {
                            dst = folder.appendingPathComponent(ext.isEmpty ? "\(base)-\(n)" : "\(base)-\(n).\(ext)")
                            n += 1
                        } while fm.fileExists(atPath: dst.path)
                    }
                }
                if move { try fm.moveItem(at: src, to: dst) } else { try fm.copyItem(at: src, to: dst) }
                pairs.append(FileOpPair(original: src, placed: dst))
                if !isDir, fm.fileExists(atPath: srcSidecar.path) {
                    let dstSidecar = RatingStore.xmpURL(for: dst)
                    do {
                        if move { try fm.moveItem(at: srcSidecar, to: dstSidecar) }
                        else { try fm.copyItem(at: srcSidecar, to: dstSidecar) }
                        pairs.append(FileOpPair(original: srcSidecar, placed: dstSidecar))
                    } catch {
                        // Main item succeeded; report the sidecar as one failed item in
                        // the summary but keep the main pair for Undo/list updates.
                        failed += 1
                    }
                }
            } catch {
                failed += 1
            }
            processed += 1
            progress?(processed, total)
        }
        return TransferOutcome(pairs: pairs, failed: failed, cancelled: cancelled)
    }

    /// Rename a photo + XMP sidecar or a folder. Never overwrites anything.
    static func renameItem(_ url: URL, to rawName: String) -> Result<RenameOutcome, FileOpsError> {
        guard let name = validName(rawName) else { return .failure(.invalidName) }
        let fm = FileManager.default
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let dest = url.deletingLastPathComponent().appendingPathComponent(name, isDirectory: isDir)
        if dest.path == url.path { return .success(RenameOutcome(original: url, placed: url, isDirectory: isDir, pairs: [])) }
        if fm.fileExists(atPath: dest.path) { return .failure(.alreadyExists(name)) }
        let oldXMP = isDir ? nil : RatingStore.xmpURL(for: url)
        let newXMP = isDir ? nil : RatingStore.xmpURL(for: dest)
        if let ox = oldXMP, let nx = newXMP, fm.fileExists(atPath: ox.path), fm.fileExists(atPath: nx.path) {
            return .failure(.alreadyExists(nx.lastPathComponent))
        }
        var pairs: [FileOpPair] = []
        do {
            try fm.moveItem(at: url, to: dest)
            pairs.append(FileOpPair(original: url, placed: dest))
            if let ox = oldXMP, let nx = newXMP, fm.fileExists(atPath: ox.path) {
                do {
                    try fm.moveItem(at: ox, to: nx)
                    pairs.append(FileOpPair(original: ox, placed: nx))
                } catch {
                    // Main rename succeeded; leave sidecar where it is and report warning
                    // via pair list (AppState notice could inspect); no rollback.
                }
            }
            return .success(RenameOutcome(original: url, placed: dest, isDirectory: isDir, pairs: pairs))
        } catch { return .failure(.underlying(error.localizedDescription)) }
    }

    /// Move selected photos (+ sidecars) or folders to the macOS Trash and record the
    /// resulting trash URLs for best-effort Undo. `failed` counts main items only.
    static func trashItems(_ urls: [URL]) -> TrashOutcome {
        let fm = FileManager.default
        var removed: [URL] = []
        var failed = 0
        var pairs: [TrashPair] = []
        for url in urls {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if !isDir {
                let sidecar = RatingStore.xmpURL(for: url)
                if fm.fileExists(atPath: sidecar.path) {
                    var trashed: NSURL?
                    if (try? fm.trashItem(at: sidecar, resultingItemURL: &trashed)) != nil {
                        pairs.append(TrashPair(original: sidecar, trashed: trashed as URL?))
                    }
                }
            }
            var trashedMain: NSURL?
            do {
                try fm.trashItem(at: url, resultingItemURL: &trashedMain)
                removed.append(url)
                pairs.append(TrashPair(original: url, trashed: trashedMain as URL?))
            } catch { failed += 1 }
        }
        return TrashOutcome(removed: removed, failed: failed, pairs: pairs)
    }

    /// Best-effort Undo of a recorded move/rename/trash. Returns (restoredCount, error?)
    /// with no destructive overwrite: any destination that already exists is skipped.
    static func undo(_ record: FileUndoRecord) -> (restored: Int, failed: Int, message: String?) {
        let fm = FileManager.default
        var ok = 0, bad = 0
        func restore(_ from: URL, _ to: URL) {
            if fm.fileExists(atPath: from.path) == false { bad += 1; return }
            if fm.fileExists(atPath: to.path) { bad += 1; return }
            let parent = to.deletingLastPathComponent()
            if !fm.fileExists(atPath: parent.path) {
                do { try fm.createDirectory(at: parent, withIntermediateDirectories: true) } catch { bad += 1; return }
            }
            do { try fm.moveItem(at: from, to: to); ok += 1 } catch { bad += 1 }
        }
        switch record.kind {
        case .move(let pairs), .rename(let pairs, _, _, _):
            for pair in pairs.reversed() { restore(pair.placed, pair.original) }
        case .trash(let pairs):
            var uncertain = false
            for pair in pairs.reversed() {
                if let trashed = pair.trashed {
                    restore(trashed, pair.original)
                } else { uncertain = true; bad += 1 }
            }
            if uncertain { return (ok, bad, "部分项目不在废纸篓可访问位置，可能已被清空或被系统移走；已尽量恢复可恢复项") }
        }
        if bad > 0 && ok == 0 { return (ok, bad, "无法撤销：原路径已有同名项目，或废纸篓中的文件已不可访问") }
        if bad > 0 { return (ok, bad, "已撤销 \(ok) 项，另有 \(bad) 项无法恢复（原路径已存在同名项目/文件已不在废纸篓）") }
        return (ok, bad, nil)
    }
}
