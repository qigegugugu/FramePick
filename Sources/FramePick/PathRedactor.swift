import Foundation

/// Gate 5B: log/error redaction for absolute paths, including spaces and Unicode.
/// Primary call sites still pass basenames or structured fields; this is a safety net.
enum PathRedactor {
    private static let extPattern = "ARW|CR2|CR3|NEF|RAF|ORF|RW2|DNG|JPG|JPEG|HEIC|XMP|TXT|PLIST|JSON|PART"
    private static let pathRegex: NSRegularExpression = {
        // Lazy up to a known file extension so spaces/Chinese/Unicode in the path are
        // consumed, but trailing " 42ms" / punctuation stays outside the match.
        let p = "/(?:[^\\n\\\"'<>])*?\\.(?:\(extPattern))(?=\\s|$|[,;:)\\]])"
        return try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
    }()
    private static let fallbackToken: NSRegularExpression = {
        try! NSRegularExpression(pattern: "/[^\\s\\\"'<>]+")
    }()

    static func redact(_ message: String) -> String {
        var out = message
        for re in [pathRegex, fallbackToken] {
            let ns = out as NSString
            let matches = re.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed()
            for m in matches {
                let token = ns.substring(with: m.range)
                out = (out as NSString).replacingCharacters(in: m.range, with: (token as NSString).lastPathComponent)
            }
        }
        return out
    }
}
