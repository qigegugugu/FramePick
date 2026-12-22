import Foundation
import AppKit
import Darwin

#if DEBUG || FRAMEPICK_INTERNAL_TESTING

// Selftest hooks (existing YUZE_AUTOTEST_* behavior preserved) extracted from
// AppState.swift into an extension so the core state file shrinks and responsibilities
// stay readable. No new hooks were added in v0.38.
extension AppState {
    /// YUZE_AUTOTEST=N launches, waits for the first image, steps N times and exits.
    func maybeRunSelfTest() {
        guard let raw = ProcessInfo.processInfo.environment["YUZE_AUTOTEST"],
              let steps = Int(raw), steps >= 0 else { return }
        let pauseMs = Int(ProcessInfo.processInfo.environment["YUZE_AUTOTEST_PAUSE"] ?? "0") ?? 0
        Task { [weak self] in
            guard let self = self else { return }
            let deadline = Date().addingTimeInterval(20)
            while Date() < deadline && (self.files.isEmpty || self.isLoading) {
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
            guard !self.files.isEmpty, let first = self.currentURL else {
                FileHandle.standardError.write("SELFTEST no files\n".data(using: .utf8)!)
                _exit(2)
            }
            FileHandle.standardError.write("SELFTEST first \(first.lastPathComponent) \(self.statusText)\n".data(using: .utf8)!)
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_ZOOM"] == "1" {
                try? await Task.sleep(nanoseconds: 120_000_000)
                self.viewer.zoomIn()
                try? await Task.sleep(nanoseconds: 50_000_000)
                FileHandle.standardError.write("SELFTEST zoom-in \(self.viewer.zoomLabel) fit=\(self.viewer.isFit) actual=\(self.viewer.isActual)\n".data(using: .utf8)!)
                self.viewer.actual()
                try? await Task.sleep(nanoseconds: 50_000_000)
                FileHandle.standardError.write("SELFTEST zoom-actual \(self.viewer.zoomLabel) fit=\(self.viewer.isFit) actual=\(self.viewer.isActual)\n".data(using: .utf8)!)
                self.viewer.zoomOut()
                try? await Task.sleep(nanoseconds: 50_000_000)
                FileHandle.standardError.write("SELFTEST zoom-out \(self.viewer.zoomLabel) fit=\(self.viewer.isFit) actual=\(self.viewer.isActual)\n".data(using: .utf8)!)
                self.viewer.fit()
                try? await Task.sleep(nanoseconds: 50_000_000)
                FileHandle.standardError.write("SELFTEST zoom-fit \(self.viewer.zoomLabel) fit=\(self.viewer.isFit) actual=\(self.viewer.isActual)\n".data(using: .utf8)!)
            }
            if let rateText = ProcessInfo.processInfo.environment["YUZE_AUTOTEST_RATE"],
               let value = Int(rateText) {
                self.setRating(value)
                try? await Task.sleep(nanoseconds: 500_000_000)
                let path = RatingStore.xmpURL(for: first).path
                FileHandle.standardError.write("SELFTEST rating \(self.currentRating) sidecar=\(path)\n".data(using: .utf8)!)
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_WINDOW"] == "1",
               let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) {
                let before = window.frame
                WindowChrome.toggleZoom()
                try? await Task.sleep(nanoseconds: 450_000_000)
                let after = window.frame
                let visible = window.screen?.visibleFrame ?? .zero
                FileHandle.standardError.write(
                    "SELFTEST window before=\(before) after=\(after) visible=\(visible)\n".data(using: .utf8)!
                )
                WindowChrome.toggleZoom()
                try? await Task.sleep(nanoseconds: 450_000_000)
                FileHandle.standardError.write(
                    "SELFTEST window restored=\(window.frame)\n".data(using: .utf8)!
                )
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_DOUBLECLICK"] == "1",
               let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) {
                // Post a real NSEvent through the app event queue (no accessibility needed)
                // so the AppKit local monitor → WindowChrome path is exercised end to end.
                let before = window.frame
                func postDoubleClick() {
                    let p = NSPoint(x: 300, y: window.frame.height - 20)
                    if let event = NSEvent.mouseEvent(
                        with: .leftMouseDown, location: p, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil,
                        eventNumber: 1, clickCount: 2, pressure: 1.0
                    ) {
                        NSApp.postEvent(event, atStart: false)
                    }
                }
                postDoubleClick()
                try? await Task.sleep(nanoseconds: 550_000_000)
                let after = window.frame
                FileHandle.standardError.write(
                    "SELFTEST dblclick before=\(before) after=\(after) visible=\(window.screen?.visibleFrame ?? .zero)\n".data(using: .utf8)!
                )
                postDoubleClick()
                try? await Task.sleep(nanoseconds: 550_000_000)
                FileHandle.standardError.write(
                    "SELFTEST dblclick restored=\(window.frame)\n".data(using: .utf8)!
                )
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_SNAP"] == "1",
               let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }),
               let screen = window.screen ?? NSScreen.main {
                let v = screen.visibleFrame
                let probes: [(String, NSPoint)] = [
                    ("left", NSPoint(x: v.minX + 2, y: v.midY)),
                    ("right", NSPoint(x: v.maxX - 2, y: v.midY)),
                    ("top", NSPoint(x: v.midX, y: v.maxY - 2)),
                    ("topLeft", NSPoint(x: v.minX + 2, y: v.maxY - 2)),
                    ("bottomRight", NSPoint(x: v.maxX - 2, y: v.minY + 2)),
                    ("center", NSPoint(x: v.midX, y: v.midY)),
                ]
                for (name, p) in probes {
                    let r = WindowChrome.snapTarget(for: v, mouse: p)
                    FileHandle.standardError.write(
                        "SELFTEST snap \(name)=\(r.map { "\($0)" } ?? "nil") visible=\(v)\n".data(using: .utf8)!
                    )
                }
                let original = window.frame
                let applied = WindowChrome.snapToEdge(for: window, mouse: NSPoint(x: v.minX + 2, y: v.midY))
                try? await Task.sleep(nanoseconds: 400_000_000)
                FileHandle.standardError.write(
                    "SELFTEST snapApplied left=\(applied) frame=\(window.frame)\n".data(using: .utf8)!
                )
                window.setFrame(original, display: true, animate: false)
            }
            if let holdString = ProcessInfo.processInfo.environment["YUZE_AUTOTEST_HOLD"],
               let holdMs = Int(holdString), holdMs > 0 {
                if let delayText = ProcessInfo.processInfo.environment["YUZE_HOLD_DELAY_MS"],
                   let delayMs = Int(delayText), delayMs > 0 {
                    // Let background GPU RAW prefetch fill the cache, like a user who
                    // pauses to inspect the current frame before holding the arrow key.
                    try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
                }
                let start = CFAbsoluteTimeGetCurrent()
                let startIndex = self.index
                let startFrames = self.presentedFrameCount
                let end = start + Double(holdMs) / 1000.0
                while CFAbsoluteTimeGetCurrent() < end && self.index < self.files.count - 1 {
                    self.step(1, isRepeat: true)
                    try? await Task.sleep(nanoseconds: 30_000_000)
                }
                while self.isLoading || self.pendingSteps != 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000)
                }
                let dt = CFAbsoluteTimeGetCurrent() - start
                let frames = self.presentedFrameCount - startFrames
                let fps = dt > 0 ? Double(frames) / dt : 0
                let line = String(format: "SELFTEST hold %d frames in %dms = %.1f fps, index %d -> %d\n",
                                  frames, Int(dt * 1000), fps, startIndex, self.index)
                FileHandle.standardError.write(line.data(using: .utf8)!)
                if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_HOLD_WAIT"] == "1" {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    FileHandle.standardError.write(
                        "SELFTEST holdSettled status=\(self.statusText) raw=\(self.isRawApplied) index=\(self.index)\n".data(using: .utf8)!
                    )
                }
                FileHandle.standardError.write("SELFTEST done\n".data(using: .utf8)!)
                _exit(0)
            }
            for i in 0..<steps {
                if pauseMs > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(pauseMs) * 1_000_000)
                }
                let t0 = CFAbsoluteTimeGetCurrent()
                let before = self.index
                self.trace("selftest stepStart")
                self.step(1)
                while self.isLoading || self.pendingSteps != 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000)
                }
                self.trace("selftest stepDone")
                if self.index == before { break }
                let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
                let line = String(format: "SELFTEST step %d %@ total=%.0fms status=%@\n",
                                  i + 1, self.currentURL?.lastPathComponent ?? "?",
                                  ms, self.statusText)
                FileHandle.standardError.write(line.data(using: .utf8)!)
            }
            if let filterText = ProcessInfo.processInfo.environment["YUZE_AUTOTEST_FILTER"],
               let value = Int(filterText) {
                try? await Task.sleep(nanoseconds: 600_000_000) // let XMP ratings load
                self.setRatingFilter(value)
                try? await Task.sleep(nanoseconds: 900_000_000)
                FileHandle.standardError.write(
                    "SELFTEST filter requested=\(value) files=\(self.files.count)/\(self.allFileCount) index=\(self.index + 1) current=\(self.currentURL?.lastPathComponent ?? "nil") status=\(self.statusText) message=\(self.message)\n".data(using: .utf8)!
                )
                if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_FILTER_RESET"] == "1" {
                    self.setRatingFilter(0)
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    FileHandle.standardError.write(
                        "SELFTEST filterReset files=\(self.files.count)/\(self.allFileCount) index=\(self.index + 1) current=\(self.currentURL?.lastPathComponent ?? "nil") status=\(self.statusText)\n".data(using: .utf8)!
                    )
                }
            }
            if let transferDest = ProcessInfo.processInfo.environment["YUZE_AUTOTEST_TRANSFER"],
               !transferDest.isEmpty {
                try? await Task.sleep(nanoseconds: 400_000_000)
                let move = ProcessInfo.processInfo.environment["YUZE_AUTOTEST_TRANSFER_MOVE"] == "1"
                let targets = ProcessInfo.processInfo.environment["YUZE_AUTOTEST_TRANSFER_ALL"] == "1"
                    ? self.files
                    : (self.currentURL.map { [$0] } ?? [])
                self.transferPhotos(targets, to: URL(fileURLWithPath: transferDest), move: move)
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                FileHandle.standardError.write(
                    "SELFTEST transfer move=\(move) files=\(self.files.count)/\(self.allFileCount) current=\(self.currentURL?.lastPathComponent ?? "nil") notice=\(self.transferNotice ?? "nil")\n".data(using: .utf8)!
                )
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_SELECT_ALL"] == "1" {
                self.selectAllForActions()
                try? await Task.sleep(nanoseconds: 200_000_000)
                FileHandle.standardError.write(
                    "SELFTEST selectAll selected=\(self.compareSelection.count) files=\(self.files.count) current=\(self.index + 1)\n".data(using: .utf8)!
                )
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_MARKS"] == "1" {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard self.currentURL != nil else {
                    FileHandle.standardError.write("SELFTEST marks no_current\n".data(using: .utf8)!)
                    _exit(1)
                }
                self.setRating(5)
                self.setFlag(.pick)
                self.setColorLabel(.red)
                self.setFlagFilter(.pick)
                try? await Task.sleep(nanoseconds: 250_000_000)
                let filtered = self.files.count
                let marks = self.currentURL.map { PhotoMarks(rating: self.ratings[$0.path] ?? 0, flag: self.flags[$0.path], color: self.colors[$0.path]) }
                XMPWriteCoordinator.shared.flushSync()
                self.clearAllFilters()
                FileHandle.standardError.write(
                    "SELFTEST marks rating=\(marks?.rating ?? 0) flag=\(marks?.flag?.rawValue ?? "nil") color=\(marks?.color?.rawValue ?? "nil") pickFiltered=\(filtered) undoable=\(self.canUndoFileOp)\n".data(using: .utf8)!
                )
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_FOCUS"] == "1" {
                try? await Task.sleep(nanoseconds: 700_000_000)
                if let fp = self.focusPoint {
                    FileHandle.standardError.write(
                        String(format: "SELFTEST focus center=%.3f,%.3f size=%.3f,%.3f area=%@ mode=%@\n",
                               Double(fp.centerX), Double(fp.centerY), Double(fp.width), Double(fp.height), fp.areaMode, fp.mode)
                            .data(using: .utf8)!
                    )
                } else {
                    FileHandle.standardError.write("SELFTEST focus none\n".data(using: .utf8)!)
                }
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_UNDO"] == "1" {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard let folder = self.folderURL, self.files.count >= 2 else {
                    FileHandle.standardError.write("SELFTEST undo fixture_missing\n".data(using: .utf8)!)
                    _exit(1)
                }
                let target = self.files[1]
                let dest = folder.deletingLastPathComponent().appendingPathComponent("yuze_undo_dst_\(UUID().uuidString.prefix(6))", isDirectory: true)
                try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                self.transferPhotos([target], to: dest, move: true)
                try? await Task.sleep(nanoseconds: 900_000_000)
                let canUndoAfterMove = self.canUndoFileOp
                let movedAway = !FileManager.default.fileExists(atPath: target.path)
                await self.undoLastFileOperation()
                try? await Task.sleep(nanoseconds: 900_000_000)
                let restored = FileManager.default.fileExists(atPath: target.path)
                try? FileManager.default.removeItem(at: dest)
                FileHandle.standardError.write(
                    "SELFTEST undo move=\(movedAway) canUndo=\(canUndoAfterMove) restored=\(restored) files=\(self.files.count)/\(self.allFileCount)\n".data(using: .utf8)!
                )
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_REVISIT"] == "1" {
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                guard self.files.count >= 2 else {
                    FileHandle.standardError.write("SELFTEST revisit fixture_needs_2_files\n".data(using: .utf8)!)
                    _exit(1)
                }
                let target = self.files[0]
                self.select(index: 1)
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                self.select(index: 0)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                FileHandle.standardError.write(
                    "SELFTEST revisit url=\(target.lastPathComponent) rawApplied=\(self.isRawApplied) status=\(self.statusText)\n".data(using: .utf8)!
                )
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_CANCEL_TRANSFER"] == "1" {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard let folder = self.folderURL, self.files.count >= 2 else {
                    FileHandle.standardError.write("SELFTEST cancel fixture_missing\n".data(using: .utf8)!)
                    _exit(1)
                }
                let targets = self.files
                let dest = folder.deletingLastPathComponent().appendingPathComponent("yuze_cancel_dst_\(UUID().uuidString.prefix(6))", isDirectory: true)
                try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                self.transferPhotos(targets, to: dest, move: false)
                self.cancelActiveTransfer()
                try? await Task.sleep(nanoseconds: 900_000_000)
                let progressCleared = self.transferProgress == nil
                let activeCleared = !self.isTransferActive
                let copied = (try? FileManager.default.contentsOfDirectory(atPath: dest.path).count) ?? 0
                try? FileManager.default.removeItem(at: dest)
                FileHandle.standardError.write(
                    "SELFTEST cancel progressCleared=\(progressCleared) taskCleared=\(activeCleared) copiedBeforeCancel=\(copied)/\(targets.count) notice=\(self.transferNotice ?? "nil")\n".data(using: .utf8)!
                )
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_XMP_CONFLICT"] == "1" {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard let target = self.files.first else {
                    FileHandle.standardError.write("SELFTEST xmpConflict fixture_missing\n".data(using: .utf8)!)
                    _exit(1)
                }
                // External tool writes different marks → conflict must be detected.
                let diskMarks = PhotoMarks(rating: (self.ratings[target.path] ?? 0) == 5 ? 4 : 5,
                                           flag: self.flags[target.path] == .reject ? .pick : .reject,
                                           color: self.colors[target.path] == .blue ? .red : .blue)
                _ = RatingStore.write(metadata: diskMarks, for: target)
                let scan1 = await self.xmpCoordinator.scanConflicts(for: self.files)
                // Confirmation action 1: XMP wins (read back).
                let readBackCount = await self.xmpCoordinator.readBack(self.files)
                let afterRead = self.marksStore.marks(for: target)
                let scanAfterRead = await self.xmpCoordinator.scanConflicts(for: self.files)
                // External change again → confirmation action 2: app wins (write memory).
                _ = RatingStore.write(metadata: PhotoMarks(rating: 1), for: target)
                let scan2 = await self.xmpCoordinator.scanConflicts(for: self.files)
                let writeResult = await self.xmpCoordinator.writeMemoryToSidecars(self.files)
                let afterWrite = RatingStore.readMetadata(for: [target])[target.path] ?? PhotoMarks()
                let scanAfterWrite = await self.xmpCoordinator.scanConflicts(for: self.files)
                FileHandle.standardError.write(
                    "SELFTEST xmpConflict scan1=\(scan1.conflicts.count) readBack=\(readBackCount) marksOK=\(afterRead == diskMarks) afterReadConflicts=\(scanAfterRead.conflicts.count) scan2=\(scan2.conflicts.count) written=\(writeResult.written) failed=\(writeResult.failed) writeMarksOK=\(afterWrite == diskMarks) afterWriteConflicts=\(scanAfterWrite.conflicts.count)\n".data(using: .utf8)!
                )
            }
            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_FILEMANAGER"] == "1" {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard let folder = self.folderURL, self.files.count >= 2 else {
                    FileHandle.standardError.write("SELFTEST filemanager fixture_missing\n".data(using: .utf8)!)
                    _exit(1)
                }
                let target = self.files[1]
                let createErr = await self.createManagedFolder(named: "新建测试文件夹", in: folder)
                let newName = "renamed_" + target.lastPathComponent
                let renameErr = await self.renameManagedItem(target, to: newName)
                try? await Task.sleep(nanoseconds: 300_000_000)
                let renamed = target.deletingLastPathComponent().appendingPathComponent(newName)
                let existed = FileManager.default.fileExists(atPath: renamed.path)
                let xmpOK = FileManager.default.fileExists(atPath: RatingStore.xmpURL(for: renamed).path)
                let hasRenamed = self.files.contains { $0.lastPathComponent == newName }
                let trash = await self.trashManagedItems([renamed])
                let trashOK = !FileManager.default.fileExists(atPath: renamed.path)
                FileHandle.standardError.write(
                    "SELFTEST filemanager create=\(createErr ?? "ok") rename=\(renameErr ?? "ok") existed=\(existed) xmp=\(xmpOK) listed=\(hasRenamed) trashRemoved=\(trash.removed.count) trashFailed=\(trash.failed) gone=\(trashOK) files=\(self.files.count)/\(self.allFileCount) notice=\(self.transferNotice ?? "nil")\n".data(using: .utf8)!
                )
            }

            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_FULLRAW"] == "1" {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let target = self.currentURL else { _exit(1) }
                // Gate4D: if neither GPU nor Apple RAW can provide a final texture, do not
                // wait 10s for an Apple status or 30s for currentGPUImage. Probe zoom once
                // (it returns nil immediately), report explicit degradation, then exit.
                let gpuAvailable = GPURawRenderer.shared.supports(target)
                let appleAvailable = AppleRawRenderer.shared.supports(target)
                if !gpuAvailable && !appleAvailable {
                    let tZoom = CFAbsoluteTimeGetCurrent()
                    let zoomTex = await self.decode.gpuTextureZoom(for: target, priority: .userInitiated,
                        exposureEV: Float(self.exposureEV), usmEnabled: self.usmEnabled,
                        contrastGrade: self.contrastGrade, epoch: self.selectionEpoch)
                    let zoomMs = Int((CFAbsoluteTimeGetCurrent() - tZoom) * 1000)
                    FileHandle.standardError.write("SELFTEST zoomraw \(target.lastPathComponent) ok=\(zoomTex != nil) ms=\(zoomMs) dims=nil reason=no-gpu-apple-raw\n".data(using: .utf8)!)
                    FileHandle.standardError.write("SELFTEST fullraw \(target.lastPathComponent) applied=false ms=0 dims=nil reason=no-gpu-apple-raw status=\(self.statusText)\n".data(using: .utf8)!)
                    XMPWriteCoordinator.shared.flushSync()
                    _exit(0)
                }
                // Wait for fit settle before zoom timing (DNG fit ~5s; 2s sleep alone made
                // zoom compete with the still-running fit Apple render in v0.38).
                let fitDeadline = CFAbsoluteTimeGetCurrent() + 10
                while CFAbsoluteTimeGetCurrent() < fitDeadline, !self.statusText.contains("Apple RAW") {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                let tZoom = CFAbsoluteTimeGetCurrent()
                let zoomTex = await self.decode.gpuTextureZoom(for: target, priority: .userInitiated,
                    exposureEV: Float(self.exposureEV), usmEnabled: self.usmEnabled,
                    contrastGrade: self.contrastGrade, epoch: self.selectionEpoch)
                let zoomMs = Int((CFAbsoluteTimeGetCurrent() - tZoom) * 1000)
                FileHandle.standardError.write(
                    "SELFTEST zoomraw \(target.lastPathComponent) ok=\(zoomTex != nil) ms=\(zoomMs) dims=\(zoomTex.map { "\($0.width)x\($0.height)" } ?? "nil")\n".data(using: .utf8)!
                )
                if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_ZOOM_ONLY"] == "1" {
                    XMPWriteCoordinator.shared.flushSync()
                    _exit(0)
                }
                let tFull = CFAbsoluteTimeGetCurrent()
                self.viewer.actual()
                let limit = CFAbsoluteTimeGetCurrent() + 30
                while CFAbsoluteTimeGetCurrent() < limit, self.currentGPUImage == nil {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                let fullMs = Int((CFAbsoluteTimeGetCurrent() - tFull) * 1000)
                let applied = self.currentGPUImage != nil
                FileHandle.standardError.write(
                    "SELFTEST fullraw \(target.lastPathComponent) applied=\(applied) ms=\(fullMs) dims=\(self.currentGPUImage.map { "\($0.width)x\($0.height)" } ?? "nil") status=\(self.statusText)\n".data(using: .utf8)!
                )
            }

            if let rawMode = ProcessInfo.processInfo.environment["YUZE_AUTOTEST_PURERAW"] {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let first = self.currentURL else { _exit(1) }
                self.sendToPureRaw([first], copy: rawMode == "copy")
                try? await Task.sleep(nanoseconds: 3_500_000_000)
                FileHandle.standardError.write(
                    "SELFTEST pureraw mode=\(rawMode) app=\(PureRawHandoff.findApplication()?.lastPathComponent ?? "nil") notice=\(self.transferNotice ?? "nil")\n".data(using: .utf8)!
                )
                _exit(0)
            }

            if ProcessInfo.processInfo.environment["YUZE_AUTOTEST_BURST"] == "1" {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !self.files.isEmpty else { FileHandle.standardError.write("SELFTEST burst files=0\n".data(using: .utf8)!); _exit(1) }
                let env = ProcessInfo.processInfo.environment
                let minSim = env["YUZE_BURST_MIN_SIM"].flatMap(Double.init) ?? BurstDetector.defaultMinSimilarity
                let maxGap = env["YUZE_BURST_MAX_GAP"].flatMap(Double.init) ?? BurstDetector.defaultMaxGap
                if env["YUZE_AUTOTEST_BURST_DETAIL"] == "1" {
                    let items = self.files.compactMap { url -> (URL, BurstMediaInfo, Date)? in
                        let info = BurstDetector.mediaInfo(for: url); guard let d = info.captureDate else { return nil }; return (url, info, d)
                    }.sorted { ($0.2, $0.0.lastPathComponent) < ($1.2, $1.0.lastPathComponent) }
                    var prev: (URL, BurstMediaInfo, Date, [Float])?
                    for item in items {
                        if let p = prev {
                            let img = await self.thumbnail(for: item.0)
                            let fp = img.map { BurstDetector.fingerprint($0) } ?? []
                            let sim = BurstDetector.similarity(p.3, fp)
                            let gap = abs(item.2.timeIntervalSince(p.2))
                            FileHandle.standardError.write(String(format: "SELFTEST burstdetail %@ -> %@ gap=%.2f sim=%.3f sameCam=%@\n", p.0.lastPathComponent, item.0.lastPathComponent, gap, sim, String(p.1.camera == item.1.camera)).data(using: .utf8)!)
                            prev = (item.0, item.1, item.2, fp)
                        } else {
                            let img = await self.thumbnail(for: item.0)
                            prev = (item.0, item.1, item.2, img.map { BurstDetector.fingerprint($0) } ?? [])
                        }
                    }
                }
                let t0 = CFAbsoluteTimeGetCurrent()
                let groups = await BurstDetector.detect(urls: self.files, maxGap: maxGap, minSimilarity: minSim) { url in await self.thumbnail(for: url) }
                let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
                let grouped = groups.reduce(0) { $0 + $1.count }
                let largest = groups.map(\.count).max() ?? 0
                FileHandle.standardError.write(
                    "SELFTEST burst files=\(self.files.count) groups=\(groups.count) grouped=\(grouped) largest=\(largest) maxGapMs=\(Int(maxGap * 1000)) minSim=\(minSim) ms=\(ms)\n".data(using: .utf8)!
                )
                for g in groups.prefix(30) {
                    let span = g.end.timeIntervalSince(g.start)
                    FileHandle.standardError.write(
                        "SELFTEST burstgroup n=\(g.count) span=\(String(format: "%.2f", span))s maxGap=\(String(format: "%.2f", g.maxGap))s sim=\(String(format: "%.2f", g.averageSimilarity)) first=\(g.urls.first?.lastPathComponent ?? "") last=\(g.urls.last?.lastPathComponent ?? "")\n".data(using: .utf8)!
                    )
                }
                _exit(0)
            }

            if ProcessInfo.processInfo.environment["YUZE_RAW"] == "1" {
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                FileHandle.standardError.write("SELFTEST raw-status \(self.statusText)\n".data(using: .utf8)!)
            }
            XMPWriteCoordinator.shared.flushSync()
            FileHandle.standardError.write("SELFTEST done\n".data(using: .utf8)!)
            _exit(0)
        }
    }}
#endif
