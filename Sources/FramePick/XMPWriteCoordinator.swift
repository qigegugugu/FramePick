import Foundation

extension Notification.Name {
    static let xmpWriteFailed = Notification.Name("FramePick.XMPWriteFailed")
}

/// Serial, path-coalescing writer for XMP sidecars. Rapid star/flag/colour changes
/// for the same photo collapse into one disk write (the latest snapshot), while
/// different photos are written one at a time through the actor. Failures are logged
/// and posted as `.xmpWriteFailed` so the UI can show a toast. Unknown XMP fields are
/// still preserved by RatingStore's field-level patcher.
actor XMPWriteCoordinator {
    static let shared = XMPWriteCoordinator()

    private struct Pending {
        let url: URL
        let marks: PhotoMarks
        let seq: Int
        let task: Task<Void, Never>
    }

    private var pending: [String: Pending] = [:]
    private var sequence = 0
    private(set) var writeCount = 0
    private(set) var lastErrors: [String: String] = [:]
    private let debounceNanoseconds: UInt64 = 250_000_000

    /// Schedules the latest marks for `url`. Any earlier pending write for the same
    /// path is cancelled and superseded. The debounce lets rapid P/X/colour/star keys
    /// collapse into the final value.
    func enqueue(url: URL, marks: PhotoMarks, debounceNanoseconds: UInt64? = nil) {
        let key = url.path
        pending[key]?.task.cancel()
        sequence += 1
        let mySeq = sequence
        let delay = debounceNanoseconds ?? self.debounceNanoseconds
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            if Task.isCancelled { return }
            await self?.writeIfCurrent(key: key, seq: mySeq)
        }
        pending[key] = Pending(url: url, marks: marks, seq: mySeq, task: task)
    }

    private func writeIfCurrent(key: String, seq: Int) {
        guard let item = pending[key], item.seq == seq else { return }
        pending.removeValue(forKey: key)
        _ = performWrite(url: item.url, marks: item.marks)
    }

    @discardableResult
    private func performWrite(url: URL, marks: PhotoMarks) -> Bool {
        writeCount += 1
        let result = RatingStore.write(metadata: marks, for: url)
        switch result {
        case .success:
            lastErrors.removeValue(forKey: url.path)
            return true
        case .failure(let error):
            let message = error.localizedDescription
            lastErrors[url.path] = message
            FileHandle.standardError.write(
                "FramePick: XMP write failed: \(message) [\(url.path)]\n".data(using: .utf8)!
            )
            NotificationCenter.default.post(name: .xmpWriteFailed, object: nil,
                                            userInfo: ["message": message, "path": url.path])
            return false
        }
    }

    /// Flushes every pending path immediately (latest snapshot per path, serial writes).
    /// Returns (written, failed) based on THIS flush's actual write results only;
    /// historical lastErrors entries never inflate the count (v0.37 fix).
    @discardableResult
    func flush() -> (written: Int, failed: Int) {
        let items = pending.values.sorted { $0.seq < $1.seq }
        for item in items { item.task.cancel() }
        pending.removeAll()
        var written = 0, failed = 0
        for item in items {
            if performWrite(url: item.url, marks: item.marks) { written += 1 } else { failed += 1 }
        }
        return (written, failed)
    }

    /// Blocking flush used from application termination (before the 0.08s _exit path).
    nonisolated func flushSync(timeout: TimeInterval = 2.0) {
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            _ = await XMPWriteCoordinator.shared.flush()
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + timeout)
    }

    func pendingCount() -> Int { pending.count }
}
