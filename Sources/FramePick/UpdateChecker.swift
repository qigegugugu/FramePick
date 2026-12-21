import Foundation
import AppKit

/// Lightweight GitHub Releases update check. It does NOT silently download/replace the
/// app: it compares the release tag with the running version and opens the release page
/// for a signed/notarized DMG download. No third-party updater dependency.
enum UpdateChecker {
    static let releasesAPI = URL(string: "https://api.github.com/repos/qigegugugu/FramePick/releases/latest")!
    static let releasesPage = URL(string: "https://github.com/qigegugugu/FramePick/releases/latest")!

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func numbers(_ s: String) -> [Int] {
            s.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                .split(separator: "-").first.map(String.init)?
                .split(separator: ".").map { Int($0) ?? 0 } ?? []
        }
        let a = numbers(candidate), b = numbers(current)
        let n = max(a.count, b.count, 3)
        for i in 0..<n {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    static func currentVersion() -> String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    struct Latest: Sendable { let version: String; let page: URL }
    static func fetchLatest() async throws -> Latest {
        var req = URLRequest(url: releasesAPI)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("FramePick", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "FramePick.Update", code: 1, userInfo: [NSLocalizedDescriptionKey: "GitHub 返回非成功状态"])
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else {
            throw NSError(domain: "FramePick.Update", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法解析 Release 信息"])
        }
        let page = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? releasesPage
        return Latest(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, page: page)
    }
}
