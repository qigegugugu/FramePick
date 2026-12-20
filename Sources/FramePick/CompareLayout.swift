import Foundation
import CoreGraphics

struct CompareGrid: Equatable {
    let columns: Int
    let rows: Int
    let cellHeight: CGFloat
}

/// Pure layout/selection policy for the burst comparison overlay.
enum CompareLayout {
    static let maxSelected = 9
    static let autoCount = 6
    static let spacing: CGFloat = 8
    static let headerHeight: CGFloat = 46
    static let padding: CGFloat = 12
    static let minCellHeight: CGFloat = 150

    /// Manual selection shows the chosen photos (first 9). Automatic mode shows the
    /// current photo and the following ones up to 6 (3×2 on the usual 3-column grid).
    static func displayURLs(selected: [URL], files: [URL], anchorIndex: Int,
                            limit: Int = maxSelected, autoLimit: Int = autoCount) -> [URL] {
        if selected.count >= 2 { return Array(selected.prefix(limit)) }
        guard !files.isEmpty else { return [] }
        let start = min(max(0, anchorIndex), files.count - 1)
        return Array(files[start..<min(start + autoLimit, files.count)])
    }

    static func columns(for count: Int) -> Int {
        if count <= 2 { return max(1, count) }
        return count <= 4 ? 2 : 3
    }

    static func grid(count: Int, width: CGFloat, height: CGFloat, spacing: CGFloat = spacing,
                     headerHeight: CGFloat = headerHeight, padding: CGFloat = padding,
                     minCellHeight: CGFloat = minCellHeight) -> CompareGrid {
        let c = columns(for: count)
        let rows = max(1, Int(ceil(Double(max(1, count)) / Double(c))))
        let availableH = height - headerHeight - padding
        let cellH = max(minCellHeight, (availableH - CGFloat(rows - 1) * spacing) / CGFloat(rows))
        return CompareGrid(columns: c, rows: rows, cellHeight: cellH)
    }
}
