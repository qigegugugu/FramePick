import Foundation

/// UI filter for pick / reject flags. Orthogonal to star rating and colour label.
enum FlagFilter: String, CaseIterable, Equatable, Sendable {
    case all
    case pick
    case reject
    case unflagged

    var title: String {
        switch self {
        case .all: return "全部旗标"
        case .pick: return "仅保留"
        case .reject: return "仅拒绝"
        case .unflagged: return "未标记旗标"
        }
    }
}

/// UI filter for colour labels. `.none` means "has no colour label".
enum ColorFilter: Equatable, Sendable {
    case all
    case none
    case label(ColorLabel)
}

/// Pure selection/filter rules. Extracted from AppState so filtering is deterministic and
/// unit-testable without launching or decoding any image.
enum SelectionRules {
    static func matches(url: URL, ratings: [String: Int], flags: [String: PhotoFlag],
                        colors: [String: ColorLabel], minRating: Int,
                        flagFilter: FlagFilter, colorFilter: ColorFilter) -> Bool {
        let key = url.path
        let rating = ratings[key] ?? 0
        if minRating > 0 && rating < minRating { return false }
        let flag = flags[key]
        switch flagFilter {
        case .all: break
        case .pick: if flag != .pick { return false }
        case .reject: if flag != .reject { return false }
        case .unflagged: if flag != nil { return false }
        }
        let color = colors[key]
        switch colorFilter {
        case .all: break
        case .none: if color != nil { return false }
        case .label(let wanted): if color != wanted { return false }
        }
        return true
    }

    static func apply(files: [URL], ratings: [String: Int], flags: [String: PhotoFlag],
                      colors: [String: ColorLabel], minRating: Int,
                      flagFilter: FlagFilter, colorFilter: ColorFilter) -> [URL] {
        files.filter { matches(url: $0, ratings: ratings, flags: flags, colors: colors,
                               minRating: minRating, flagFilter: flagFilter, colorFilter: colorFilter) }
    }

    static func isActive(minRating: Int, flagFilter: FlagFilter, colorFilter: ColorFilter) -> Bool {
        minRating > 0 || flagFilter != .all || colorFilter != .all
    }

    static func summary(minRating: Int, flagFilter: FlagFilter, colorFilter: ColorFilter) -> String {
        var parts: [String] = []
        if minRating > 0 { parts.append("≥\(minRating)★") }
        if flagFilter != .all { parts.append(flagFilter.title) }
        switch colorFilter {
        case .all: break
        case .none: parts.append("无颜色")
        case .label(let c): parts.append("\(c.chineseName)色")
        }
        return parts.isEmpty ? "全部" : parts.joined(separator: " · ")
    }
}
