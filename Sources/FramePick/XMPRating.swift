import Foundation
import CryptoKit

/// User-assigned pick / reject flag. Stored in XMP as `xmpDM:pick` (1 / -1).
enum PhotoFlag: String, Codable, Sendable, Equatable {
    case pick
    case reject
}

/// Adobe-compatible colour label stored as `xmp:Label` (Red / Yellow / Green / Blue / Purple).
enum ColorLabel: String, Codable, CaseIterable, Sendable, Equatable {
    case red = "Red"
    case yellow = "Yellow"
    case green = "Green"
    case blue = "Blue"
    case purple = "Purple"

    var chineseName: String {
        switch self {
        case .red: return "红"
        case .yellow: return "黄"
        case .green: return "绿"
        case .blue: return "蓝"
        case .purple: return "紫"
        }
    }

    init?(loose value: String) {
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "red", "红", "1": self = .red
        case "yellow", "黄", "2": self = .yellow
        case "green", "绿", "3": self = .green
        case "blue", "蓝", "4": self = .blue
        case "purple", "violet", "紫", "5": self = .purple
        default: return nil
        }
    }
}

/// All metadata owned by FramePick in the sidecar. Unknown XMP fields are preserved
/// byte-for-byte where possible when patching an existing sidecar.
struct PhotoMarks: Equatable, Sendable {
    var rating: Int = 0
    var flag: PhotoFlag? = nil
    var color: ColorLabel? = nil
}

struct XMPConflict: Identifiable, Equatable, Sendable {
    let path: String
    let name: String
    let sidecar: PhotoMarks
    let memory: PhotoMarks
    var id: String { path }
}

/// Reads/writes star ratings, pick/reject flags and colour labels in Adobe-compatible
/// XMP sidecars next to each photo (`DSC00001.ARW` → `DSC00001.xmp`). It NEVER writes
/// the RAW/JPEG itself, and patches existing XMP in place so other metadata (labels,
/// develop settings, keywords, CreatorTool…) is preserved.
enum RatingStore {
    static let xmpNS = "http://ns.adobe.com/xap/1.0/"
    static let xmpDMNS = "http://ns.adobe.com/xmp/1.0/DynamicMedia/"

    static func xmpURL(for file: URL) -> URL {
        file.deletingPathExtension().appendingPathExtension("xmp")
    }

    /// Policy: RAW+JPEG with the same basename share one `<basename>.xmp` sidecar
    /// (Lightroom/Bridge semantics); callers must keep that pairing in mind when both
    /// files exist in a folder.
    static func sharesSidecar(_ a: URL, _ b: URL) -> Bool { xmpURL(for: a) == xmpURL(for: b) }

    /// Fingerprint used by the writer to detect external sidecar edits between
    /// enqueue and write. Missing sidecar is a distinct value (possible external create).
    static func fingerprint(for file: URL) -> String {
        guard let data = try? Data(contentsOf: xmpURL(for: file)) else { return "missing" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Reading

    static func readRatings(for files: [URL]) -> [String: Int] {
        var result: [String: Int] = [:]
        for file in files {
            let xmp = xmpURL(for: file)
            guard let data = try? Data(contentsOf: xmp),
                  let text = String(data: data, encoding: .utf8) else { continue }
            if let rating = parseRating(from: text) { result[file.path] = rating }
        }
        return result
    }

    static func readMetadata(for files: [URL]) -> [String: PhotoMarks] {
        var result: [String: PhotoMarks] = [:]
        for file in files {
            let xmp = xmpURL(for: file)
            guard let data = try? Data(contentsOf: xmp),
                  let text = String(data: data, encoding: .utf8) else { continue }
            result[file.path] = parseMetadata(from: text)
        }
        return result
    }

    static func parseRating(from text: String) -> Int? {
        parseMetadata(from: text).rating > 0 ? parseMetadata(from: text).rating : nil
    }

    static func parseMetadata(from text: String) -> PhotoMarks {
        var marks = PhotoMarks()
        if let v = fieldValue(in: text, qualified: "xmp:Rating"), let n = Int(v.trimmingCharacters(in: .whitespacesAndNewlines)) {
            marks.rating = max(0, min(5, n))
        }
        if let v = fieldValue(in: text, qualified: "xmp:Label"), let c = ColorLabel(loose: v) {
            marks.color = c
        }
        if let v = fieldValue(in: text, qualified: "xmpDM:pick") ?? fieldValue(in: text, qualified: "xmp:pick") {
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if t == "1" || t.lowercased() == "true" { marks.flag = .pick }
            else if t == "-1" { marks.flag = .reject }
        }
        return marks
    }

    // MARK: - Writing

    /// Update only the star rating, preserving flag/colour and all unknown XMP fields.
    @discardableResult
    static func write(rating: Int, for file: URL) -> Result<Void, Error> {
        let xmp = xmpURL(for: file)
        var marks = PhotoMarks()
        if let data = try? Data(contentsOf: xmp), let existing = String(data: data, encoding: .utf8) {
            marks = parseMetadata(from: existing)
        }
        marks.rating = max(0, min(5, rating))
        return write(metadata: marks, for: file)
    }

    /// Update rating + flag + colour label in one atomic write. Existing sidecars are
    /// patched field-by-field so other applications' metadata is preserved.
    @discardableResult
    static func write(metadata marks: PhotoMarks, for file: URL) -> Result<Void, Error> {
        let xmp = xmpURL(for: file)
        var rating = max(0, min(5, marks.rating))
        if rating == 0 && !fileExists(xmp) { rating = 0 }
        do {
            if let data = try? Data(contentsOf: xmp), let existing = String(data: data, encoding: .utf8) {
                guard let updated = patching(existing, marks: marks) else {
                    return .failure(NSError(domain: "FramePick.XMP", code: 2,
                                            userInfo: [NSLocalizedDescriptionKey: "无法在已有 XMP 中更新 FramePick 字段（文档结构不受支持）"]))
                }
                try updated.data(using: .utf8)!.write(to: xmp, options: .atomic)
            } else {
                try makeTemplate(marks: marks).data(using: .utf8)!.write(to: xmp, options: .atomic)
            }
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    private static func fileExists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func xmlUnescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// Reads either `<prefix:Name>value</prefix:Name>` or `prefix:Name="value"`.
    private static func fieldValue(in text: String, qualified name: String) -> String? {
        if let open = text.range(of: "<\(name)>"),
           let close = text.range(of: "</\(name)>", range: open.upperBound..<text.endIndex) {
            return xmlUnescape(String(text[open.upperBound..<close.lowerBound]))
        }
        if let open = text.range(of: "<\(name)/>") {
            _ = open
            return ""
        }
        if let attr = text.range(of: "\(name)=\""),
           let close = text.range(of: "\"", range: attr.upperBound..<text.endIndex) {
            return xmlUnescape(String(text[attr.upperBound..<close.lowerBound]))
        }
        if let attr = text.range(of: "\(name)='"),
           let close = text.range(of: "'", range: attr.upperBound..<text.endIndex) {
            return xmlUnescape(String(text[attr.upperBound..<close.lowerBound]))
        }
        return nil
    }

    /// Inserts xmlns:prefix on the first rdf:Description (expanding a self-closing one).
    private static func ensureNamespace(_ text: inout String, prefix: String, uri: String) {
        if text.contains("xmlns:\(prefix)=") { return }
        guard let desc = text.range(of: "<rdf:Description") else { return }
        guard let gt = text.range(of: ">", range: desc.upperBound..<text.endIndex) else { return }
        let head = text[desc.lowerBound..<gt.lowerBound]
        if head.hasSuffix("/") {
            // <rdf:Description .../> → <rdf:Description ... xmlns:p="uri"></rdf:Description>
            let slashIndex = text.index(before: gt.lowerBound)
            text.replaceSubrange(slashIndex..<gt.upperBound,
                                 with: " xmlns:\(prefix)=\"\(uri)\"></rdf:Description>")
        } else {
            text.insert(contentsOf: " xmlns:\(prefix)=\"\(uri)\"", at: gt.lowerBound)
        }
    }

    /// Sets or removes a qualified XMP field (element or attribute), inserting it before
    /// `</rdf:Description>` when absent. Returns nil if the document cannot be patched.
    private static func patchField(_ text: String, qualified name: String, value: String?, namespacePrefix: String) -> String? {
        let nsMap = ["xmp": xmpNS, "xmpDM": xmpDMNS]
        let nsURI = nsMap[namespacePrefix] ?? ""
        var result = text
        let escaped = value.map { xmlEscape($0) } ?? ""

        // 1. Element form `<name>…</name>`
        if let open = result.range(of: "<\(name)>"),
           let close = result.range(of: "</\(name)>", range: open.upperBound..<result.endIndex) {
            result.replaceSubrange(open.upperBound..<close.lowerBound, with: escaped)
            return result
        }
        // 2. Empty element form `<name/>` (possibly with whitespace)
        if let empty = result.range(of: "<\(name)\\s*/>", options: .regularExpression) {
            if let value = value {
                result.replaceSubrange(empty, with: "<\(name)>\(xmlEscape(value))</\(name)>")
            } else {
                result.removeSubrange(empty)
            }
            return result
        }
        // 3. Attribute form `name="…"` or `name='…'`
        if let attr = result.range(of: "\(name)=\"") ?? result.range(of: "\(name)='") {
            let quote = result[attr.upperBound] == "\"" ? "\"" : "'"
            let after = result.index(after: attr.upperBound)
            if let close = result.range(of: quote, range: after..<result.endIndex) {
                if let value = value {
                    result.replaceSubrange(attr.upperBound..<close.lowerBound, with: xmlEscape(value))
                } else {
                    // Remove preceding whitespace plus the whole attribute.
                    var start = attr.lowerBound
                    while start > result.startIndex {
                        let prev = result.index(before: start)
                        if result[prev] == " " || result[prev] == "\n" || result[prev] == "\t" { start = prev } else { break }
                    }
                    result.removeSubrange(start..<close.upperBound)
                }
                return result
            }
        }
        guard let value = value else { return result } // not present, nothing to clear
        if !result.contains("xmlns:\(namespacePrefix)=") {
            ensureNamespace(&result, prefix: namespacePrefix, uri: nsURI)
        }
        let element = "<\(name)>\(xmlEscape(value))</\(name)>"
        // 4. Insert before closing rdf:Description.
        if let descStart = result.range(of: "<rdf:Description"),
           let close = result.range(of: "</rdf:Description>", range: descStart.upperBound..<result.endIndex) {
            // Guard: the first rdf:Description may be self-closing; ensureNamespace expanded it.
            result.insert(contentsOf: element, at: close.lowerBound)
            return result
        }
        // 5. Last resort: before closing rdf:RDF.
        if let close = result.range(of: "</rdf:RDF>") {
            ensureNamespace(&result, prefix: namespacePrefix, uri: nsURI)
            if let close2 = result.range(of: "</rdf:RDF>") {
                result.insert(contentsOf: element, at: close2.lowerBound)
                return result
            }
        }
        return nil
    }

    private static func patching(_ text: String, marks: PhotoMarks) -> String? {
        // Gate 5B: tolerate UTF-8 BOM before the XML declaration (Lightroom/Bridge exports).
        var input = text
        if input.hasPrefix("\u{FEFF}") { input.removeFirst() }
        guard var result = patchField(input, qualified: "xmp:Rating", value: String(max(0, min(5, marks.rating))), namespacePrefix: "xmp") else { return nil }
        guard let r2 = patchField(result, qualified: "xmp:Label", value: marks.color?.rawValue, namespacePrefix: "xmp") else { return nil }
        result = r2
        let pickValue: String? = {
            switch marks.flag {
            case .pick: return "1"
            case .reject: return "-1"
            case nil: return nil
            }
        }()
        // Older/third-party files might use xmp:pick; normalise it to xmpDM:pick.
        if let rOld = patchField(result, qualified: "xmp:pick", value: nil, namespacePrefix: "xmp") { result = rOld }
        guard let r3 = patchField(result, qualified: "xmpDM:pick", value: pickValue, namespacePrefix: "xmpDM") else { return nil }
        result = r3
        return result
    }

    private static func makeTemplate(marks: PhotoMarks) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZZZZZ"
        let date = formatter.string(from: Date())
        var fields = "      <xmp:Rating>\(max(0, min(5, marks.rating)))</xmp:Rating>\n"
        if let color = marks.color {
            fields += "      <xmp:Label>\(color.rawValue)</xmp:Label>\n"
        }
        if let flag = marks.flag {
            fields += "      <xmpDM:pick>\(flag == .pick ? "1" : "-1")</xmpDM:pick>\n"
        }
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
          <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
            <rdf:Description rdf:about="" xmlns:xmp="\(xmpNS)" xmlns:xmpDM="\(xmpDMNS)">
        \(fields)      <xmp:MetadataDate>\(date)</xmp:MetadataDate>
            </rdf:Description>
          </rdf:RDF>
        </x:xmpmeta>
        """
    }
}
