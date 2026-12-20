import Foundation

struct BurstGroup: Identifiable, Equatable {
    let id: String
    let urls: [URL]
    let start: Date?
    let end: Date?
    var count: Int { urls.count }
}

/// Lightweight burst/similar grouping using only filesystem metadata: consecutive
/// supported image files whose content-modification time gap is small. No thumbnails,
/// EXIF or hashes are decoded, so grouping a large folder is cheap and synchronous.
enum BurstGrouper {
    static let defaultGap: TimeInterval = 2.5
    static let defaultMaxSize = 9

    struct Entry {
        let url: URL
        let date: Date?
        let isImage: Bool
    }

    static func groups(urls: [URL], maxGap: TimeInterval = defaultGap,
                       maxSize: Int = defaultMaxSize) -> [BurstGroup] {
        guard !urls.isEmpty else { return [] }
        let entries: [Entry] = urls.map { url in
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            let isImage = RAWFormats.allExtensions.contains(url.pathExtension.lowercased())
            return Entry(url: url, date: values?.contentModificationDate, isImage: isImage)
        }
        var result: [BurstGroup] = []
        var current: [Entry] = []
        func flush() {
            guard !current.isEmpty else { return }
            let groupURLs = current.map(\.url)
            let key = groupURLs.first?.path ?? UUID().uuidString
            result.append(BurstGroup(id: key, urls: groupURLs,
                                     start: current.compactMap(\.date).min(),
                                     end: current.compactMap(\.date).max()))
            current = []
        }
        for entry in entries {
            guard let date = entry.date else { flush(); current = [entry]; continue }
            if let prev = current.last, let prevDate = prev.date, prev.isImage == entry.isImage,
               abs(date.timeIntervalSince(prevDate)) <= maxGap, current.count < max(1, maxSize) {
                current.append(entry)
            } else {
                flush()
                current = [entry]
            }
        }
        flush()
        return result
    }

    static func group(containing url: URL, in urls: [URL],
                      maxGap: TimeInterval = defaultGap, maxSize: Int = defaultMaxSize) -> BurstGroup? {
        groups(urls: urls, maxGap: maxGap, maxSize: maxSize).first { group in
            group.urls.contains { $0.path == url.path }
        }
    }
}
