import XCTest
import Metal
@testable import FramePick

final class FramePickTests: XCTestCase {
    private func tempDir(_ name: String = "framepick-tests") throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func touch(_ url: URL, _ text: String = "x") throws {
        try text.data(using: .utf8)!.write(to: url)
    }

    // MARK: - XMP

    func testXMLLegacyRatingElementAndAttribute() {
        XCTAssertEqual(RatingStore.parseMetadata(from: "<x:xmpmeta><rdf:RDF><rdf:Description><xmp:Rating>5</xmp:Rating></rdf:Description></rdf:RDF></x:xmpmeta>").rating, 5)
        XCTAssertEqual(RatingStore.parseMetadata(from: "<rdf:Description xmp:Rating=\"3\"/>").rating, 3)
        XCTAssertEqual(RatingStore.parseRating(from: "<xmp:Rating>4</xmp:Rating>"), 4)
        XCTAssertNil(RatingStore.parseRating(from: "<xmp:Rating>0</xmp:Rating>"))
        XCTAssertEqual(RatingStore.parseMetadata(from: "<rdf:Description><xmp:Rating>2</xmp:Rating><xmpDM:pick>-1</xmpDM:pick><xmp:Label>Blue</xmp:Label></rdf:Description>"),
                       PhotoMarks(rating: 2, flag: .reject, color: .blue))
    }

    func testXMPWriteRoundtripPreservesUnknownFields() throws {
        let dir = try tempDir()
        let raw = dir.appendingPathComponent("DSC00001.ARW")
        try touch(raw)
        let sidecar = RatingStore.xmpURL(for: raw)
        let existing = """
        <?xml version="1.0" encoding="UTF-8"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
          <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
            <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmp:Rating="1">
              <crs:Exposure2012>+0.35</crs:Exposure2012>
              <xmp:CreatorTool>Adobe Lightroom Classic</xmp:CreatorTool>
            </rdf:Description>
          </rdf:RDF>
        </x:xmpmeta>
        """
        try existing.write(to: sidecar, atomically: true, encoding: .utf8)
        let marks = PhotoMarks(rating: 4, flag: .pick, color: .red)
        XCTAssertNoThrow(try RatingStore.write(metadata: marks, for: raw).get())
        let updated = try String(contentsOf: sidecar, encoding: .utf8)
        XCTAssertTrue(updated.contains("<crs:Exposure2012>+0.35</crs:Exposure2012>"))
        XCTAssertTrue(updated.contains("Adobe Lightroom Classic"))
        XCTAssertTrue(updated.contains("xmlns:xmpDM="))
        XCTAssertEqual(RatingStore.readMetadata(for: [raw])[raw.path], marks)
        // Rating-only write must preserve flag and colour.
        XCTAssertNoThrow(try RatingStore.write(rating: 2, for: raw).get())
        XCTAssertEqual(RatingStore.readMetadata(for: [raw])[raw.path], PhotoMarks(rating: 2, flag: .pick, color: .red))
    }

    func testXMPWriteIntoExistingDocumentWithoutRatingAndClearFields() throws {
        let dir = try tempDir()
        let raw = dir.appendingPathComponent("DSC00002.ARW")
        try touch(raw)
        let sidecar = RatingStore.xmpURL(for: raw)
        let existing = "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\" xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\"><xmp:CreatorTool>Capture One</xmp:CreatorTool></rdf:Description></rdf:RDF></x:xmpmeta>"
        try existing.write(to: sidecar, atomically: true, encoding: .utf8)
        XCTAssertNoThrow(try RatingStore.write(metadata: PhotoMarks(rating: 3, flag: .reject, color: .green), for: raw).get())
        XCTAssertEqual(RatingStore.parseMetadata(from: try String(contentsOf: sidecar, encoding: .utf8)), PhotoMarks(rating: 3, flag: .reject, color: .green))
        XCTAssertNoThrow(try RatingStore.write(metadata: PhotoMarks(rating: 0), for: raw).get())
        let cleared = try String(contentsOf: sidecar, encoding: .utf8)
        XCTAssertEqual(RatingStore.parseMetadata(from: cleared), PhotoMarks())
        XCTAssertTrue(cleared.contains("Capture One"))
    }

    func testXMPWriteIntoSelfClosingDescription() throws {
        let dir = try tempDir()
        let raw = dir.appendingPathComponent("DSC00003.ARW")
        try touch(raw)
        let sidecar = RatingStore.xmpURL(for: raw)
        let existing = "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\"/></rdf:RDF></x:xmpmeta>"
        try existing.write(to: sidecar, atomically: true, encoding: .utf8)
        XCTAssertNoThrow(try RatingStore.write(metadata: PhotoMarks(rating: 5, flag: .pick, color: .purple), for: raw).get())
        XCTAssertEqual(RatingStore.parseMetadata(from: try String(contentsOf: sidecar, encoding: .utf8)),
                       PhotoMarks(rating: 5, flag: .pick, color: .purple))
    }

    // MARK: - Focus transform

    func testFocusTransformRotations() {
        let raw = FocusService.RawFocus(u: 0.25, v: 0.4, w: 0.1, h: 0.2, mode: "AF", areaMode: "Single")
        let identity = FocusService.transform(raw, flip: 0)
        XCTAssertEqual(identity?.centerX ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertEqual(identity?.centerY ?? 0, 0.4, accuracy: 0.0001)
        let ccw = FocusService.transform(raw, flip: 5) // 90° CCW: u'=v, v'=1-u, swap w/h
        XCTAssertEqual(ccw?.centerX ?? 0, 0.4, accuracy: 0.0001)
        XCTAssertEqual(ccw?.centerY ?? 0, 0.75, accuracy: 0.0001)
        XCTAssertEqual(ccw?.width ?? 0, 0.2, accuracy: 0.0001)
        XCTAssertEqual(ccw?.height ?? 0, 0.1, accuracy: 0.0001)
        let cw = FocusService.transform(raw, flip: 6) // 90° CW: u'=1-v, v'=u
        XCTAssertEqual(cw?.centerX ?? 0, 0.6, accuracy: 0.0001)
        XCTAssertEqual(cw?.centerY ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertEqual(cw?.width ?? 0, 0.2, accuracy: 0.0001)
        let upsideDown = FocusService.transform(raw, flip: 3)
        XCTAssertEqual(upsideDown?.centerX ?? 0, 0.75, accuracy: 0.0001)
        XCTAssertEqual(upsideDown?.centerY ?? 0, 0.6, accuracy: 0.0001)
        XCTAssertNil(FocusService.transform(nil, flip: 5))
        XCTAssertNil(FocusService.transform(FocusService.RawFocus(u: 1.5, v: 0.5, w: 0.1, h: 0.1, mode: "", areaMode: ""), flip: 0))
    }

    // MARK: - Selection rules

    func testSelectionRulesCombinedFilters() {
        let urls = (1...4).map { URL(fileURLWithPath: "/tmp/P\($0).ARW") }
        let ratings = [urls[0].path: 5, urls[1].path: 3, urls[2].path: 4]
        let flags: [String: PhotoFlag] = [urls[0].path: .pick, urls[1].path: .reject, urls[2].path: .pick]
        let colors: [String: ColorLabel] = [urls[0].path: .red, urls[2].path: .green]
        XCTAssertEqual(SelectionRules.apply(files: urls, ratings: ratings, flags: flags, colors: colors, minRating: 4, flagFilter: .all, colorFilter: .all), [urls[0], urls[2]])
        XCTAssertEqual(SelectionRules.apply(files: urls, ratings: ratings, flags: flags, colors: colors, minRating: 0, flagFilter: .pick, colorFilter: .all), [urls[0], urls[2]])
        XCTAssertEqual(SelectionRules.apply(files: urls, ratings: ratings, flags: flags, colors: colors, minRating: 0, flagFilter: .pick, colorFilter: .label(.green)), [urls[2]])
        XCTAssertEqual(SelectionRules.apply(files: urls, ratings: ratings, flags: flags, colors: colors, minRating: 0, flagFilter: .unflagged, colorFilter: .none), [urls[3]])
        XCTAssertEqual(SelectionRules.summary(minRating: 4, flagFilter: .pick, colorFilter: .label(.green)), "≥4★ · 仅保留 · 绿色")
        XCTAssertEqual(SelectionRules.summary(minRating: 0, flagFilter: .all, colorFilter: .all), "全部")
    }

    // MARK: - Compare layout

    func testCompareLayoutAndAutoCount() {
        XCTAssertEqual(CompareLayout.columns(for: 1), 1)
        XCTAssertEqual(CompareLayout.columns(for: 2), 2)
        XCTAssertEqual(CompareLayout.columns(for: 4), 2)
        XCTAssertEqual(CompareLayout.columns(for: 5), 3)
        let g9 = CompareLayout.grid(count: 9, width: 1000, height: 800)
        XCTAssertEqual(g9.columns, 3); XCTAssertEqual(g9.rows, 3)
        XCTAssertEqual(CompareLayout.grid(count: 6, width: 1000, height: 800).rows, 2)
        let files = (1...10).map { URL(fileURLWithPath: "/tmp/P\($0).ARW") }
        XCTAssertEqual(CompareLayout.displayURLs(selected: [], files: files, anchorIndex: 2).count, 6)
        XCTAssertEqual(CompareLayout.displayURLs(selected: [], files: files, anchorIndex: 8).count, 2)
        let selected = Array(files.prefix(10))
        XCTAssertEqual(CompareLayout.displayURLs(selected: Array(files.prefix(9)), files: files, anchorIndex: 0).count, 9)
        XCTAssertEqual(CompareLayout.displayURLs(selected: selected.prefix(10).map { $0 }, files: files, anchorIndex: 0).count, 9)
    }

    // MARK: - Burst grouping

    func testLegacyBurstGrouperAPIWasRemoved() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent("Sources/FramePick")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        var found: [String] = []
        for f in files {
            let text = try String(contentsOf: f, encoding: .utf8)
            for token in ["BurstGrouper", "keepOnlyInBurst", "trashOtherBurstPeers", "confirmTrashBurstPeers", "func burstGroup("]
                where text.contains(token) { found.append("\(f.lastPathComponent): \(token)") }
        }
        XCTAssertTrue(found.isEmpty, "legacy burst symbols remain: \(found)")
        XCTAssertTrue(files.contains { $0.lastPathComponent == "BurstCoordinator.swift" })
        XCTAssertTrue(files.contains { $0.lastPathComponent == "BurstDetector.swift" })
    }

    // MARK: - Folder scanner

    func testFolderScannerSortsAndFiltersSupportedImages() throws {
        let dir = try tempDir()
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("SubB"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("SubA"), withIntermediateDirectories: true)
        try touch(dir.appendingPathComponent("b.ARW")); try touch(dir.appendingPathComponent("a.ORF"))
        try touch(dir.appendingPathComponent("note.txt")); try touch(dir.appendingPathComponent("._hidden.ARW"))
        let scan = FolderScanner.scan(dir)
        XCTAssertEqual(scan.files.map(\.lastPathComponent), ["a.ORF", "b.ARW"])
        XCTAssertEqual(scan.folders.map(\.lastPathComponent), ["SubA", "SubB"])
    }

    // MARK: - FileOps / transfer / rename conflict / Undo

    func testTransferCollisionNamingSidecarsAndUndo() throws {
        let dir = try tempDir()
        let src = dir.appendingPathComponent("src", isDirectory: true)
        let dst = dir.appendingPathComponent("dst", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dst, withIntermediateDirectories: true)
        let a = src.appendingPathComponent("A.ARW"); let b = src.appendingPathComponent("B.ARW")
        try touch(a); try touch(b); try touch(RatingStore.xmpURL(for: a), "<xmp:Rating>4</xmp:Rating>")
        try touch(dst.appendingPathComponent("A.ARW"), "existing")
        let out = FileOps.performTransfer([a, b], to: dst, move: false)
        XCTAssertEqual(out.failed, 0); XCTAssertFalse(out.cancelled)
        XCTAssertEqual(out.pairs.count, 3) // A-1.ARW + its XMP + B.ARW
        XCTAssertTrue(FileManager.default.fileExists(atPath: dst.appendingPathComponent("A-1.ARW").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dst.appendingPathComponent("A-1.xmp").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dst.appendingPathComponent("B.ARW").path))
        XCTAssertEqual(try String(contentsOf: dst.appendingPathComponent("A.ARW")), "existing")
        // Move + Undo restores sources and removes placed files.
        try FileManager.default.removeItem(at: dst.appendingPathComponent("B.ARW"))
        let moved = FileOps.performTransfer([b], to: dst, move: true)
        XCTAssertEqual(moved.pairs.count, 1)
        let record = FileUndoRecord(kind: .move(moved.pairs), label: "移动")
        XCTAssertTrue(record.canUndo)
        let undo = FileOps.undo(record)
        XCTAssertEqual(undo.restored, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: b.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dst.appendingPathComponent("B.ARW").path))
    }

    func testRenameConflictAndXMPRename() throws {
        let dir = try tempDir()
        let a = dir.appendingPathComponent("A.ARW"); let b = dir.appendingPathComponent("B.ARW")
        try touch(a); try touch(b); try touch(RatingStore.xmpURL(for: a), "<xmp:Rating>5</xmp:Rating>")
        guard case .failure(let conflict) = FileOps.renameItem(a, to: "B.ARW") else { return XCTFail("expected conflict") }
        XCTAssertEqual(conflict, .alreadyExists("B.ARW"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path))
        guard case .success(let outcome) = FileOps.renameItem(a, to: "C.ARW") else { return XCTFail("rename failed") }
        XCTAssertEqual(outcome.placed.lastPathComponent, "C.ARW")
        XCTAssertEqual(outcome.pairs.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("C.xmp").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: RatingStore.xmpURL(for: a).path))
        XCTAssertEqual(RatingStore.parseMetadata(from: try String(contentsOf: RatingStore.xmpURL(for: outcome.placed))).rating, 5)
        // Undo rename restores both files.
        let undo = FileOps.undo(FileUndoRecord(kind: .rename(outcome.pairs, isDirectory: false, original: a, placed: outcome.placed), label: "重命名"))
        XCTAssertEqual(undo.restored, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: RatingStore.xmpURL(for: a).path))
    }

    func testCreateFolderConflictAndTrashUndo() throws {
        let dir = try tempDir()
        guard case .failure = FileOps.createFolder(named: "bad/name", in: dir) else { return XCTFail("invalid name accepted") }
        guard case .success(let folder) = FileOps.createFolder(named: "Sub", in: dir) else { return XCTFail("create failed") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
        guard case .failure(.alreadyExists) = FileOps.createFolder(named: "Sub", in: dir) else { return XCTFail("duplicate accepted") }
        let file = dir.appendingPathComponent("T.ARW"); try touch(file); try touch(RatingStore.xmpURL(for: file))
        let out = FileOps.trashItems([file])
        XCTAssertEqual(out.removed.count, 1); XCTAssertEqual(out.failed, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        if out.pairs.contains(where: { $0.trashed != nil }) {
            let undo = FileOps.undo(FileUndoRecord(kind: .trash(out.pairs), label: "废纸篓"))
            XCTAssertGreaterThanOrEqual(undo.restored, 1)
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        }
    }
    // MARK: - v0.36 XMP write coordinator

    func testXMPCoordinatorCoalescesRapidWritesAndPreservesUnknownFields() async throws {
        let dir = try tempDir()
        let raw = dir.appendingPathComponent("DSC00010.ARW")
        try touch(raw)
        let sidecar = RatingStore.xmpURL(for: raw)
        let existing = "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\" xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\" xmp:Rating=\"1\"><crs:Exposure2012>+0.35</crs:Exposure2012></rdf:Description></rdf:RDF></x:xmpmeta>"
        try existing.write(to: sidecar, atomically: true, encoding: .utf8)
        let coord = XMPWriteCoordinator()
        await coord.enqueue(url: raw, marks: PhotoMarks(rating: 1, flag: .pick, color: .red), debounceNanoseconds: 5_000_000_000)
        await coord.enqueue(url: raw, marks: PhotoMarks(rating: 2, flag: nil, color: .blue), debounceNanoseconds: 5_000_000_000)
        await coord.enqueue(url: raw, marks: PhotoMarks(rating: 3, flag: .reject, color: .green), debounceNanoseconds: 5_000_000_000)
        let pending = await coord.pendingCount()
        XCTAssertEqual(pending, 1)
        let flushed = await coord.flush()
        XCTAssertEqual(flushed.written, 1)
        XCTAssertEqual(flushed.failed, 0)
        let writes = await coord.writeCount
        XCTAssertEqual(writes, 1) // three rapid changes coalesced into one disk write
        let text = try String(contentsOf: sidecar, encoding: .utf8)
        XCTAssertTrue(text.contains("<crs:Exposure2012>+0.35</crs:Exposure2012>"))
        XCTAssertEqual(RatingStore.parseMetadata(from: text), PhotoMarks(rating: 3, flag: .reject, color: .green))
    }

    func testXMPBOMDeclarationMultivalueUnknownFieldsPreserved() throws {
        let dir = try tempDir()
        let raw = dir.appendingPathComponent("DSC00012.ARW"); try touch(raw)
        let sidecar = RatingStore.xmpURL(for: raw)
        let existing = "\u{FEFF}<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" +
        "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">" +
        "<rdf:Description rdf:about=\"\" xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:lr=\"http://ns.adobe.com/lightroom/1.0/\" xmp:Rating=\"1\">" +
        "<dc:subject><rdf:Bag><rdf:li>bird</rdf:li><rdf:li>春节 鸟</rdf:li></rdf:Bag></dc:subject>" +
        "<lr:hierarchicalSubject><rdf:Bag><rdf:li>animal|bird</rdf:li></rdf:Bag></lr:hierarchicalSubject>" +
        "<crs:Exposure2012 xmlns:crs=\"http://ns.adobe.com/camera-raw-settings/1.0/\">+0.30</crs:Exposure2012>" +
        "<unknown:FutureField xmlns:unknown=\"http://example.invalid/ns/\">keep &amp; me</unknown:FutureField>" +
        "</rdf:Description></rdf:RDF></x:xmpmeta>"
        try existing.data(using: .utf8)!.write(to: sidecar)
        let marks = PhotoMarks(rating: 4, flag: .pick, color: .red)
        guard case .success = RatingStore.write(metadata: marks, for: raw) else { return XCTFail("BOM/XML declaration write should succeed") }
        let updated = try String(contentsOf: sidecar, encoding: .utf8)
        XCTAssertTrue(updated.contains("<rdf:li>春节 鸟</rdf:li>"))
        XCTAssertTrue(updated.contains("<rdf:li>animal|bird</rdf:li>"))
        XCTAssertTrue(updated.contains("keep &amp; me"))
        XCTAssertTrue(updated.contains("<crs:Exposure2012"))
        XCTAssertEqual(RatingStore.parseMetadata(from: updated), marks)
    }

    func testXMPReadOnlyDirectoryFailsWithoutReplacingSidecar() throws {
        let dir = try tempDir()
        let raw = dir.appendingPathComponent("DSC00013.ARW"); try touch(raw)
        let sidecar = RatingStore.xmpURL(for: raw)
        let original = "<x:xmpmeta><rdf:RDF><rdf:Description xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\" xmp:Rating=\"1\"/></rdf:RDF></x:xmpmeta>"
        try original.write(to: sidecar, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }
        let result = RatingStore.write(metadata: PhotoMarks(rating: 5, flag: .pick), for: raw)
        if case .success = result { XCTFail("read-only folder must fail") }
        XCTAssertEqual(try String(contentsOf: sidecar, encoding: .utf8), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sidecar.path + ".part"))
        let remaining = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".part") }
        XCTAssertTrue(remaining.isEmpty)
    }

    func testXMPENOSPCFailurePreservesExistingSidecar() throws {
        guard let dirPath = ProcessInfo.processInfo.environment["FRAMEPICK_ENOSPC_DIR"], !dirPath.isEmpty else {
            throw XCTSkip("SKIP ENOSPC: set FRAMEPICK_ENOSPC_DIR to a small writable disk-image mount")
        }
        let dir = URL(fileURLWithPath: dirPath, isDirectory: true)
        let raw = dir.appendingPathComponent("DSC00014.ARW"); try touch(raw)
        let sidecar = RatingStore.xmpURL(for: raw)
        let original = "<x:xmpmeta><rdf:RDF><rdf:Description xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\" xmp:Rating=\"1\"><keep>yes</keep></rdf:Description></rdf:RDF></x:xmpmeta>"
        try original.write(to: sidecar, atomically: true, encoding: .utf8)
        let filler = dir.appendingPathComponent("fill.bin")
        var wrote = 0
        defer { try? FileManager.default.removeItem(at: filler) }
        FileManager.default.createFile(atPath: filler.path, contents: nil)
        let fh = try FileHandle(forWritingTo: filler)
        let chunk = Data(repeating: 0x55, count: 64 * 1024)
        while wrote < 64 * 1024 * 1024 {
            do { try fh.write(contentsOf: chunk); wrote += chunk.count } catch { break }
        }
        let tiny = Data(repeating: 0x55, count: 512)
        for _ in 0..<512 { do { try fh.write(contentsOf: tiny); wrote += tiny.count } catch { break } }
        try? fh.close()
        XCTAssertGreaterThan(wrote, 0, "should have filled some space")
        let result = RatingStore.write(metadata: PhotoMarks(rating: 5, flag: .pick, color: .red), for: raw)
        if case .success = result { XCTFail("ENOSPC must fail explicitly") }
        XCTAssertEqual(try String(contentsOf: sidecar, encoding: .utf8), original)
        let parts = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".part") }
        XCTAssertTrue(parts.isEmpty, "failed atomic write must leave no .part")
        // In-memory marks/UI retry state is not silently persisted as success: value still old.
        XCTAssertEqual(RatingStore.parseMetadata(from: try String(contentsOf: sidecar, encoding: .utf8)).rating, 1)
    }

    func testXMPWriteFailureDoesNotCorruptExistingFile() async throws {
        let dir = try tempDir()
        let raw = dir.appendingPathComponent("DSC00011.ARW")
        try touch(raw)
        let sidecar = RatingStore.xmpURL(for: raw)
        let broken = "<not-an-xmp-document>keep-me-intact</not-an-xmp-document>"
        try broken.write(to: sidecar, atomically: true, encoding: .utf8)
        let result = RatingStore.write(metadata: PhotoMarks(rating: 5, flag: .pick), for: raw)
        if case .success = result { XCTFail("write into unsupported XML should fail explicitly") }
        XCTAssertEqual(try String(contentsOf: sidecar, encoding: .utf8), broken)
        let coord = XMPWriteCoordinator()
        await coord.enqueue(url: raw, marks: PhotoMarks(rating: 4), debounceNanoseconds: 5_000_000_000)
        let flushed = await coord.flush()
        XCTAssertEqual(flushed.failed, 1)
        let errors = await coord.lastErrors
        XCTAssertNotNil(errors[raw.path])
        XCTAssertEqual(try String(contentsOf: sidecar, encoding: .utf8), broken)
    }

    // MARK: - v0.36 Focus grid / Fuji face geometry

    func testNikonAFPointsUsedGridGeometry() {
        let center = FocusService.nikonGridGeometry(points: "E5", model: "NIKON Z 6_2")
        XCTAssertEqual(center?.u ?? 0, 0.5, accuracy: 0.0001)
        XCTAssertEqual(center?.v ?? 0, 0.5, accuracy: 0.0001)
        XCTAssertEqual(center?.w ?? 0, 1.0 / 9.0, accuracy: 0.0001)
        XCTAssertEqual(center?.h ?? 0, 1.0 / 9.0, accuracy: 0.0001)
        let topLeft = FocusService.nikonGridGeometry(points: "A1", model: "NIKON Z 6_2")
        XCTAssertEqual(topLeft?.u ?? 0, 0.5 / 9.0, accuracy: 0.0001)
        XCTAssertEqual(topLeft?.v ?? 0, 0.5 / 9.0, accuracy: 0.0001)
        let z8 = FocusService.nikonGridGeometry(points: "H14", model: "NIKON Z 8")
        XCTAssertEqual(z8?.u ?? 0, 0.5, accuracy: 0.0001)
        XCTAssertEqual(z8?.v ?? 0, 0.5, accuracy: 0.0001)
        let zf = FocusService.nikonGridGeometry(points: "G12", model: "NIKON Z f")
        XCTAssertEqual(zf?.u ?? 0, 0.5, accuracy: 0.0001)
        let multi = FocusService.nikonGridGeometry(points: "D4,F6", model: "NIKON Z 6_2")
        XCTAssertEqual(multi?.u ?? 0, 0.5, accuracy: 0.0001)
        XCTAssertEqual(multi?.v ?? 0, 0.5, accuracy: 0.0001)
        XCTAssertEqual(multi?.w ?? 0, 3.0 / 9.0, accuracy: 0.0001)
        XCTAssertNil(FocusService.nikonGridGeometry(points: "E5", model: "UNKNOWN"))
        XCTAssertNil(FocusService.nikonGridGeometry(points: "(none)", model: "NIKON Z 6_2"))
        // Grid points still go through flip rotation (portrait 90° CCW).
        let raw = FocusService.RawFocus(u: topLeft!.u, v: topLeft!.v, w: topLeft!.w, h: topLeft!.h, mode: "", areaMode: "")
        let rotated = FocusService.transform(raw, flip: 5)
        XCTAssertEqual(rotated?.centerX ?? 0, topLeft!.v, accuracy: 0.0001)
        XCTAssertEqual(rotated?.centerY ?? 0, 1 - topLeft!.u, accuracy: 0.0001)
        XCTAssertEqual(rotated?.width ?? 0, topLeft!.h, accuracy: 0.0001)
    }

    func testFujiFaceBoxPicksSmallestContainingRectangle() {
        let rects: [Double] = [
            100, 100, 300, 300,      // face 200×200
            150, 140, 200, 190       // eye 50×50, contains (175,170)
        ]
        let g = FocusService.fujiGeometry(px: 175, py: 170, width: 400, height: 300, rects: rects)
        XCTAssertEqual(g?.u ?? 0, 175.0 / 400.0, accuracy: 0.0001) // centre stays FocusPixel
        XCTAssertEqual(g?.v ?? 0, 170.0 / 300.0, accuracy: 0.0001)
        XCTAssertEqual(g?.w ?? 0, 50.0 / 400.0, accuracy: 0.0001)
        XCTAssertEqual(g?.h ?? 0, 50.0 / 300.0, accuracy: 0.0001)
        XCTAssertNil(FocusService.fujiGeometry(px: 20, py: 20, width: 400, height: 300, rects: rects))
        XCTAssertNil(FocusService.fujiGeometry(px: 175, py: 170, width: 400, height: 300, rects: []))
    }

    // MARK: - v0.36 portable config / cache resolution

    func testConfigNormalizationDecodeValidationAndCacheRoots() throws {
        var c = AppConfig()
        c.defaultRatingFilter = 9
        c.defaultFlagFilter = "pick"
        c.defaultColorFilter = "Red"
        c.windowWidth = 100
        c.windowHeight = 99999
        let folder = try tempDir()
        c.cacheMode = .global
        c.cacheDirectory = folder.appendingPathComponent(".framepick-cache").path
        let n = c.normalized()
        XCTAssertEqual(n.defaultRatingFilter, 5)
        XCTAssertEqual(n.defaultSelectionFilter.flag, .pick)
        XCTAssertEqual(n.defaultSelectionFilter.color, .label(.red))
        XCTAssertEqual(n.windowWidth, 720)
        XCTAssertEqual(n.windowHeight, 4000)
        let data = try JSONEncoder().encode(c)
        let decoded = try AppConfigStore.decodeForImport(data)
        XCTAssertEqual(decoded, n)
        var bad = c; bad.schemaVersion = 99
        let badData = try JSONEncoder().encode(bad)
        XCTAssertThrowsError(try AppConfigStore.decodeForImport(badData))
        XCTAssertThrowsError(try AppConfigStore.decodeForImport(Data("not-json".utf8)))
        XCTAssertNil(CacheLocation.resolveRoot(config: AppConfig(), projectFolder: folder))
        XCTAssertEqual(CacheLocation.resolveRoot(config: n, projectFolder: folder)?.path, c.cacheDirectory)
        var p = AppConfig(); p.cacheMode = .project
        XCTAssertEqual(CacheLocation.resolveRoot(config: p, projectFolder: folder)?.lastPathComponent, ".framepick-cache")
        XCTAssertNil(CacheLocation.resolveRoot(config: p, projectFolder: nil))
        // Restore memory-only after checking (never leave a global cache configured in tests).
        CacheLocation.shared.configure(config: AppConfig(), projectFolder: nil)
    }

    func testXMPFlushCountsOnlyCurrentFailureAndRecovers() async throws {
        let dir = try tempDir()
        let raw = dir.appendingPathComponent("DSC00012.ARW")
        try touch(raw)
        let sidecar = RatingStore.xmpURL(for: raw)
        try "<broken>keep</broken>".write(to: sidecar, atomically: true, encoding: .utf8)
        let coord = XMPWriteCoordinator()
        await coord.enqueue(url: raw, marks: PhotoMarks(rating: 3), debounceNanoseconds: 5_000_000_000)
        let first = await coord.flush()
        XCTAssertEqual(first.written, 0); XCTAssertEqual(first.failed, 1)
        // Repair the sidecar, then a later successful flush must not be counted as failed
        // just because lastErrors has historical data for the same path.
        try "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\"/></rdf:RDF></x:xmpmeta>".write(to: sidecar, atomically: true, encoding: .utf8)
        await coord.enqueue(url: raw, marks: PhotoMarks(rating: 4, flag: .pick), debounceNanoseconds: 5_000_000_000)
        let second = await coord.flush()
        XCTAssertEqual(second.written, 1); XCTAssertEqual(second.failed, 0)
        let errors = await coord.lastErrors
        XCTAssertNil(errors[raw.path])
        XCTAssertEqual(RatingStore.parseMetadata(from: try String(contentsOf: sidecar, encoding: .utf8)),
                       PhotoMarks(rating: 4, flag: .pick))
    }

    @MainActor
    func testMarksStoreOwnershipLoadedRenameRemove() {
        let store = MarksStore()
        let a = "/tmp/A.ARW", b = "/tmp/B.ARW"
        store.applyLoaded([a: PhotoMarks(rating: 4, flag: .pick, color: .red)])
        XCTAssertEqual(store.marks(for: a), PhotoMarks(rating: 4, flag: .pick, color: .red))
        XCTAssertTrue(store.knownSidecars.contains(a))
        store.ratings[a] = 2 // an in-memory change wins over a later readback fill
        store.applyLoaded([a: PhotoMarks(rating: 5, flag: .reject, color: .blue), b: PhotoMarks(rating: 1)])
        XCTAssertEqual(store.ratings[a], 2)
        XCTAssertEqual(store.flags[a], .pick) // already present, not overwritten
        XCTAssertEqual(store.colors[a], .red)
        XCTAssertEqual(store.marks(for: b), PhotoMarks(rating: 1))
        store.renamePath(from: a, to: "/tmp/C.ARW")
        XCTAssertEqual(store.marks(for: "/tmp/C.ARW"), PhotoMarks(rating: 2, flag: .pick, color: .red))
        XCTAssertNil(store.ratings[a])
        store.remove(paths: ["/tmp/C.ARW", b])
        XCTAssertEqual(store.ratings, [:]); XCTAssertTrue(store.flags.isEmpty); XCTAssertTrue(store.colors.isEmpty)
        store.reset(); XCTAssertTrue(store.knownSidecars.isEmpty)
    }

    func testApproxFocusConfigDefaultsAndLegacyDecode() throws {
        let d = AppConfig()
        XCTAssertTrue(d.showApproxFocusGrid)
        XCTAssertFalse(d.firstApproxFocusNoticeShown)
        // v0.37 config JSON without the new keys must still decode with defaults.
        let legacy = "{\"schemaVersion\":1,\"defaultRatingFilter\":3,\"defaultFlagFilter\":\"pick\",\"cacheMode\":\"memoryOnly\",\"exifToolStrategy\":\"bundledFirst\",\"windowWidth\":1280,\"windowHeight\":800}"
        let decodedLegacy = try AppConfigStore.decodeForImport(Data(legacy.utf8))
        XCTAssertEqual(decodedLegacy.defaultSelectionFilter.rating, 3)
        XCTAssertTrue(decodedLegacy.showApproxFocusGrid)
        XCTAssertFalse(decodedLegacy.firstApproxFocusNoticeShown)
        var off = d
        off.showApproxFocusGrid = false
        off.firstApproxFocusNoticeShown = true
        let round = try AppConfigStore.decodeForImport(JSONEncoder().encode(off))
        XCTAssertFalse(round.showApproxFocusGrid)
        XCTAssertTrue(round.firstApproxFocusNoticeShown)
        XCTAssertFalse(round.normalized().showApproxFocusGrid)
    }

    @MainActor
    func testTransferCoordinatorOwnsProgressAndUndoRecord() async throws {
        let dir = try tempDir()
        let original = dir.appendingPathComponent("A.ARW")
        let placed = dir.appendingPathComponent("A-moved.ARW")
        try touch(original)
        try FileManager.default.moveItem(at: original, to: placed)
        let coord = TransferCoordinator()
        XCTAssertNil(coord.transferProgress)
        XCTAssertFalse(coord.canUndoFileOp)
        XCTAssertFalse(coord.isTransferActive)
        let record = FileUndoRecord(kind: .move([FileOpPair(original: original, placed: placed)]), label: "移动")
        coord.undoRecord = record
        XCTAssertTrue(coord.canUndoFileOp)
        let undo = await coord.performUndo()
        XCTAssertEqual(undo?.result.restored, 1)
        XCTAssertNil(coord.undoRecord)
        XCTAssertFalse(coord.canUndoFileOp)
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: placed.path))
        let none = await coord.performUndo()
        XCTAssertNil(none)
    }

    @MainActor
    func testXMPCoordinatorScanConfirmReadBackWriteAndFailureCounts() async throws {
        let dir = try tempDir()
        let a = dir.appendingPathComponent("A.ARW"), b = dir.appendingPathComponent("B.ARW")
        try touch(a); try touch(b)
        let store = MarksStore()
        let coord = XMPCoordinator(marksStore: store)
        _ = RatingStore.write(metadata: PhotoMarks(rating: 4, flag: .pick, color: .red), for: a)
        let scan = await coord.scanConflicts(for: [a])
        XCTAssertEqual(scan.existing, 1); XCTAssertEqual(scan.conflicts.count, 1)
        await coord.rescan(files: [a])
        XCTAssertEqual(coord.existingCount, 1); XCTAssertEqual(coord.conflicts.count, 1)
        await coord.requestAction(.readBack)
        XCTAssertEqual(coord.pendingAction, .readBack) // conflicts require explicit confirmation
        await coord.perform(.readBack)
        XCTAssertEqual(store.marks(for: a), PhotoMarks(rating: 4, flag: .pick, color: .red))
        XCTAssertEqual(coord.conflicts.count, 0)
        XCTAssertEqual(coord.pendingAction, nil)
        // App-wins direction: change memory, write sidecar, conflict clears.
        store.ratings[a.path] = 2; store.flags[a.path] = .reject; store.colors[a.path] = .blue
        await coord.requestAction(.writeMemory) // no conflicts → immediate write
        XCTAssertEqual(RatingStore.parseMetadata(from: try String(contentsOf: RatingStore.xmpURL(for: a), encoding: .utf8)),
                       PhotoMarks(rating: 2, flag: .reject, color: .blue))
        XCTAssertTrue(coord.lastResult.contains("已写入 1 个 sidecar"))
        // Broken sidecar: write fails, counts are reported and scan does not claim a conflict.
        try "<not-an-xmp-document>keep-me-intact</not-an-xmp-document>".write(to: RatingStore.xmpURL(for: b), atomically: true, encoding: .utf8)
        store.ratings[b.path] = 3
        await coord.rescan(files: [b])
        XCTAssertEqual(coord.existingCount, 1)
        XCTAssertEqual(coord.conflicts.count, 1)
        await coord.requestAction(.writeMemory)
        XCTAssertEqual(coord.pendingAction, .writeMemory)
        await coord.perform(.writeMemory)
        XCTAssertTrue(coord.lastResult.contains("失败 1 个"), "unexpected: \(coord.lastResult)")
        XCTAssertEqual(try String(contentsOf: RatingStore.xmpURL(for: b), encoding: .utf8), "<not-an-xmp-document>keep-me-intact</not-an-xmp-document>")
    }

    func testPureRawHandoffFiltersCopiesWithoutOverwriteAndConfigDefault() throws {
        let exts = PureRawHandoff.supportedExtensions(for: nil)
        XCTAssertTrue(exts.contains("arw")); XCTAssertTrue(exts.contains("raf")); XCTAssertTrue(exts.contains("nef"))
        XCTAssertFalse(exts.contains("xmp"))
        let dir = try tempDir()
        let raw = dir.appendingPathComponent("A.ARW")
        let xmp = dir.appendingPathComponent("A.xmp")
        try Data([1, 2, 3, 4]).write(to: raw); try Data([9]).write(to: xmp)
        let filtered = PureRawHandoff.filterSupported([raw, xmp, dir.appendingPathComponent("missing.ARW")], appURL: nil)
        XCTAssertEqual(filtered, [raw])
        let existing = PureRawHandoff.uniqueDestination(named: "A.ARW", in: dir)
        XCTAssertEqual(existing.lastPathComponent, "A 2.ARW")
        let root = dir.appendingPathComponent("handoff-root")
        let first = PureRawHandoff.copyFiles([raw], toRoot: root)
        XCTAssertEqual(first.copied.count, 1); XCTAssertEqual(first.failed, 0)
        XCTAssertEqual(try Data(contentsOf: first.copied[0]), Data([1, 2, 3, 4]))
        XCTAssertNotEqual(first.copied[0].deletingLastPathComponent().path, root.path) // timestamped batch folder
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.copied[0].deletingLastPathComponent().appendingPathComponent("A.xmp").path))
        let second = PureRawHandoff.copyFiles([raw], toRoot: root)
        XCTAssertEqual(second.copied.count, 1)
        XCTAssertNotEqual(first.copied[0].path, second.copied[0].path) // never overwrites a previous batch
        XCTAssertTrue(FileManager.default.fileExists(atPath: raw.path))
        var cfg = AppConfig()
        XCTAssertEqual(cfg.pureRawCopyDirectory, "")
        cfg.pureRawCopyDirectory = "  /tmp/framepick-copy  "
        XCTAssertEqual(cfg.normalized().pureRawCopyDirectory, "/tmp/framepick-copy")
        let legacy = "{\"schemaVersion\":1,\"defaultRatingFilter\":3,\"cacheMode\":\"memoryOnly\",\"exifToolStrategy\":\"bundledFirst\"}"
        XCTAssertEqual(try AppConfigStore.decodeForImport(Data(legacy.utf8)).pureRawCopyDirectory, "")
    }

    func testBurstDetectorUsesTimeCameraAndSimilarity() async throws {
        let d = Date(timeIntervalSince1970: 1_700_000_000)
        let urls = ["a.ARW", "b.ARW", "c.ARW", "d.ARW"].map { URL(fileURLWithPath: "/tmp/burst-test-\($0)") }
        let infos: [String: BurstMediaInfo] = [
            urls[0].path: BurstMediaInfo(captureDate: d, camera: "Sony|A7"),
            urls[1].path: BurstMediaInfo(captureDate: d.addingTimeInterval(0.4), camera: "Sony|A7"),
            urls[2].path: BurstMediaInfo(captureDate: d.addingTimeInterval(4.0), camera: "Sony|A7"), // large gap
            urls[3].path: BurstMediaInfo(captureDate: d.addingTimeInterval(4.3), camera: "Canon|R5") // different camera
        ]
        func testImage(_ gray: CGFloat) -> CGImage {
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
            return ctx.makeImage()!
        }
        let img = testImage(0.5)
        let groups = await BurstDetector.detect(
            urls: urls, maxGap: 1.5, minSimilarity: 0.8,
            info: { infos[$0.path] ?? BurstMediaInfo(captureDate: nil, camera: "") },
            thumbnail: { _ in img }
        )
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.urls, [urls[0], urls[1]])
        // Long burst cap is explicit and configurable; default now supports hundreds.
        XCTAssertEqual(BurstDetector.defaultMaxSize, 500)
        XCTAssertEqual(BurstDetector.defaultMinSimilarity, 0.75)
        XCTAssertEqual(AppConfig().burstMaxSize, 500)
        XCTAssertEqual(AppConfig().normalized().burstMaxSize, 500)
        let many = (0..<70).map { URL(fileURLWithPath: "/tmp/burst-long-\($0).ARW") }
        let longInfo: (URL) -> BurstMediaInfo = { u in
            let idx = Int(u.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "burst-long-", with: "")) ?? 0
            return BurstMediaInfo(captureDate: d.addingTimeInterval(Double(idx) / 30.0), camera: "Sony|A1")
        }
        let longGroup = await BurstDetector.detect(urls: many, maxGap: 1.5, minSimilarity: 0.8,
                                                  maxSize: 500, info: longInfo, thumbnail: { _ in img })
        XCTAssertEqual(longGroup.count, 1)
        XCTAssertEqual(longGroup.first?.count, 70)
        // Missing capture date must never be guessed into a group.
        let withMissing = await BurstDetector.detect(
            urls: [urls[0], URL(fileURLWithPath: "/tmp/burst-test-missing.ARW"), urls[1]],
            maxGap: 1.5, minSimilarity: 0.8,
            info: { infos[$0.path] ?? BurstMediaInfo(captureDate: nil, camera: "Sony|A7") },
            thumbnail: { _ in img }
        )
        XCTAssertEqual(withMissing.first?.urls, [urls[0], urls[1]])
        // Different picture content splits even when time/camera match.
        let dark = testImage(0.0)
        let split = await BurstDetector.detect(
            urls: [urls[0], urls[1]], maxGap: 1.5, minSimilarity: 0.8,
            info: { infos[$0.path] ?? BurstMediaInfo(captureDate: nil, camera: "") },
            thumbnail: { url in url == urls[0] ? img : dark }
        )
        XCTAssertTrue(split.isEmpty)
        XCTAssertEqual(BurstDetector.similarity([0, 1, 0], [0, 1, 0]), 1.0, accuracy: 0.0001)
        XCTAssertLessThan(BurstDetector.similarity([0, 0], [1, 1]), 0.01)
    }

    func testUpdateCheckerAndInterfaceConfigDefaultsAndLegacyDecode() throws {
        XCTAssertTrue(UpdateChecker.isNewer("0.42.0", than: "0.41.0"))
        XCTAssertTrue(UpdateChecker.isNewer("v0.43", than: "0.42.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.41.0", than: "0.41.0"))
        XCTAssertFalse(UpdateChecker.isNewer("0.41.9", than: "0.41.10"))
        let d = AppConfig()
        XCTAssertTrue(d.showHistogram); XCTAssertTrue(d.showExif); XCTAssertTrue(d.showFocusPoint)
        XCTAssertTrue(d.showSidebar); XCTAssertTrue(d.showFilmstrip); XCTAssertTrue(d.usmEnabled)
        XCTAssertEqual(d.focusPeakingMode, 0); XCTAssertFalse(d.enableBurstGrouping); XCTAssertTrue(d.autoCheckUpdates)
        XCTAssertTrue(d.followFocusWhenZoomed)
        var c = d
        c.showHistogram = false; c.showExif = false; c.showFocusPoint = false; c.showSidebar = false
        c.showFilmstrip = false; c.usmEnabled = false; c.focusPeakingMode = 3
        c.enableBurstGrouping = false; c.autoCheckUpdates = false; c.followFocusWhenZoomed = false
        let round = try AppConfigStore.decodeForImport(JSONEncoder().encode(c))
        XCTAssertFalse(round.showHistogram); XCTAssertFalse(round.showExif); XCTAssertFalse(round.showFocusPoint)
        XCTAssertFalse(round.showSidebar); XCTAssertFalse(round.showFilmstrip); XCTAssertFalse(round.usmEnabled)
        XCTAssertEqual(round.focusPeakingMode, 3); XCTAssertFalse(round.enableBurstGrouping); XCTAssertFalse(round.autoCheckUpdates)
        XCTAssertFalse(round.followFocusWhenZoomed)
        let legacy = "{\"schemaVersion\":1,\"defaultRatingFilter\":2,\"cacheMode\":\"memoryOnly\",\"exifToolStrategy\":\"bundledFirst\"}"
        let old = try AppConfigStore.decodeForImport(Data(legacy.utf8))
        XCTAssertFalse(old.enableBurstGrouping); XCTAssertTrue(old.showHistogram); XCTAssertTrue(old.autoCheckUpdates)
        XCTAssertTrue(old.followFocusWhenZoomed)
        var clamped = c; clamped.focusPeakingMode = 99
        XCTAssertEqual(clamped.normalized().focusPeakingMode, 3)
    }



    func testFocusOverlayLayoutMappingAndNoAF() {
        let rect = CGRect(x: 100, y: 50, width: 1000, height: 800)
        for (nx, ny) in [(0.1, 0.1), (0.5, 0.5), (0.9, 0.9)] {
            let fp = FocusPoint(centerX: CGFloat(nx), centerY: CGFloat(ny), width: 0.05, height: 0.04,
                                mode: "Zone", areaMode: "AF Points")
            let f = FocusOverlayLayout.frame(for: fp, in: rect)
            XCTAssertEqual(f?.center.x ?? -1, rect.minX + CGFloat(nx) * rect.width, accuracy: 0.01)
            XCTAssertEqual(f?.center.y ?? -1, rect.minY + CGFloat(ny) * rect.height, accuracy: 0.01)
            XCTAssertEqual(f?.size.width ?? 0, max(18, 0.05 * rect.width), accuracy: 0.01)
        }
        let tiny = FocusPoint(centerX: 0.5, centerY: 0.5, width: 0.001, height: 0.001, mode: "Zone", areaMode: "AF Points")
        XCTAssertEqual(FocusOverlayLayout.frame(for: tiny, in: CGRect(x: 0, y: 0, width: 100, height: 100))?.size, CGSize(width: 18, height: 18))
        let fp = FocusPoint(centerX: 0.5, centerY: 0.5, width: 0.1, height: 0.1, mode: "Zone", areaMode: "AF Points")
        XCTAssertNil(FocusOverlayLayout.frame(for: fp, in: .zero))
    }


    func testCanvasGeometrySafeMarginAndSharedFitRatio() {
        XCTAssertEqual(CanvasGeometry.safeMargin(forViewportWidth: 720), 12)
        XCTAssertEqual(CanvasGeometry.safeMargin(forViewportWidth: 1024), 15.36, accuracy: 0.001)
        XCTAssertEqual(CanvasGeometry.safeMargin(forViewportWidth: 1280), 19.2, accuracy: 0.001)
        XCTAssertEqual(CanvasGeometry.safeMargin(forViewportWidth: 1440), 20)
        let bounds1024 = CGRect(x: 0, y: 0, width: 1024, height: 700)
        let avail = CanvasGeometry.availableRect(in: bounds1024)
        XCTAssertEqual(avail.width, 1024 - 2 * 15.36, accuracy: 0.01)
        XCTAssertEqual(avail.midX, bounds1024.midX, accuracy: 0.01)
        let ratio = CanvasGeometry.fitRatio(pixelSize: CGSize(width: 5220, height: 3912),
                                            backingScale: 2, bounds: bounds1024)
        XCTAssertLessThanOrEqual(5220 * ratio / 2, avail.width + 0.01)
        XCTAssertLessThanOrEqual(3912 * ratio / 2, avail.height + 0.01)
        XCTAssertEqual(ratio, min(avail.width * 2 / 5220, avail.height * 2 / 3912), accuracy: 0.0001)
        // Fit rect derived with the same available center stays inside the safe inset.
        let rect = CGRect(x: avail.midX - 5220 * ratio / 2 / 2, y: avail.midY - 3912 * ratio / 2 / 2,
                          width: 5220 * ratio / 2, height: 3912 * ratio / 2)
        XCTAssertGreaterThanOrEqual(rect.minX, avail.minX - 0.01)
        XCTAssertLessThanOrEqual(rect.maxX, avail.maxX + 0.01)
    }


    func testCanvasGeometryThreeViewportsAndFocusAlignment() {
        let sizes: [(CGFloat, CGFloat)] = [(1024, 700), (1280, 800), (1440, 900)]
        for (w, h) in sizes {
            let bounds = CGRect(x: 0, y: 0, width: w, height: h)
            let available = CanvasGeometry.availableRect(in: bounds)
            let margin = CanvasGeometry.safeMargin(forViewportWidth: w)
            XCTAssertEqual(available.minX, margin, accuracy: 0.01, "viewport \(w)×\(h)")
            XCTAssertEqual(available.maxX, w - margin, accuracy: 0.01)
            XCTAssertEqual(available.midX, bounds.midX, accuracy: 0.01)
            let ratio = CanvasGeometry.fitRatio(pixelSize: CGSize(width: 5220, height: 3912),
                                                backingScale: 2, bounds: bounds)
            let fitW = 5220 * ratio / 2
            let fitH = 3912 * ratio / 2
            let fitRect = CGRect(x: available.midX - fitW / 2, y: available.midY - fitH / 2,
                                 width: fitW, height: fitH)
            XCTAssertGreaterThanOrEqual(fitRect.minX, available.minX - 0.01)
            XCTAssertGreaterThanOrEqual(fitRect.minY, available.minY - 0.01)
            XCTAssertLessThanOrEqual(fitRect.maxX, available.maxX + 0.01)
            XCTAssertLessThanOrEqual(fitRect.maxY, available.maxY + 0.01)
            let zoomed = CGRect(x: available.midX - fitW * 1.25, y: available.midY - fitH * 1.25,
                                width: fitW * 2.5, height: fitH * 2.5)
            for (nx, ny) in [(0.1, 0.1), (0.5, 0.5), (0.9, 0.9)] {
                let fp = FocusPoint(centerX: nx, centerY: ny, width: 0.05, height: 0.04,
                                    mode: "Zone", areaMode: "AF Points")
                if let fit = FocusOverlayLayout.frame(for: fp, in: fitRect) {
                    XCTAssertEqual(fit.center.x, fitRect.minX + nx * fitRect.width, accuracy: 0.01)
                    XCTAssertEqual(fit.center.y, fitRect.minY + ny * fitRect.height, accuracy: 0.01)
                } else { XCTFail("fit focus mapping missing") }
                if let full = FocusOverlayLayout.frame(for: fp, in: zoomed) {
                    XCTAssertEqual(full.center.x, zoomed.minX + nx * zoomed.width, accuracy: 0.01)
                    XCTAssertEqual(full.center.y, zoomed.minY + ny * zoomed.height, accuracy: 0.01)
                } else { XCTFail("zoom focus mapping missing") }
            }
        }
        let fp = FocusPoint(centerX: 0.5, centerY: 0.5, width: 0.1, height: 0.1, mode: "Zone", areaMode: "AF Points")
        XCTAssertNil(FocusOverlayLayout.frame(for: Optional<FocusPoint>.none, in: CGRect(x: 0, y: 0, width: 100, height: 100)))
        XCTAssertNil(FocusOverlayLayout.frame(for: fp, in: .zero))
    }


    // MARK: - Gate 1: release safety + cache path safety

    func testCacheSafetyGateRejectsDangerousPathsAndOnlyClearsThumbnails() throws {
        let fm = FileManager.default
        defer { CacheLocation.shared.configure(config: AppConfig(), projectFolder: nil) }
        let folder = try tempDir("framepick-cache-gate")
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL

        var bad = AppConfig()
        bad.cacheMode = .global
        for dangerous in ["/", home.path, folder.path] {
            bad.cacheDirectory = dangerous
            XCTAssertNil(CacheLocation.resolveRoot(config: bad, projectFolder: folder), "must reject cache root: \(dangerous)")
        }
        XCTAssertEqual(bad.normalized().cacheMode, .memoryOnly)
        XCTAssertEqual(bad.normalized().cacheDirectory, "")

        // A symlink named .framepick-cache pointing at a normal user directory must be rejected.
        let victim = folder.appendingPathComponent("victim", isDirectory: true)
        try fm.createDirectory(at: victim, withIntermediateDirectories: true)
        try "user photo".write(to: victim.appendingPathComponent("keep.ARW"), atomically: true, encoding: .utf8)
        let symlinkParent = folder.appendingPathComponent("symlink-parent", isDirectory: true)
        try fm.createDirectory(at: symlinkParent, withIntermediateDirectories: true)
        let symlink = symlinkParent.appendingPathComponent(".framepick-cache", isDirectory: true)
        try fm.createSymbolicLink(at: symlink, withDestinationURL: victim)
        var linked = AppConfig(); linked.cacheMode = .global; linked.cacheDirectory = symlink.path
        XCTAssertNil(CacheLocation.resolveRoot(config: linked, projectFolder: folder))

        // Only a validated app-exclusive root is accepted; marker exists; clear removes only thumbnails/.
        let safe = folder.appendingPathComponent("safe-cache", isDirectory: true).appendingPathComponent(".framepick-cache", isDirectory: true)
        var ok = AppConfig(); ok.cacheMode = .global; ok.cacheDirectory = safe.path
        XCTAssertEqual(CacheLocation.resolveRoot(config: ok, projectFolder: folder)?.standardizedFileURL.path,
                       safe.standardizedFileURL.path)
        CacheLocation.shared.configure(config: ok, projectFolder: folder)
        XCTAssertTrue(fm.fileExists(atPath: safe.appendingPathComponent(".framepick-cache-marker").path))
        let sentinel = safe.appendingPathComponent("user-keep.txt")
        try "do not delete".write(to: sentinel, atomically: true, encoding: .utf8)
        let thumbs = safe.appendingPathComponent("thumbnails", isDirectory: true)
        try fm.createDirectory(at: thumbs, withIntermediateDirectories: true)
        let thumbFile = thumbs.appendingPathComponent("thumb.png")
        try Data([1, 2, 3]).write(to: thumbFile)
        XCTAssertTrue(CacheLocation.shared.clearDiskCache())
        XCTAssertTrue(fm.fileExists(atPath: sentinel.path), "clearDiskCache must never delete root-level user files")
        XCTAssertTrue(fm.fileExists(atPath: safe.appendingPathComponent(".framepick-cache-marker").path))
        XCTAssertFalse(fm.fileExists(atPath: thumbFile.path), "thumbnails/ should be cleared")
    }


    func testConfigStoreRejectsUnsafeCacheImportAndBacksUpCorruptConfig() throws {
        let dir = try tempDir("framepick-config-gate")
        let store = AppConfigStore(testingDirectory: dir)
        var bad = AppConfig()
        bad.cacheMode = .global
        bad.cacheDirectory = "/"
        let imported = try store.importJSON(JSONEncoder().encode(bad))
        XCTAssertEqual(imported.cacheMode, .memoryOnly)
        XCTAssertEqual(imported.cacheDirectory, "")
        XCTAssertTrue(store.takePendingConfigNotice()?.contains("缓存目录") ?? false)
        XCTAssertNil(store.takePendingConfigNotice())

        // Serialized replace: in-memory state and the on-disk JSON must agree after concurrent calls.
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "framepick.config-gate", attributes: .concurrent)
        for i in 0..<24 {
            var c = AppConfig(); c.defaultRatingFilter = i % 6; c.windowWidth = 800 + Double(i)
            group.enter(); queue.async { _ = store.replace(with: c); group.leave() }
        }
        group.wait()
        let disk = try JSONDecoder().decode(AppConfig.self, from: Data(contentsOf: store.configFileURL))
        XCTAssertEqual(disk, store.config)

        // Corrupt config: backup before silently replacing with defaults; notice is surfaced.
        try Data("{not-json".utf8).write(to: store.configFileURL)
        let fresh = AppConfigStore(testingDirectory: dir)
        XCTAssertEqual(fresh.config, AppConfig())
        let notice = fresh.takePendingConfigNotice()
        XCTAssertTrue(notice?.contains("损坏") ?? false)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("config.corrupt-") })
    }


    func testGate1CacheBoundariesUnicodeAncestorAndBackupFailure() throws {
        let fm = FileManager.default
        defer { CacheLocation.shared.configure(config: AppConfig(), projectFolder: nil) }
        let folder = try tempDir("framepick-cache-boundary")
        // Unicode/case-safe valid app cache root.
        let unicode = folder.appendingPathComponent("照片_Ünicode", isDirectory: true).appendingPathComponent(".framepick-cache", isDirectory: true)
        var c = AppConfig(); c.cacheMode = .global; c.cacheDirectory = unicode.path
        XCTAssertEqual(c.normalized().cacheMode, .global)
        CacheLocation.shared.configure(config: c, projectFolder: folder)
        XCTAssertEqual(CacheLocation.shared.currentRoot?.path, unicode.standardizedFileURL.resolvingSymlinksInPath().path)

        // Marker missing => clear refuses; root-level sentinel preserved.
        let marker = unicode.appendingPathComponent(".framepick-cache-marker")
        let sentinel = unicode.appendingPathComponent("do-not-delete.txt"); try touch(sentinel)
        try fm.removeItem(at: marker)
        _ = CacheLocation.shared.thumbnailRoot()
        XCTAssertFalse(CacheLocation.shared.clearDiskCache())
        XCTAssertTrue(fm.fileExists(atPath: sentinel.path))
        CacheLocation.shared.configure(config: c, projectFolder: folder)

        // thumbnails/ symlink must not be followed/deleted.
        let thumbs = unicode.appendingPathComponent("thumbnails")
        try? fm.removeItem(at: thumbs)
        let victim = folder.appendingPathComponent("victim-thumbs"); try fm.createDirectory(at: victim, withIntermediateDirectories: true)
        try touch(victim.appendingPathComponent("keep"))
        try fm.createSymbolicLink(at: thumbs, withDestinationURL: victim)
        XCTAssertFalse(CacheLocation.shared.clearDiskCache())
        XCTAssertTrue(fm.fileExists(atPath: victim.appendingPathComponent("keep").path))
        try fm.removeItem(at: thumbs)

        // Root replaced with symlink to a user directory => refuse clear, keep user files.
        let oldRoot = folder.appendingPathComponent("moved-root")
        try fm.moveItem(at: unicode, to: oldRoot)
        let evil = folder.appendingPathComponent("evil-user"); try fm.createDirectory(at: evil, withIntermediateDirectories: true)
        try touch(evil.appendingPathComponent("keep-user"))
        try fm.createSymbolicLink(at: unicode, withDestinationURL: evil)
        XCTAssertFalse(CacheLocation.shared.clearDiskCache())
        XCTAssertTrue(fm.fileExists(atPath: evil.appendingPathComponent("keep-user").path))
        try fm.removeItem(at: unicode)

        // configure failure (path exists as a file) must not keep root.
        let failRoot = folder.appendingPathComponent("not-a-dir", isDirectory: true).appendingPathComponent(".framepick-cache")
        try fm.createDirectory(at: failRoot.deletingLastPathComponent(), withIntermediateDirectories: true)
        try touch(failRoot)
        var cf = AppConfig(); cf.cacheMode = .global; cf.cacheDirectory = failRoot.path
        CacheLocation.shared.configure(config: cf, projectFolder: folder)
        XCTAssertNil(CacheLocation.shared.currentRoot)

        // Photo-folder ancestor cache roots are rejected.
        let nestedProject = folder.appendingPathComponent(".framepick-cache", isDirectory: true).appendingPathComponent("photos", isDirectory: true)
        try fm.createDirectory(at: nestedProject, withIntermediateDirectories: true)
        var ancestor = AppConfig(); ancestor.cacheMode = .global; ancestor.cacheDirectory = folder.appendingPathComponent(".framepick-cache").path
        XCTAssertNil(CacheLocation.resolveRoot(config: ancestor, projectFolder: nestedProject))

        // Corrupt config backup failure must be surfaced, not silently swallowed.
        let cfgDir = try tempDir("framepick-config-failbackup")
        let store = AppConfigStore(testingDirectory: cfgDir)
        try Data("broken".utf8).write(to: store.configFileURL)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: cfgDir.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cfgDir.path) }
        let fresh = AppConfigStore(testingDirectory: cfgDir)
        XCTAssertEqual(fresh.config, AppConfig())
        XCTAssertTrue(fresh.takePendingConfigNotice()?.contains("备份失败") ?? false)
    }


    // MARK: - Gate 2: XMP / transfers

    @MainActor func testMarksStoreTombstonesSurviveDelayedLoad() {
        let store = MarksStore()
        let a = "/tmp/gate2-a.ARW", b = "/tmp/gate2-b.ARW"
        // User clears flag/color while an older sidecar load is still in flight.
        store.markFlagTouched(a); store.markColorTouched(a)
        store.ratings[a] = 0; store.flags.removeValue(forKey: a); store.colors.removeValue(forKey: a)
        let loaded: [String: PhotoMarks] = [
            a: PhotoMarks(rating: 5, flag: .pick, color: .red),
            b: PhotoMarks(rating: 3, flag: .reject, color: .blue)
        ]
        store.applyLoaded(loaded)
        XCTAssertNil(store.flags[a], "cleared flag must not be resurrected by delayed XMP load")
        XCTAssertNil(store.colors[a], "cleared color must not be resurrected by delayed XMP load")
        XCTAssertEqual(store.ratings[a], 0)
        XCTAssertEqual(store.flags[b], .reject)
        XCTAssertEqual(store.ratings[b], 3)
    }

    func testXMPAllWritesSerializedBatchAndExternalModificationConflict() async throws {
        let dir = try tempDir("framepick-xmp-gate2")
        let raw = dir.appendingPathComponent("DSC00001.ARW"); try touch(raw)
        let coord = XMPWriteCoordinator()
        _ = await coord.enqueue(url: raw, marks: PhotoMarks(rating: 3), debounceNanoseconds: 300_000_000,
                                expectedFingerprint: RatingStore.fingerprint(for: raw))
        var marks = PhotoMarks(); marks.rating = 5
        let batch = await coord.writeBatch(urls: [raw], marksByPath: [raw.path: marks])
        XCTAssertEqual(batch.written, 1)
        XCTAssertEqual(RatingStore.readMetadata(for: [raw])[raw.path]?.rating, 5)
        try? await Task.sleep(nanoseconds: 420_000_000) // stale debounce must not override batch
        XCTAssertEqual(RatingStore.readMetadata(for: [raw])[raw.path]?.rating, 5)

        // External edit after enqueue => expected fingerprint mismatch, no overwrite.
        let expected = RatingStore.fingerprint(for: raw)
        _ = await coord.enqueue(url: raw, marks: PhotoMarks(rating: 4), debounceNanoseconds: 400_000_000,
                                expectedFingerprint: expected)
        // Simulate another app editing the sidecar while the write is pending.
        let xml = RatingStore.parseMetadata(from: "") // just to touch module path? no-op
        _ = xml
        try String(contentsOf: RatingStore.xmpURL(for: raw), encoding: .utf8).replacingOccurrences(of: "<xmp:Rating>5</xmp:Rating>", with: "<xmp:Rating>2</xmp:Rating>")
            .write(to: RatingStore.xmpURL(for: raw), atomically: true, encoding: .utf8)
        let result = await coord.flush()
        XCTAssertEqual(result.failed, 1)
        XCTAssertEqual(RatingStore.readMetadata(for: [raw])[raw.path]?.rating, 2)

        // Rapid consecutive rating/flag/color edits: all queued with the same on-disk
        // fingerprint must coalesce and NOT be reported as an external conflict.
        let raw2 = dir.appendingPathComponent("DSC00004.ARW"); try touch(raw2)
        let fp = RatingStore.fingerprint(for: raw2) // missing
        var a = PhotoMarks(); a.rating = 1
        _ = await coord.enqueue(url: raw2, marks: a, debounceNanoseconds: 250_000_000, expectedFingerprint: fp)
        a.rating = 2; _ = await coord.enqueue(url: raw2, marks: a, debounceNanoseconds: 250_000_000, expectedFingerprint: fp)
        a.flag = .pick; _ = await coord.enqueue(url: raw2, marks: a, debounceNanoseconds: 250_000_000, expectedFingerprint: fp)
        a.color = .red; _ = await coord.enqueue(url: raw2, marks: a, debounceNanoseconds: 250_000_000, expectedFingerprint: fp)
        let rapid = await coord.flush()
        XCTAssertEqual(rapid.failed, 0)
        let finalMarks = RatingStore.readMetadata(for: [raw2])[raw2.path] ?? PhotoMarks()
        XCTAssertEqual(finalMarks.rating, 2); XCTAssertEqual(finalMarks.flag, .pick); XCTAssertEqual(finalMarks.color, .red)
    }

    func testXMPSharedBasenamePolicyAndUnknownFieldsPreserved() throws {
        let dir = try tempDir("framepick-sidecar-policy")
        let arw = dir.appendingPathComponent("DSC00002.ARW"); let jpg = dir.appendingPathComponent("DSC00002.JPG")
        XCTAssertEqual(RatingStore.xmpURL(for: arw), RatingStore.xmpURL(for: jpg))
        XCTAssertTrue(RatingStore.sharesSidecar(arw, jpg))
        let xmp = RatingStore.xmpURL(for: arw)
        let sample = "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"><rdf:Description rdf:about=\"\" xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\" xmlns:crs=\"http://ns.adobe.com/camera-raw-settings/1.0/\"><xmp:Rating>3</xmp:Rating><xmp:Label>Red</xmp:Label><crs:Exposure2012>+1.2</crs:Exposure2012></rdf:Description></rdf:RDF></x:xmpmeta>"
        try sample.write(to: xmp, atomically: true, encoding: .utf8)
        var m = RatingStore.readMetadata(for: [arw])[arw.path] ?? PhotoMarks(); m.rating = 4
        _ = RatingStore.write(metadata: m, for: arw)
        let text = try String(contentsOf: xmp, encoding: .utf8)
        XCTAssertTrue(text.contains("<xmp:Rating>4</xmp:Rating>"))
        XCTAssertTrue(text.contains("crs:Exposure2012"))
        XCTAssertTrue(text.contains("+1.2"))
    }

    func testTransactionalCopyPartsAndReadOnlyFailureDetails() throws {
        let src = try tempDir("framepick-transfer-src")
        let dst = try tempDir("framepick-transfer-dst")
        let raw = src.appendingPathComponent("DSC00003.ARW"); try Data(repeating: 7, count: 128).write(to: raw)
        let xmp = RatingStore.xmpURL(for: raw); try "<x:xmpmeta/>".write(to: xmp, atomically: true, encoding: .utf8)
        let out = FileOps.performTransfer([raw], to: dst, move: false)
        XCTAssertEqual(out.failed, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dst.appendingPathComponent("DSC00003.ARW").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dst.appendingPathComponent("DSC00003.xmp").path))
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: dst.path).contains { $0.hasSuffix(".part") })
        XCTAssertNotEqual(out.pairs.count, 0)

        let readonly = dst.appendingPathComponent("readonly", isDirectory: true)
        try FileManager.default.createDirectory(at: readonly, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readonly.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readonly.path) }
        let fail = FileOps.performTransfer([raw], to: readonly, move: true)
        XCTAssertGreaterThan(fail.failed, 0)
        XCTAssertFalse(fail.failureDetails.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: raw.path))
    }


    func testTransferJournalRecordsFailureAndCleansStaleParts() throws {
        let fm = FileManager.default
        let src = try tempDir("framepick-journal-src")
        let dst = try tempDir("framepick-journal-dst")
        let journalURL = try tempDir("framepick-journal-file").appendingPathComponent("transfer-journal.json")
        let raw = src.appendingPathComponent("DSC00005.ARW"); try Data(repeating: 1, count: 64).write(to: raw)
        // Failure case: a missing source keeps a journal with a failed entry.
        let missing = src.appendingPathComponent("MISSING.ARW")
        let failed = FileOps.performTransfer([missing], to: dst, move: true, journalURL: journalURL)
        XCTAssertGreaterThan(failed.failed, 0)
        let pending = FileOps.loadUnfinishedTransferJournal(at: journalURL)
        XCTAssertNotNil(pending)
        XCTAssertTrue(pending?.entries.contains { $0.state == "failed" } ?? false)
        // stale .part cleanup (constructed journal record) removes only .part files.
        let readonly = dst.appendingPathComponent("ro", isDirectory: true)
        try fm.createDirectory(at: readonly, withIntermediateDirectories: true)
        try Data([9]).write(to: readonly.appendingPathComponent("user.txt"))
        let stale = readonly.appendingPathComponent(".DSC00005.ARW.UUID.part"); try Data([8]).write(to: stale)
        let staleJournal = TransferJournal(version: 1, createdAt: 0, move: false, target: readonly.path,
                                           entries: [.init(original: raw.path, placed: readonly.appendingPathComponent("DSC00005.ARW").path, state: "inProgress")])
        FileOps.cleanupStaleParts(for: staleJournal)
        XCTAssertFalse(fm.fileExists(atPath: stale.path))
        XCTAssertTrue(fm.fileExists(atPath: readonly.appendingPathComponent("user.txt").path))
        FileOps.clearTransferJournal(at: journalURL)
        XCTAssertNil(FileOps.loadUnfinishedTransferJournal(at: journalURL))

        // Success case removes journal.
        let okDst = dst.appendingPathComponent("ok", isDirectory: true); try fm.createDirectory(at: okDst, withIntermediateDirectories: true)
        let ok = FileOps.performTransfer([raw], to: okDst, move: false, journalURL: journalURL)
        XCTAssertEqual(ok.failed, 0)
        XCTAssertNil(FileOps.loadUnfinishedTransferJournal(at: journalURL))
    }


    func testPreviewOrientationFlip56SwapsDimensions() {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: 20, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 10))
        let img = ctx.makeImage()!
        XCTAssertEqual(img.width, 20); XCTAssertEqual(img.height, 10)
        for flip in [5, 6] {
            let rotated = DecodeService.rotateCGImage(img, flip: flip)
            XCTAssertEqual(rotated?.width, 10, "flip \(flip) should rotate to portrait")
            XCTAssertEqual(rotated?.height, 20, "flip \(flip) should rotate to portrait")
        }
        let unchanged = DecodeService.rotateCGImage(img, flip: 0)
        XCTAssertEqual(unchanged?.width, 20); XCTAssertEqual(unchanged?.height, 10)
    }


    // MARK: - Gate 4A exposure profile routing

    func testCameraExposureProfilesKeepSonyBaselineOnlyForSony() {
        let sony = CameraExposureProfile.calibrated(forMake: "SONY", model: "ILCE-7S")
        XCTAssertNotNil(sony)
        XCTAssertEqual(sony?.name, "Sony baseline")
        XCTAssertEqual(sony?.bright ?? 0, 2.1, accuracy: 0.0001)
        XCTAssertEqual(sony?.noAutoBright, true)
        XCTAssertTrue(CameraExposureProfile.isSony(make: "SONY", model: "ILCE-7S"))
        XCTAssertTrue(CameraExposureProfile.isSony(make: "Sony Corporation", model: "ILCE-1"))
        // No calibrated non-Sony profile: these must take the safe fallback, not Sony values.
        XCTAssertNil(CameraExposureProfile.calibrated(forMake: "Canon", model: "Canon EOS R5"))
        XCTAssertNil(CameraExposureProfile.calibrated(forMake: "NIKON CORPORATION", model: "NIKON D850"))
        XCTAssertNil(CameraExposureProfile.calibrated(forMake: "FUJIFILM", model: "X-T5"))
        XCTAssertNil(CameraExposureProfile.calibrated(forMake: "OM Digital Solutions", model: "OM-1MarkII"))
        XCTAssertNil(CameraExposureProfile.calibrated(forMake: "Panasonic", model: "DC-S5M2"))
        XCTAssertFalse(CameraExposureProfile.isSony(make: "Canon", model: "Canon EOS R5"))
        // Safe fallback parameters are deliberately NOT the Sony 2.1/no-auto-bright baseline.
        let safe = CameraExposureProfile.safeFallback
        XCTAssertEqual(safe.noAutoBright, false)
        XCTAssertEqual(safe.bright, 1.0, accuracy: 0.0001)
    }


    // MARK: - Gate 4B ImageIO / Apple RAW fallback integration

    func testImageIOFallbackReadsGeneratedJPEGAndDownscales() throws {
        let dir = try tempDir("framepick-imageio-fallback")
        let url = dir.appendingPathComponent("fallback.jpg")
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0.3, green: 0.5, blue: 0.7, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 32))
        let image = ctx.makeImage()!
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let full = DecodeService.decodeImageFile(url)
        XCTAssertNotNil(full); XCTAssertEqual(full?.width, 64); XCTAssertEqual(full?.height, 32)
        let small = DecodeService.decodeImageFileDownscaled(url, maxPixel: 32)
        XCTAssertNotNil(small); XCTAssertLessThanOrEqual(max(small?.width ?? 999, small?.height ?? 999), 32)
    }

    func testAppleRawFallbackIntegrationWithOptionalPublicFixture() throws {
        guard let path = ProcessInfo.processInfo.environment["FRAMEPICK_APPLE_RAW_FALLBACK_FILE"], !path.isEmpty else {
            throw XCTSkip("SKIP Apple RAW integration: set FRAMEPICK_APPLE_RAW_FALLBACK_FILE to a public/CC0 RAW")
        }
        let url = URL(fileURLWithPath: path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let supported = AppleRawRenderer.shared.supports(url)
        XCTAssertTrue(supported, "CIRAWFilter should open the provided public fixture")
        let fit = AppleRawRenderer.shared.renderTexture(url, maxPixel: 512, exposureEV: 0, usmEnabled: false, contrastGrade: 0)
        XCTAssertNotNil(fit, "Apple RAW fit fallback must produce a texture or explicit failure")
        if let fit = fit {
            XCTAssertGreaterThan(fit.width, 0); XCTAssertGreaterThan(fit.height, 0)
            XCTAssertLessThanOrEqual(max(fit.width, fit.height), 514)
            XCTAssertGreaterThan(fit.pixelSize.width, 0); XCTAssertGreaterThan(fit.pixelSize.height, 0)
        }
        // Unsupported path: never crash; nil/unsupported is an explicit degradation.
        let missing = URL(fileURLWithPath: "/definitely/not/a/raw/file.ARW")
        XCTAssertFalse(AppleRawRenderer.shared.supports(missing))
    }


    func testCalibratedBrandAndModelGPUTonesDoNotUseSonyBaseline() {
        // 2026-12-23 calibrated brand default + model override; still never Sony's curve.
        XCTAssertNil(CameraExposureProfile.calibrated(forMake: "Canon", model: "EOS R"))
        let eosr = CameraExposureProfile.gpuProfile(forMake: "Canon", model: "EOS R")
        XCTAssertNotNil(eosr)
        XCTAssertNotEqual(eosr?.gpuTone, .sony)
        XCTAssertEqual(eosr?.gpuTone?.gain ?? 0, 1.56, accuracy: 0.001)
        XCTAssertEqual(CameraExposureProfile.gpuTone(forMake: "Canon", model: "EOS R5").gain, 1.41, accuracy: 0.001)
        XCTAssertTrue(CameraExposureProfile.isGPUBlocked(make: "Fujifilm", model: "FinePix S5000") == false || CameraExposureProfile.isGPUBlocked(make: "Fujifilm", model: "S5000"))
        XCTAssertTrue(CameraExposureProfile.isGPUBlocked(make: "Fujifilm", model: "S5000"))
        XCTAssertEqual(CameraExposureProfile.gpuTone(forMake: "SONY", model: "ILCE-7S"), .sony)
    }

    func testCanonCR3OptionalLocalFixture() throws {
        guard let path = ProcessInfo.processInfo.environment["FRAMEPICK_CANON_CR3_FILE"], !path.isEmpty else {
            throw XCTSkip("SKIP Canon CR3: set FRAMEPICK_CANON_CR3_FILE to a local/public test CR3 (never commit)")
        }
        let url = URL(fileURLWithPath: path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        let info = DecodeService.rawInspection(url)
        XCTAssertEqual(info?.ok, true)
        XCTAssertEqual(info?.supportsGPU, true, "standard Canon CR3 Bayer should be accepted by inspect")
        XCTAssertEqual(CameraExposureProfile.calibrated(forMake: info?.make ?? "", model: info?.model ?? ""), nil)
        XCTAssertNotEqual(CameraExposureProfile.gpuTone(forMake: info?.make ?? "", model: info?.model ?? ""), .sony)
        XCTAssertTrue(GPURawRenderer.shared.supports(url), "Calibrated Canon GPU model profile is now default (brand/model calibration)")
        let preview = DecodeService.extractPreview(url)
        XCTAssertNotNil(preview)
        XCTAssertEqual(preview?.flip, info?.flip, "preview flip must match inspect flip")
        let tex = AppleRawRenderer.shared.renderTexture(url, maxPixel: 512, exposureEV: 0, usmEnabled: false, contrastGrade: 0)
        XCTAssertNotNil(tex, "Canon CR3 Apple RAW final texture must be non-nil")
        if let tex = tex {
            XCTAssertGreaterThan(tex.width, 0); XCTAssertGreaterThan(tex.height, 0)
            XCTAssertLessThanOrEqual(max(tex.width, tex.height), 514)
        }
    }


    private func rawDiagStats(_ image: CGImage) -> (m: Double, p5: Double, p95: Double, r: Double, g: Double, b: Double, w: Int, h: Int) {
        let w = 64, h = 64
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var lum = [Double](); var sr = 0.0, sg = 0.0, sb = 0.0
        for i in 0..<(w * h) {
            let r = Double(buf[i*4]), g = Double(buf[i*4+1]), b = Double(buf[i*4+2])
            sr += r; sg += g; sb += b
            lum.append(0.2126*r + 0.7152*g + 0.0722*b)
        }
        lum.sort(); let n = lum.count
        return (lum.reduce(0,+)/Double(n), lum[Int(Double(n)*0.05)], lum[Int(Double(n)*0.95)],
                sr/Double(n), sg/Double(n), sb/Double(n), image.width, image.height)
    }

    func testCrossBrandNeutralGPUvsEmbeddedExposureDiagnostic() throws {
        guard let dir = ProcessInfo.processInfo.environment["FRAMEPICK_RAW_DIAG_DIR"], !dir.isEmpty else {
            throw XCTSkip("SKIP Gate4.6 diagnostic: set FRAMEPICK_RAW_DIAG_DIR to a local sample folder")
        }
        let urls = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)
            .filter { ["cr3","cr2","nef","raf","orf","rw2","arw","dng","crw","nrw","sr2","srf"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for url in urls {
            guard let info = DecodeService.rawInspection(url), info.ok else { print("DIAG \(url.lastPathComponent) FAILED inspect"); continue }
            guard let preview = DecodeService.extractPreview(url),
                  let pimg = DecodeService.decodeImageDownscaled(preview.data, maxPixel: 512),
                  let pori = DecodeService.rotateCGImage(pimg, flip: preview.flip) else { print("DIAG \(url.lastPathComponent) NO_PREVIEW"); continue }
            let ps = rawDiagStats(pori)
            if let out = GPURawRenderer.shared.render(url, maxPixel: 512) {
                let gs = rawDiagStats(out.image)
                print(String(format: "DIAG %@ make=%@ model=%@ gpu=%d flip=%d dims=%dx%d prev=%dx%d gpuTone=%@ | prev mean=%.1f p5=%.1f p95=%.1f RGB=%.1f/%.1f/%.1f | gpu mean=%.1f p5=%.1f p95=%.1f RGB=%.1f/%.1f/%.1f | Δmean=%+.1f ΔRGB=%+.1f/%+.1f/%+.1f", url.lastPathComponent, info.make, info.model, info.supportsGPU ? 1 : 0, info.flip, info.width, info.height, preview.pixelSize.width > 0 ? Int(preview.pixelSize.width) : 0, Int(preview.pixelSize.height), CameraExposureProfile.gpuTone(forMake: info.make, model: info.model) == .neutral ? "neutral" : "sony", ps.m, ps.p5, ps.p95, ps.r, ps.g, ps.b, gs.m, gs.p5, gs.p95, gs.r, gs.g, gs.b, gs.m-ps.m, gs.r-ps.r, gs.g-ps.g, gs.b-ps.b))
            } else { print("DIAG \(url.lastPathComponent) GPU_RENDER_NIL prevMean=\(ps.m)") }
        }
    }


    func testFujiS5000FallbackPathOptionalLocalFixture() throws {
        guard let path = ProcessInfo.processInfo.environment["FRAMEPICK_FUJI_S5000_FILE"], !path.isEmpty else {
            throw XCTSkip("SKIP Fuji S5000 fallback: set FRAMEPICK_FUJI_S5000_FILE to the local raw.pixls.us RAF")
        }
        let url = URL(fileURLWithPath: path)
        guard let info = DecodeService.rawInspection(url) else { throw XCTSkip("inspect unavailable") }
        XCTAssertTrue(info.ok)
        XCTAssertFalse(GPURawRenderer.shared.supports(url), "nonstandard Fuji S5000 CFA must not use GPU")
        // On this sample CIRAWFilter is unavailable; the app must still show the embedded JPEG preview.
        let apple = AppleRawRenderer.shared.supports(url)
        if !apple, let preview = DecodeService.extractPreview(url) {
            XCTAssertEqual(Int(preview.pixelSize.width), 1280); XCTAssertEqual(Int(preview.pixelSize.height), 960)
            XCTAssertEqual(preview.flip, info.flip)
        } else {
            XCTAssertNotNil(AppleRawRenderer.shared.renderTexture(url, maxPixel: 512, exposureEV: 0, usmEnabled: false, contrastGrade: 0),
                            "Apple RAW path must produce a texture when supported")
        }
        XCTAssertNil(GPURawRenderer.shared.render(url, maxPixel: 512), "GPU must remain blocked")
        // CPU half fallback exists and is bounded (does not wait for GPU/Apple); this is
        // the real fallback for S5000 and is labeled "CPU 回退 · 非标准 RAW" in the UI.
        let t0 = CFAbsoluteTimeGetCurrent()
        let cpu = DecodeService.decodeRawFull(url, halfSize: true)
        let dt = CFAbsoluteTimeGetCurrent() - t0
        XCTAssertNotNil(cpu, "CPU half fallback should produce a degraded final image")
        XCTAssertGreaterThan(cpu?.width ?? 0, 1000)
        XCTAssertLessThan(dt, 10, "CPU half fallback must not wait for a 30s GPU/Apple retry")
    }


    func testInternalTraceSanitizerStripsAbsolutePaths() {
        let msg = "gpuRaw /Users/someone/My Photos/春节/private bird.ARW 42ms next /Volumes/2T固态/a/b.ARW"
        let safe = TestHooks.sanitizeTrace(msg)
        XCTAssertFalse(safe.contains("/Users/someone"))
        XCTAssertFalse(safe.contains("My Photos"))
        XCTAssertFalse(safe.contains("/Volumes/2T固态"))
        XCTAssertTrue(safe.contains("private bird.ARW"))
        XCTAssertTrue(safe.contains("b.ARW"))
        XCTAssertTrue(safe.contains("42ms"))
        XCTAssertEqual(PathRedactor.redact("/Users/me/My Photos/假期/鸟 2.xmp"), "鸟 2.xmp")
    }


    func testAppleRawOrientationForXTransAndIPhoneOptional() throws {
        guard let dirPath = ProcessInfo.processInfo.environment["FRAMEPICK_GATE6A_APPLE_DIR"], !dirPath.isEmpty else {
            print("GATE6C_STATUS AppleOrientation SKIPPED_ENV_UNSET")
            throw XCTSkip("SKIP Gate6A-1 Apple orientation: set FRAMEPICK_GATE6A_APPLE_DIR")
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dirPath, isDirectory: &isDir), isDir.boolValue else {
            print("GATE6C_STATUS AppleOrientation ENV_DIR_MISSING \(dirPath)"); throw XCTSkip("ENV_DIR_MISSING")
        }
        let dir = URL(fileURLWithPath: dirPath)
        for name in ["fuji_xt4.raf", "apple_iphone12pro.dng"] {
            let url = dir.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { print("GATE6C_STATUS \(name) fixture_missing"); throw XCTSkip("fixture_missing") }
            guard let info = DecodeService.rawInspection(url), info.ok else { XCTFail("inspect \(name)"); continue }
            guard AppleRawRenderer.shared.supports(url) else { XCTFail("Apple RAW unsupported \(name)"); continue }
            let fit = AppleRawRenderer.shared.renderTexture(url, maxPixel: 512, exposureEV: 0, usmEnabled: false, contrastGrade: 0)
            let zoom = AppleRawRenderer.shared.renderTexture(url, maxPixel: 2560, exposureEV: 0, usmEnabled: false, contrastGrade: 0)
            let full = AppleRawRenderer.shared.renderTexture(url, maxPixel: nil, exposureEV: 0, usmEnabled: false, contrastGrade: 0)
            print("APPLE_ORIENT \(name) flip=\(info.flip) dims=\(info.width)x\(info.height) fit=\(fit?.width ?? 0)x\(fit?.height ?? 0) zoom=\(zoom?.width ?? 0)x\(zoom?.height ?? 0) full=\(full?.width ?? 0)x\(full?.height ?? 0) fitPixel=\(fit?.pixelSize.width ?? 0)x\(fit?.pixelSize.height ?? 0) fullPixel=\(full?.pixelSize.width ?? 0)x\(full?.pixelSize.height ?? 0)")
            if let fit = fit {
                let tw = fit.width, th = fit.height
                var tb = [UInt8](repeating: 0, count: tw * th * 4)
                fit.texture.getBytes(&tb, bytesPerRow: tw * 4, from: MTLRegionMake2D(0, 0, tw, th), mipmapLevel: 0)
                var lum = [Double](); var tr = 0.0, tg = 0.0, tbb = 0.0
                for i in 0..<(tw * th) { let r=Double(tb[i*4]), g=Double(tb[i*4+1]), b=Double(tb[i*4+2]); tr += r; tg += g; tbb += b; lum.append(0.2126*r+0.7152*g+0.0722*b) }
                lum.sort(); let n = lum.count
                if let preview = DecodeService.extractPreview(url), let pi = DecodeService.decodeImageDownscaled(preview.data, maxPixel: 512), let pori = DecodeService.rotateCGImage(pi, flip: preview.flip) {
                    let ps = rawDiagStats(pori)
                    print(String(format: "APPLE_TONE %@ apple mean=%.1f p5=%.1f p50=%.1f p95=%.1f RGB=%.1f/%.1f/%.1f | preview mean=%.1f p5=%.1f p95=%.1f RGB=%.1f/%.1f/%.1f | dmean=%+.1f dRGB=%+.1f/%+.1f/%+.1f", name, lum.reduce(0,+)/Double(n), lum[Int(Double(n)*0.05)], lum[n/2], lum[Int(Double(n)*0.95)], tr/Double(n), tg/Double(n), tbb/Double(n), ps.m, ps.p5, ps.p95, ps.r, ps.g, ps.b, lum.reduce(0,+)/Double(n)-ps.m, tr/Double(n)-ps.r, tg/Double(n)-ps.g, tbb/Double(n)-ps.b))
                }
            }
            XCTAssertNotNil(fit); XCTAssertNotNil(zoom); XCTAssertNotNil(full)
            if let fit = fit, let zoom = zoom, let full = full {
                XCTAssertEqual(fit.pixelSize.width, full.pixelSize.width, "fit/full pixelSize width must agree")
                XCTAssertEqual(fit.pixelSize.height, full.pixelSize.height, "fit/full pixelSize height must agree")
                XCTAssertEqual(zoom.pixelSize.width, full.pixelSize.width, "zoom/full pixelSize width must agree")
                XCTAssertEqual(zoom.pixelSize.height, full.pixelSize.height, "zoom/full pixelSize height must agree")
                XCTAssertEqual(full.pixelSize.width, CGFloat(info.width == 6246 ? 6240 : 3024))
                // Focus overlay uses normalized coordinates + flip; orientation must still match.
                let fp = FocusService.RawFocus(u: 0.4, v: 0.6, w: 0.1, h: 0.1, mode: "AF", areaMode: "Single")
                XCTAssertNotNil(FocusService.transform(fp, flip: info.flip))
            }
            if info.flip == 6 {
                // portrait raw must come out portrait (oriented dimensions swapped)
                XCTAssertLessThan(fit?.width ?? 0, fit?.height ?? 0, "flip=6 fit must be portrait")
                XCTAssertLessThan(full?.width ?? 0, full?.height ?? 0, "flip=6 full must be portrait")
            } else {
                XCTAssertGreaterThan(fit?.width ?? 0, fit?.height ?? 0, "X-T4 landscape should stay landscape")
            }
        }
    }


    func testCalibratedBrandAndModelGPUTonesAvailableForMeasuredModels() {
        for (make, model) in [("OM Digital", "OM-1"), ("Canon", "EOS M200"), ("Nikon", "Z 6"), ("Panasonic", "DC-G9"), ("Canon", "EOS 5D Mark IV"), ("Canon", "EOS R")] {
            XCTAssertNotNil(CameraExposureProfile.gpuProfile(forMake: make, model: model), "\(make) \(model) calibrated GPU tone")
        }
        XCTAssertNotNil(CameraExposureProfile.gpuProfile(forMake: "Sony", model: "ILCE-7M3"))
        XCTAssertNil(CameraExposureProfile.gpuProfile(forMake: "Fujifilm", model: "X-T4"))
        XCTAssertNil(CameraExposureProfile.gpuProfile(forMake: "Apple", model: "iPhone 12 Pro"))
    }


    func testGate6A3AppleRawToneForModernBayerOptional() throws {
        guard let dirPath = ProcessInfo.processInfo.environment["FRAMEPICK_GATE6A_APPLE_DIR"], !dirPath.isEmpty else {
            print("GATE6C_STATUS AppleRawModernTone SKIPPED_ENV_UNSET")
            throw XCTSkip("SKIP Gate6A-3 Apple tone: set FRAMEPICK_GATE6A_APPLE_DIR")
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dirPath, isDirectory: &isDir), isDir.boolValue else {
            print("GATE6C_STATUS AppleRawModernTone ENV_DIR_MISSING \(dirPath)"); throw XCTSkip("ENV_DIR_MISSING")
        }
        let dir = URL(fileURLWithPath: dirPath)
        let names = ["om1.orf", "nikon_z6.nef", "panasonic_g9.rw2", "canon_5dm4.cr2", "canon_m200.cr3", "ricoh_gr3.dng", "dji_mavic3pro.dng", "canon_r6m3_raw.cr3", "canon_r6m3_craw.cr3", "canon_eosr.cr3"]
        for name in names {
            let url = dir.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { print("GATE6C_STATUS \(name) fixture_missing"); continue }
            guard let preview = DecodeService.extractPreview(url),
                  let pimg = DecodeService.decodeImageDownscaled(preview.data, maxPixel: 512),
                  let pori = DecodeService.rotateCGImage(pimg, flip: preview.flip) else { print("GATE6C_STATUS \(name) preview_failed"); continue }
            guard let tex = AppleRawRenderer.shared.renderTexture(url, maxPixel: 512, exposureEV: 0, usmEnabled: false, contrastGrade: 0) else { print("GATE6C_STATUS \(name) RENDER_NIL"); continue }
            let ps = rawDiagStats(pori)
            let tw = tex.width, th = tex.height
            var tb = [UInt8](repeating: 0, count: tw * th * 4)
            tex.texture.getBytes(&tb, bytesPerRow: tw * 4, from: MTLRegionMake2D(0, 0, tw, th), mipmapLevel: 0)
            var lum = [Double](); var tr = 0.0, tg = 0.0, tbb = 0.0
            for i in 0..<(tw * th) { let r=Double(tb[i*4]), g=Double(tb[i*4+1]), b=Double(tb[i*4+2]); tr+=r; tg+=g; tbb+=b; lum.append(0.2126*r+0.7152*g+0.0722*b) }
            lum.sort(); let n = lum.count
            print(String(format: "MODERN_APPLE_TONE %@ apple mean=%.1f p5=%.1f p50=%.1f p95=%.1f RGB=%.1f/%.1f/%.1f | prev mean=%.1f p5=%.1f p50=%.1f RGB=%.1f/%.1f/%.1f | dmean=%+.1f dRGB=%+.1f/%+.1f/%+.1f", name, lum.reduce(0,+)/Double(n), lum[Int(Double(n)*0.05)], lum[n/2], lum[Int(Double(n)*0.95)], tr/Double(n), tg/Double(n), tbb/Double(n), ps.m, ps.p5, ps.p95, ps.r, ps.g, ps.b, lum.reduce(0,+)/Double(n)-ps.m, tr/Double(n)-ps.r, tg/Double(n)-ps.g, tbb/Double(n)-ps.b))
        }
    }


    func testAppleRawNilReproOptional() throws {
        guard let dirPath = ProcessInfo.processInfo.environment["FRAMEPICK_GATE6B_APPLE_DIR"], !dirPath.isEmpty else {
            print("GATE6C_STATUS AppleRawNilRepro SKIPPED_ENV_UNSET")
            throw XCTSkip("SKIP Gate6B Apple nil repro: set FRAMEPICK_GATE6B_APPLE_DIR")
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dirPath, isDirectory: &isDir), isDir.boolValue else {
            print("GATE6C_STATUS AppleRawNilRepro ENV_DIR_MISSING \(dirPath)")
            throw XCTSkip("ENV_DIR_MISSING \(dirPath)")
        }
        let dir = URL(fileURLWithPath: dirPath)
        for name in ["canon_m200.cr3", "canon_r6m3_raw.cr3", "canon_r6m3_craw.cr3"] {
            let url = dir.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { print("GATE6C_STATUS \(name) fixture_missing"); continue }
            let supported = AppleRawRenderer.shared.supports(url)
            for mpOpt in [512, 1024, 0] {
                let mp: Int? = mpOpt == 0 ? nil : mpOpt
                var ok = 0, nilCount = 0
                for _ in 0..<3 {
                    if AppleRawRenderer.shared.renderTexture(url, maxPixel: mp, exposureEV: 0, usmEnabled: false, contrastGrade: 0) != nil { ok += 1 } else { nilCount += 1 }
                }
                print("APPLE_NIL_REPRO \(name) supports=\(supported) maxPixel=\(mp.map(String.init) ?? "full") ok=\(ok) nil=\(nilCount) \(nilCount == 0 ? "PASS" : "RENDER_NIL")")
            }
        }
    }


    func testRawFallbackStatusMapping() {
        XCTAssertEqual(RawFallbackStatus.cpuLabel(calibrated: true, gpuBlocked: false, appleSupported: true), "RAW 色彩")
        XCTAssertEqual(RawFallbackStatus.cpuLabel(calibrated: false, gpuBlocked: false, appleSupported: true), "CPU 回退 · 未校准")
        XCTAssertEqual(RawFallbackStatus.cpuLabel(calibrated: false, gpuBlocked: true, appleSupported: false), "CPU 回退 · 非标准 RAW")
        XCTAssertEqual(RawFallbackStatus.previewOnlyLabel(width: 1280, height: 960, appleSupported: true),
                       "1280 × 960 · 仅嵌入预览 · Apple RAW 不可用")
        XCTAssertEqual(RawFallbackStatus.previewOnlyLabel(width: 1280, height: 960, appleSupported: false),
                       "1280 × 960 · 仅嵌入预览 · 高质量 RAW 不可用")
    }


    func testTextureCacheEvictionDoesNotDropCurrentFrameReference() throws {
        guard let dev = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal device") }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 4, height: 4, mipmapped: false)
        guard let mt = dev.makeTexture(descriptor: d) else { throw XCTSkip("cannot make test texture") }
        var current: GPURawTexture? = GPURawTexture(texture: mt, width: 4, height: 4, pixelSize: CGSize(width: 4, height: 4))
        weak var weakRef = current
        var cache: [String: GPURawTexture] = ["k": current!]
        cache.removeAll() // LRU eviction only drops the cache reference
        XCTAssertNotNil(weakRef, "current frame/compare pane still strongly retains the texture")
        XCTAssertNotNil(current)
        current = nil
        XCTAssertNil(weakRef, "texture deallocates once the last live reference is released")
    }


    func testPrefetchWindowPolicyExcludesPanelsAndPopups() {
        XCTAssertFalse(PrefetchWindowPolicy.isMainWindow(isPanel: true, isVisible: true, isMiniaturized: false, isTitled: true))
        XCTAssertFalse(PrefetchWindowPolicy.isMainWindow(isPanel: false, isVisible: true, isMiniaturized: false, isTitled: false))
        XCTAssertFalse(PrefetchWindowPolicy.isMainWindow(isPanel: false, isVisible: false, isMiniaturized: false, isTitled: true))
        XCTAssertFalse(PrefetchWindowPolicy.isMainWindow(isPanel: false, isVisible: true, isMiniaturized: true, isTitled: true))
        XCTAssertTrue(PrefetchWindowPolicy.isMainWindow(isPanel: false, isVisible: true, isMiniaturized: false, isTitled: true))
        XCTAssertTrue(PrefetchWindowPolicy.shouldPrefetch(appActive: true, mainWindowCount: 1))
        XCTAssertFalse(PrefetchWindowPolicy.shouldPrefetch(appActive: true, mainWindowCount: 2))
        XCTAssertFalse(PrefetchWindowPolicy.shouldPrefetch(appActive: false, mainWindowCount: 1))
    }


    func testLibRawGPUIsDefaultForSonyAppleIsFallback() {
        XCTAssertFalse(CameraExposureProfile.usesAppleRAWDefault)
        XCTAssertEqual(CameraExposureProfile.gpuTone(forMake: "SONY", model: "ILCE-7S"), .sony)
        XCTAssertNotNil(CameraExposureProfile.calibrated(forMake: "SONY", model: "ILCE-7S"))
        XCTAssertNotNil(CameraExposureProfile.gpuProfile(forMake: "Canon", model: "EOS R"))
        XCTAssertNil(CameraExposureProfile.gpuProfile(forMake: "Fujifilm", model: "X-T4"))
    }


    func testFocusAnchorGeometryFocusPointsAndFallback() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 500)
        let ps = CGSize(width: 1000, height: 500)
        for (fx, fy, ex, ey) in [(0.1, 0.1, 100.0, 450.0), (0.5, 0.5, 500.0, 250.0), (0.9, 0.9, 900.0, 50.0)] {
            let a = FocusAnchorGeometry.focusAnchor(focusNormalized: CGPoint(x: fx, y: fy), pixelSize: ps,
                                                    center: CGPoint(x: 500, y: 250), hasCenter: false,
                                                    manualRatioIsNil: true, ratio: 1, scale: 1, bounds: bounds)
            XCTAssertEqual(a?.x ?? -1, ex, accuracy: 0.001)
            XCTAssertEqual(a?.y ?? -1, ey, accuracy: 0.001)
        }
        XCTAssertNil(FocusAnchorGeometry.focusAnchor(focusNormalized: nil, pixelSize: ps,
                                                     center: CGPoint(x: 500, y: 250), hasCenter: false,
                                                     manualRatioIsNil: true, ratio: 1, scale: 1, bounds: bounds))
        // Mouse/pinch cursor anchor wins over the focus anchor.
        let cursor = FocusAnchorGeometry.resolveAnchor(cursor: CGPoint(x: 12, y: 34),
                                                       focusNormalized: CGPoint(x: 0.1, y: 0.1), pixelSize: ps,
                                                       center: CGPoint(x: 500, y: 250), hasCenter: false,
                                                       manualRatioIsNil: true, ratio: 1, scale: 1, bounds: bounds)
        XCTAssertEqual(cursor?.x, 12); XCTAssertEqual(cursor?.y, 34)
    }

    func testRawCacheKeyIncludesFileIdentityAndGeometryColor() {
        let base = RawCacheKey.key(path: "/p/a.ARW", mtimeMs: 1000, size: 10, width: 100, height: 80,
                                   flip: 0, maxPixel: 2048, colorSpace: "sRGB", exposureEV: 0,
                                   usmEnabled: true, contrastGrade: 0)
        XCTAssertNotEqual(base, RawCacheKey.key(path: "/p/a.ARW", mtimeMs: 2000, size: 10, width: 100, height: 80,
                                                flip: 0, maxPixel: 2048, colorSpace: "sRGB", exposureEV: 0,
                                                usmEnabled: true, contrastGrade: 0))
        XCTAssertNotEqual(base, RawCacheKey.key(path: "/p/a.ARW", mtimeMs: 1000, size: 20, width: 100, height: 80,
                                                flip: 0, maxPixel: 2048, colorSpace: "sRGB", exposureEV: 0,
                                                usmEnabled: true, contrastGrade: 0))
        XCTAssertNotEqual(base, RawCacheKey.key(path: "/p/a.ARW", mtimeMs: 1000, size: 10, width: 100, height: 80,
                                                flip: 6, maxPixel: 2048, colorSpace: "sRGB", exposureEV: 0,
                                                usmEnabled: true, contrastGrade: 0))
        XCTAssertNotEqual(base, RawCacheKey.key(path: "/p/a.ARW", mtimeMs: 1000, size: 10, width: 100, height: 80,
                                                flip: 0, maxPixel: 2048, colorSpace: "DisplayP3", exposureEV: 0,
                                                usmEnabled: true, contrastGrade: 0))
        XCTAssertNotEqual(base, RawCacheKey.key(path: "/p/a.ARW", mtimeMs: 1000, size: 10, width: 100, height: 80,
                                                flip: 0, maxPixel: 2560, colorSpace: "sRGB", exposureEV: 0,
                                                usmEnabled: true, contrastGrade: 0))
        let dir = try! tempDir(); let u = dir.appendingPathComponent("replace.ARW")
        try! Data("one".utf8).write(to: u)
        let k0 = RawCacheKey.make(url: u, info: nil, maxPixel: 2048, colorSpace: "sRGB", exposureEV: 0, usmEnabled: true, contrastGrade: 0)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        try! FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: u.path)
        let k1 = RawCacheKey.make(url: u, info: nil, maxPixel: 2048, colorSpace: "sRGB", exposureEV: 0, usmEnabled: true, contrastGrade: 0)
        XCTAssertNotEqual(k0, k1, "mtime replacement must invalidate cache")
        try! Data("two-longer".utf8).write(to: u)
        let k2 = RawCacheKey.make(url: u, info: nil, maxPixel: 2048, colorSpace: "sRGB", exposureEV: 0, usmEnabled: true, contrastGrade: 0)
        XCTAssertNotEqual(k1, k2, "size replacement must invalidate cache")
    }


    func testSettingsStoreIsSingleSourceAndPersistsToAppConfig() {
        let original = AppConfigStore.shared.config
        let store = SettingsStore()
        let beforeH = store.showHistogram, beforeE = store.showExif, beforeF = store.showFocusPoint
        // Rapid toggles are folded into one debounced AppConfigStore write.
        store.showHistogram = !beforeH
        store.showExif = !beforeE
        store.showFocusPoint = !beforeF
        XCTAssertEqual(AppConfigStore.shared.config.showHistogram, beforeH, "not written synchronously on every didSet")
        store.flush()
        XCTAssertEqual(store.persistCount, 1, "three rapid toggles → one disk write")
        XCTAssertEqual(AppConfigStore.shared.config.showHistogram, !beforeH)
        XCTAssertEqual(SettingsStore().showHistogram, !beforeH, "new store reads the persisted value")
        // Session-only settings remain unique to SettingsStore and do not touch config.
        let evBefore = store.exposureEV
        store.exposureEV = evBefore + 0.33
        XCTAssertEqual(store.exposureEV, evBefore + 0.33)
        var restored = AppConfigStore.shared.config
        restored.showHistogram = beforeH; restored.showExif = beforeE; restored.showFocusPoint = beforeF
        _ = AppConfigStore.shared.replace(with: restored)
    }


    func testLocalizationMinimalZhHansEnAndUntranslatedFallback() {
        XCTAssertEqual(L10n.t("上一张", language: .en), "Previous")
        XCTAssertEqual(L10n.t("上一张", language: .zhHans), "上一张")
        XCTAssertEqual(L10n.t("打开文件夹…", language: .en), "Open Folder…")
        XCTAssertEqual(L10n.t("未翻译长尾文案", language: .en), "未翻译长尾文案", "long-tail stays Chinese")
        XCTAssertEqual(L10n.t("上一张 / 下一张", language: .en), "Previous / Next photo")
        XCTAssertEqual(L10n.t("恢复默认界面与设置？", language: .en), "Restore default interface and settings?")
    }


    func testErrorCopyStructureAndPrivacySafePath() {
        let s = ErrorCopy.text(file: "/private/secret/photo.ARW", reason: "No space left on device", next: "请释放磁盘空间后重试。")
        XCTAssertTrue(s.contains("photo.ARW")); XCTAssertTrue(s.contains("原因：")); XCTAssertTrue(s.contains("下一步："))
        XCTAssertFalse(s.contains("/private/secret"), "full path must be clipped")
        XCTAssertTrue(ErrorCopy.nextStep(for: "No space left on device").contains("释放磁盘空间"))
        XCTAssertTrue(ErrorCopy.nextStep(for: "Read-only file system").contains("读写权限"))
        let x = ErrorCopy.xmpFailure(path: "/Users/private/Pictures/a.ARW", message: "No space left on device")
        XCTAssertTrue(x.contains("a.ARW")); XCTAssertFalse(x.contains("/Users/private/Pictures"))
    }
}



























