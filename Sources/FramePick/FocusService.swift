import Foundation
import CoreGraphics

/// Camera-reported autofocus location, normalized to the upright displayed image
/// (0…1 top-left coordinates). Width/height are normalized AF frame sizes.
struct FocusPoint: Equatable {
    let centerX: CGFloat
    let centerY: CGFloat
    let width: CGFloat
    let height: CGFloat
    let mode: String
    let areaMode: String
    /// Logic flag set by FocusService when this is an estimated AF-points grid.
    /// `areaMode` remains display text only; UI/notifications must read this flag.
    let isApproximateGrid: Bool
    init(centerX: CGFloat, centerY: CGFloat, width: CGFloat, height: CGFloat,
         mode: String, areaMode: String, isApproximateGrid: Bool = false) {
        self.centerX = centerX; self.centerY = centerY; self.width = width; self.height = height
        self.mode = mode; self.areaMode = areaMode; self.isApproximateGrid = isApproximateGrid
    }
}

/// Reads camera AF metadata through ExifTool and normalizes per-brand coordinate
/// systems: Sony FocusLocation, Canon AFAreaX/YPositions (center origin), Nikon
/// AFAreaX/YPosition (AFImage coordinates), Fujifilm FocusPixel, Panasonic
/// AFPointPosition (0…1), Olympus AFFocusArea/AFPointSelected. Runs off the main
/// actor and caches per file. No metadata/ExifTool simply means no AF overlay.
actor FocusService {
    private var cache: [String: FocusPoint?] = [:]
    private var order: [String] = []
    private var inFlight: [URL: Task<FocusPoint?, Never>] = [:]
    private let maxItems = 300
    private var activeProcesses = 0
    private let maxConcurrentProcesses = 2
    private var processWaiters: [CheckedContinuation<Void, Never>] = []

    struct ExifInvocation: Sendable {
        let executable: String
        let prefixArgs: [String]
        let env: [String: String]
        let label: String
    }

    private let invocation: ExifInvocation? = FocusService.resolveInvocation()

    /// Resolve order (FRAMEPICK_FOCUS_NO_SYSTEM / YUZE_FOCUS_NO_SYSTEM=1 skips system
    /// binaries, used to verify the bundled copy):
    /// 1) bundled ExifTool Perl distribution in Contents/Resources/ExifTool
    /// 2) /opt/homebrew/bin/exiftool
    /// 3) /usr/local/bin/exiftool
    /// 4) /usr/bin/exiftool
    nonisolated static func resolveInvocation() -> ExifInvocation? {
        let fm = FileManager.default
        let bundled: ExifInvocation? = {
            guard let res = Bundle.main.resourceURL else { return nil }
            let dir = res.appendingPathComponent("ExifTool", isDirectory: true)
            let script = dir.appendingPathComponent("exiftool")
            let lib = dir.appendingPathComponent("lib", isDirectory: true)
            guard fm.isExecutableFile(atPath: script.path), fm.fileExists(atPath: lib.path),
                  fm.isExecutableFile(atPath: "/usr/bin/perl") else { return nil }
            return ExifInvocation(executable: "/usr/bin/perl", prefixArgs: [script.path],
                                  env: ["PERL5LIB": lib.path], label: "bundled")
        }()
        let env = ProcessInfo.processInfo.environment
        let skipSystem = TestHooks.env(.focusNoSystem) == "1" || env["FRAMEPICK_FOCUS_NO_SYSTEM"] == "1"
        let system: ExifInvocation? = {
            guard !skipSystem else { return nil }
            for path in ["/opt/homebrew/bin/exiftool", "/usr/local/bin/exiftool", "/usr/bin/exiftool"] {
                if fm.isExecutableFile(atPath: path) {
                    return ExifInvocation(executable: path, prefixArgs: [], env: [:], label: "system:\(path)")
                }
            }
            return nil
        }()
        switch AppConfigStore.shared.config.exifToolStrategy {
        case .bundledFirst: return bundled ?? system
        case .systemFirst: return system ?? bundled
        case .bundledOnly: return bundled
        }
    }

    private func acquireProcessSlot() async {
        if activeProcesses < maxConcurrentProcesses { activeProcesses += 1; return }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in processWaiters.append(c) }
    }

    private func releaseProcessSlot() {
        activeProcesses -= 1
        if !processWaiters.isEmpty {
            let c = processWaiters.removeFirst()
            activeProcesses += 1
            c.resume()
        }
    }

    /// Non-mutating cache peek used when switching photos: if the neighbor's AF
    /// metadata was prefetched, apply the focus-centered viewport together with the
    /// first painted image instead of jumping after EXIF arrives.
    func cachedFocus(for url: URL, flip: Int) -> FocusPoint? {
        cache[url.path + "#\(flip)"] ?? nil
    }

    func focus(for url: URL, flip: Int) async -> FocusPoint? {
        let key = url.path + "#\(flip)"
        if let hit = cache[key] { return hit }
        if let existing = inFlight[url] { return await existing.value }
        guard let invocation = self.invocation else { return nil }
        await acquireProcessSlot()
        if Task.isCancelled { releaseProcessSlot(); return nil }
        if let hit = cache[key] { releaseProcessSlot(); return hit }
        let timingEnv = ProcessInfo.processInfo.environment
        if TestHooks.env(.focusTiming) == "1" || timingEnv["FRAMEPICK_TIMING"] == "1" {
            FileHandle.standardError.write(
                "TIMING focusEngine \(invocation.label) \(url.lastPathComponent)\n".data(using: .utf8)!
            )
        }
        let task = Task.detached(priority: .utility) { () -> FocusPoint? in
            let raw = FocusService.readRawFocus(invocation: invocation, url: url)
            return FocusService.transform(raw, flip: flip)
        }
        inFlight[url] = task
        let value = await task.value
        inFlight[url] = nil
        releaseProcessSlot()
        if Task.isCancelled { return nil }
        cache[key] = value
        order.append(key)
        while order.count > maxItems {
            let victim = order.removeFirst()
            cache.removeValue(forKey: victim)
        }
        return value
    }

    struct RawFocus {
        let u: CGFloat
        let v: CGFloat
        let w: CGFloat
        let h: CGFloat
        let mode: String
        let areaMode: String
        let isApproximateGrid: Bool
        init(u: CGFloat, v: CGFloat, w: CGFloat, h: CGFloat, mode: String, areaMode: String,
             isApproximateGrid: Bool = false) {
            self.u = u; self.v = v; self.w = w; self.h = h
            self.mode = mode; self.areaMode = areaMode; self.isApproximateGrid = isApproximateGrid
        }
    }

    nonisolated private static func readRawFocus(invocation: ExifInvocation, url: URL) -> RawFocus? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: invocation.executable)
        p.arguments = invocation.prefixArgs + [
            "-j", "-G1", "-s",
            "-FocusLocation", "-FocusFrameSize", "-FocusMode", "-AFAreaMode",
            "-AFFocusArea", "-AFPointSelected", "-AFAreas",
            "-AFAreaXPositions", "-AFAreaYPositions", "-AFAreaWidths", "-AFAreaHeights",
            "-AFPointsInFocus", "-AFPointsSelected", "-PrimaryAFPoint", "-AFPointsUsed", "-FocusPointSchema",
            "-AFAreaXPosition", "-AFAreaYPosition", "-AFAreaWidth", "-AFAreaHeight",
            "-AFImageWidth", "-AFImageHeight", "-AFCoordinatesAvailable",
            "-FocusPixel", "-RawImageFullWidth", "-RawImageFullHeight",
            "-ImageWidth", "-ImageHeight", "-ExifImageWidth", "-ExifImageHeight",
            "-PixelXDimension", "-PixelYDimension",
            "-FaceElementPositions", "-FacePositions", "-FacesDetected", "-NumFaceElements",
            "-AFPointPosition", "-Model", url.path
        ]
        if !invocation.env.isEmpty {
            var env = ProcessInfo.processInfo.environment
            for (k, v) in invocation.env { env[k] = v }
            p.environment = env
        }
        // ExifTool has no cooperative cancel hook: run with a real temp file, poll it
        // with a timeout and terminate the subprocess on timeout/cancellation.
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("framepick-exiftool-\(UUID().uuidString).json")
        guard FileManager.default.createFile(atPath: tmp.path, contents: nil),
              let outHandle = try? FileHandle(forWritingTo: tmp) else { return nil }
        p.standardOutput = outHandle
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { try? outHandle.close(); try? FileManager.default.removeItem(at: tmp); return nil }
        let deadline = Date().addingTimeInterval(8.0)
        while p.isRunning && Date() < deadline && !Task.isCancelled { Thread.sleep(forTimeInterval: 0.03) }
        if p.isRunning || Task.isCancelled {
            p.terminate()
            p.waitUntilExit()
            try? outHandle.close(); try? FileManager.default.removeItem(at: tmp)
            return nil
        }
        p.waitUntilExit()
        try? outHandle.close()
        let data = (try? Data(contentsOf: tmp)) ?? Data()
        try? FileManager.default.removeItem(at: tmp)
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let dict = arr.first else { return nil }

        func rawValue(_ name: String) -> Any? {
            for (key, val) in dict {
                let short = key.split(separator: ":").last.map(String.init) ?? key
                if short == name { return val }
            }
            return nil
        }
        func text(_ name: String) -> String? {
            guard let v = rawValue(name) else { return nil }
            var s = ""
            if let str = v as? String { s = str }
            else if let arr = v as? [Any] { s = arr.map { String(describing: $0) }.joined(separator: " ") }
            else if let n = v as? NSNumber { s = n.stringValue }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.isEmpty || s == "n/a" || s == "(none)" || s == "none" || s.lowercased() == "undefined" { return nil }
            return s
        }
        func numbers(_ name: String) -> [Double] {
            guard let s = text(name) else { return [] }
            return s.split(whereSeparator: { !"0123456789.-+".contains($0) }).compactMap { Double($0) }
        }
        func number(_ name: String) -> Double? { numbers(name).first }
        let mode = text("FocusMode") ?? ""
        var areaMode = text("AFAreaMode") ?? ""

        // ---------- Sony: FocusLocation "W H focusX focusY" + FocusFrameSize ----------
        if let loc = text("FocusLocation") {
            let parts = numbers("FocusLocation")
            if parts.count >= 4, parts[0] > 0, parts[1] > 0, loc.contains(" ") {
                let W = CGFloat(parts[0]), H = CGFloat(parts[1])
                let u = CGFloat(parts[2]) / W, v = CGFloat(parts[3]) / H
                var fw: CGFloat = 0.035 * min(1, W / H)
                var fh: CGFloat = 0.035 * min(1, H / W)
                if let fs = text("FocusFrameSize") {
                    let nums = fs.lowercased().split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
                    if nums.count >= 2, nums[0] > 0, nums[1] > 0 {
                        fw = CGFloat(nums[0]) / W; fh = CGFloat(nums[1]) / H
                    }
                }
                return RawFocus(u: u, v: v, w: fw, h: fh, mode: mode, areaMode: areaMode)
            }
        }

        // ---------- Canon AFInfo2: AFAreaX/YPositions, center origin ----------
        // exiftool notes: 0,0 = image center; Y positive upwards for EOS models.
        let cxPos = numbers("AFAreaXPositions"), cyPos = numbers("AFAreaYPositions")
        if cxPos.count >= 1, cyPos.count >= 1,
           let W = number("AFImageWidth"), let H = number("AFImageHeight"), W > 0, H > 0 {
            var idxs: [Int] = []
            if let s = text("AFPointsInFocus") ?? text("AFPointsSelected") {
                idxs = s.split(whereSeparator: { !"0123456789".contains($0) }).compactMap { Int($0) }
            }
            if idxs.isEmpty, let p = number("PrimaryAFPoint") { idxs = [Int(p)] }
            idxs = idxs.filter { $0 >= 0 && $0 < cxPos.count && $0 < cyPos.count }
            if let first = idxs.first {
                let widths = numbers("AFAreaWidths"), heights = numbers("AFAreaHeights")
                let defW = W * 0.035, defH = H * 0.035
                var left = Double.infinity, right = -Double.infinity, top = Double.infinity, bottom = -Double.infinity
                for i in idxs {
                    let x = cxPos[i], y = cyPos[i]
                    let w = i < widths.count && widths[i] > 1 ? widths[i] : defW
                    let h = i < heights.count && heights[i] > 1 ? heights[i] : defH
                    left = min(left, x - w / 2); right = max(right, x + w / 2)
                    top = min(top, y - h / 2); bottom = max(bottom, y + h / 2)
                }
                let model = text("Model") ?? ""
                let yUp = model.contains("EOS") || model.isEmpty
                let cx = (left + right) / 2, cy = (top + bottom) / 2
                let u = 0.5 + CGFloat(cx / W)
                let v = 0.5 + CGFloat((yUp ? -cy : cy) / H)
                let fw = CGFloat((right - left) / W), fh = CGFloat((bottom - top) / H)
                if mode.isEmpty { areaMode = areaMode.isEmpty ? "Canon AF" : areaMode }
                _ = first
                return RawFocus(u: u, v: v, w: fw, h: fh, mode: mode, areaMode: areaMode)
            }
        }

        // ---------- Nikon AFInfo2: center of AF area in AFImage coordinates ----------
        if let W = number("AFImageWidth"), let H = number("AFImageHeight"), W > 0, H > 0,
           let x = number("AFAreaXPosition"), let y = number("AFAreaYPosition"),
           x >= 0, y >= 0, x <= W, y <= H, x > 0 || y > 0 {
            let aw = number("AFAreaWidth") ?? W * 0.035
            let ah = number("AFAreaHeight") ?? H * 0.035
            return RawFocus(u: CGFloat(x / W), v: CGFloat(y / H),
                            w: CGFloat(aw / W), h: CGFloat(ah / H), mode: mode, areaMode: areaMode)
        }

        // ---------- Nikon AFPointsUsed names (auto-area / 3D tracking, no X/Y) ----------
        if let used = text("AFPointsUsed"),
           let g = FocusService.nikonGridGeometry(points: used, model: text("Model") ?? "") {
            return RawFocus(u: g.u, v: g.v, w: g.w, h: g.h, mode: mode,
                            areaMode: areaMode.isEmpty ? "AF Points Used (grid approx)" : areaMode + " · grid approx",
                            isApproximateGrid: true)
        }

        // ---------- Fujifilm: FocusPixel is an absolute pixel position ----------
        if let fp = rawValue("FocusPixel"), let px = numbers("FocusPixel").first, px > 0 {
            let pnums = numbers("FocusPixel")
            if pnums.count >= 2 {
                // FocusPixel is expressed in the embedded camera JPEG's pixel grid
                // (Exif/XMP Pixel dimensions), NOT the larger sensor RawImageFull size.
                var W = number("ExifImageWidth") ?? 0, H = number("ExifImageHeight") ?? 0
                if W <= 0 || H <= 0 { W = number("PixelXDimension") ?? 0; H = number("PixelYDimension") ?? 0 }
                if W <= 0 || H <= 0 { W = number("ImageWidth") ?? 0; H = number("ImageHeight") ?? 0 }
                if W > 0, H > 0, pnums[0] >= 0, pnums[1] >= 0, pnums[0] <= W, pnums[1] <= H {
                    let rects = numbers("FaceElementPositions") + numbers("FacePositions")
                    if let g = FocusService.fujiGeometry(px: pnums[0], py: pnums[1], width: W, height: H, rects: rects) {
                        return RawFocus(u: g.u, v: g.v, w: g.w, h: g.h, mode: mode,
                                        areaMode: areaMode.isEmpty ? "FocusPixel" : areaMode + " · face/eye box")
                    }
                    return RawFocus(u: CGFloat(pnums[0] / W), v: CGFloat(pnums[1] / H),
                                    w: CGFloat(0.035 * min(1, W / H)), h: CGFloat(0.035 * min(1, H / W)),
                                    mode: mode, areaMode: areaMode.isEmpty ? "FocusPixel" : areaMode)
                }
            }
            _ = fp
        }

        // ---------- Panasonic: AFPointPosition is already 0…1 ----------
        if let pos = rawValue("AFPointPosition") {
            let p = numbers("AFPointPosition")
            if p.count >= 2, p[0] >= 0, p[0] <= 1, p[1] >= 0, p[1] <= 1, p[0] > 0 || p[1] > 0 {
                return RawFocus(u: CGFloat(p[0]), v: CGFloat(p[1]), w: 0.035, h: 0.035,
                                mode: mode, areaMode: areaMode.isEmpty ? "AF Point" : areaMode)
            }
            _ = pos
        }

        // ---------- Olympus / OM System: AFFocusArea on a 640×480 AF grid ----------
        let area = numbers("AFFocusArea")
        if area.count >= 4, area[2] > 0, area[3] > 0 {
            let u = CGFloat((area[0] + area[2] / 2) / 640)
            let v = CGFloat((area[1] + area[3] / 2) / 480)
            if u > 0, u < 1, v > 0, v < 1 {
                return RawFocus(u: u, v: v, w: CGFloat(area[2] / 640), h: CGFloat(area[3] / 480),
                                mode: mode, areaMode: areaMode.isEmpty ? "AF Area" : areaMode)
            }
        }
        if let pct = text("AFPointSelected") {
            let p = numbers("AFPointSelected")
            if p.count >= 2, p[0] >= 0, p[0] <= 100, p[1] >= 0, p[1] <= 100 {
                return RawFocus(u: CGFloat(p[0] / 100), v: CGFloat(p[1] / 100), w: 0.045, h: 0.06,
                                mode: mode, areaMode: areaMode.isEmpty ? "AF Point" : areaMode)
            }
            _ = pct
        }
        return nil
    }

    /// Map Nikon's human-readable AFPointsUsed names (e.g. "E5", "G12,H14") to an
    /// approximate normalized AF frame. ExifTool decodes the bitmaps to grid names;
    /// grids differ by body: Z8/Z9 27×15 (center H14), Z6III/Zf/Z5II 23×13 (center G12),
    /// Z50II 21×11 (center F11), Z6/Z7/Z30/Z50/Zfc 9×9 (center E5), older 39/51-point
    /// bodies ≈11×5. The grid is assumed to span the AF image; this is an approximation
    /// for auto-area/3D-tracking records that have no AFAreaX/YPosition, and still goes
    /// through transform(raw, flip) for portrait orientation.
    nonisolated static func nikonGridGeometry(points: String, model: String) -> (u: CGFloat, v: CGFloat, w: CGFloat, h: CGFloat)? {
        let m = model.uppercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "_", with: "")
        let cols: Int, rows: Int
        if m.contains("Z8") || m.contains("Z9") { cols = 27; rows = 15 }
        else if m.contains("Z6III") || m.contains("Z63") || m.contains("ZF") || m.contains("Z5II") || m.contains("Z52") { cols = 23; rows = 13 }
        else if m.contains("Z50II") || m.contains("Z502") { cols = 21; rows = 11 }
        else if m.contains("Z6") || m.contains("Z7") || m.contains("Z30") || m.contains("Z50") || m.contains("ZFC") || m.contains("D780") { cols = 9; rows = 9 }
        else if m.contains("D6") { cols = 15; rows = 9 }
        else if m.contains("D7") || m.contains("D5") || m.contains("D500") || m.contains("D850") || m.contains("D4") || m.contains("D3") || m.contains("D300") { cols = 11; rows = 5 }
        else { return nil }
        let tokens = points.uppercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        var minU = CGFloat.infinity, maxU = -CGFloat.infinity
        var minV = CGFloat.infinity, maxV = -CGFloat.infinity
        var valid = 0
        for tok in tokens {
            let chars = Array(tok)
            guard chars.count >= 2, let letter = chars.first, letter.isLetter else { continue }
            guard let num = Int(String(chars.dropFirst())) else { continue }
            let row = Int(letter.asciiValue! - Character("A").asciiValue!) + 1
            let col = num
            guard row >= 1, row <= rows, col >= 1, col <= cols else { continue }
            let u = (CGFloat(col) - 0.5) / CGFloat(cols)
            let v = (CGFloat(row) - 0.5) / CGFloat(rows)
            minU = min(minU, u); maxU = max(maxU, u)
            minV = min(minV, v); maxV = max(maxV, v)
            valid += 1
        }
        guard valid > 0 else { return nil }
        let w = min(1, (maxU - minU) + 1 / CGFloat(cols))
        let h = min(1, (maxV - minV) + 1 / CGFloat(rows))
        let u = (minU + maxU) / 2, v = (minV + maxV) / 2
        return (u, v, w, h)
    }

    /// Fuji FocusPixel + FaceElementPositions/FacePositions: if the focus pixel is
    /// inside one or more face/eye rectangles (lenient 2px), use the smallest
    /// containing rectangle's width/height as the AF frame; the centre stays the
    /// camera-reported FocusPixel (not the rectangle centre, which can be off).
    /// Rectangles are flat [left, top, right, bottom, …] in JPEG pixel coordinates.
    nonisolated static func fujiGeometry(px: Double, py: Double, width: Double, height: Double,
                                         rects: [Double]) -> (u: CGFloat, v: CGFloat, w: CGFloat, h: CGFloat)? {
        guard width > 0, height > 0, px >= 0, py >= 0, px <= width, py <= height, rects.count >= 4 else { return nil }
        var bestArea = Double.infinity, bestW = 0.0, bestH = 0.0
        var i = 0
        while i + 3 < rects.count {
            let x0 = min(rects[i], rects[i + 2]), x1 = max(rects[i], rects[i + 2])
            let y0 = min(rects[i + 1], rects[i + 3]), y1 = max(rects[i + 1], rects[i + 3])
            let w = x1 - x0, h = y1 - y0
            if w > 0, h > 0, px >= x0 - 2, px <= x1 + 2, py >= y0 - 2, py <= y1 + 2, w * h < bestArea {
                bestArea = w * h; bestW = w; bestH = h
            }
            i += 4
        }
        guard bestArea.isFinite else { return nil }
        return (CGFloat(px / width), CGFloat(py / height), CGFloat(bestW / width), CGFloat(bestH / height))
    }

    /// Rotate the sensor-oriented AF location into the upright displayed image.
    nonisolated static func transform(_ raw: RawFocus?, flip: Int) -> FocusPoint? {
        guard let raw = raw else { return nil }
        var u = raw.u, v = raw.v, w = raw.w, h = raw.h
        switch flip {
        case 3:
            u = 1 - u; v = 1 - v
        case 5: // LibRaw flip 5 = 90° CCW
            let nu = v, nv = 1 - u
            u = nu; v = nv
            swap(&w, &h)
        case 6: // 90° CW
            let nu = 1 - v, nv = u
            u = nu; v = nv
            swap(&w, &h)
        default:
            break
        }
        guard u.isFinite, v.isFinite, u >= -0.02, u <= 1.02, v >= -0.02, v <= 1.02 else { return nil }
        return FocusPoint(centerX: max(0, min(1, u)), centerY: max(0, min(1, v)),
                          width: max(0.008, min(1, w)), height: max(0.008, min(1, h)),
                          mode: raw.mode, areaMode: raw.areaMode,
                          isApproximateGrid: raw.isApproximateGrid)
    }
}
