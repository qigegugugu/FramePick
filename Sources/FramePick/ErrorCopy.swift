import Foundation

/// P2-2 final: standard user-facing error copy = file name + reason + next step.
/// Absolute paths are reduced to basenames before display.
enum ErrorCopy {
    static func basenameOnly(_ text: String) -> String {
        let pattern = #"/[^\s"'：:()（）\n]+"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        var out = text
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            let p = ns.substring(with: m.range)
            let base = URL(fileURLWithPath: p).lastPathComponent
            if let r = Range(m.range, in: out) { out.replaceSubrange(r, with: base) }
        }
        return out
    }

    static func nextStep(for message: String) -> String {
        let low = message.lowercased()
        if low.contains("no space") || low.contains("enospc") || message.contains("空间") {
            return "请释放磁盘空间后重试；照片文件未被修改。"
        }
        if low.contains("read-only") || low.contains("readonly") || low.contains("permission") || message.contains("只读") || message.contains("权限") {
            return "请检查文件夹/文件读写权限或只读卷后重试；照片文件未被修改。"
        }
        if message.contains("外部修改") || low.contains("conflict") {
            return "请到 XMP 同步助手确认后再写入；未覆盖外部修改。"
        }
        return "请检查文件权限/格式后重试；照片文件未被修改。"
    }

    static func text(file: String?, reason: String, next: String) -> String {
        let name = file.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "未知文件"
        return "\(name)\n原因：\(basenameOnly(reason))\n下一步：\(next)"
    }

    static func xmpFailure(path: String, message: String) -> String {
        text(file: path, reason: "XMP 写入失败：\(message)", next: nextStep(for: message))
    }
    static func decodeFailure(file: URL) -> String {
        text(file: file.path, reason: "无法解码该 RAW", next: "请检查文件格式、权限，或尝试使用预览/其他文件。")
    }
}
