import Foundation
import CoreGraphics
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let mine = list.filter { w in
    let owner = w["kCGWindowOwnerName"] as? String ?? ""
    return owner.contains("FramePick") || owner.contains("帧择")
}.sorted { a, b in
    let ra = (a["kCGWindowBounds"] as? [String: Any]) ?? [:]
    let rb = (b["kCGWindowBounds"] as? [String: Any]) ?? [:]
    let aa = (ra["Width"] as? Double ?? 0) * (ra["Height"] as? Double ?? 0)
    let bb = (rb["Width"] as? Double ?? 0) * (rb["Height"] as? Double ?? 0)
    return aa > bb
}
for w in mine {  // largest main window first; tooltips/popups come later
    let owner = w["kCGWindowOwnerName"] as? String ?? ""
    let name = w["kCGWindowName"] as? String ?? ""
    print(w["kCGWindowNumber"] ?? "", "|", owner, "|", name, "|", w["kCGWindowBounds"] ?? "")
}
