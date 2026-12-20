import Foundation
import CoreGraphics
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list {
    let owner = w["kCGWindowOwnerName"] as? String ?? ""
    let name = w["kCGWindowName"] as? String ?? ""
    if owner.contains("FramePick") || owner.contains("帧择") {
        print(w["kCGWindowNumber"] ?? "", "|", owner, "|", name, "|", w["kCGWindowBounds"] ?? "")
    }
}
