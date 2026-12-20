import AppKit

/// AppKit-level event monitor for the custom title bar strip.
/// SwiftUI background gestures proved unreliable for double-click-to-fill, so we inspect
/// mouse events before they are dispatched, independent of SwiftUI hit testing.
///  - double-click in the top bar (right of the traffic lights) → fill the desktop / restore
///  - press + drag in the top bar → move the window (buttons still receive simple clicks)
@MainActor
final class TopBarMonitor {
    private var monitor: Any?
    private var pendingWindow: NSWindow?
    private var pendingStartMouse: NSPoint = .zero
    private var pendingStartOrigin: NSPoint = .zero
    private var dragging = false

    /// Height of the title-bar strip in points, measured from the window's top edge.
    /// This deliberately includes the hidden native title-bar area above the SwiftUI
    /// controls, which is where a double-click usually lands.
    private let topBarHeight: CGFloat = 84
    /// Keep clear of the red/yellow/green traffic lights on the left.
    private let trafficLightGuard: CGFloat = 84

    func install() {
        guard monitor == nil else { return }
        if ProcessInfo.processInfo.environment["YUZE_TRACE"] == "1" {
            FileHandle.standardError.write("TRACE TopBarMonitor installed\n".data(using: .utf8)!)
        }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            guard let self = self else { return event }
            return self.handle(event)
        }
    }

    deinit {
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func topBarWindow(for event: NSEvent) -> NSWindow? {
        guard let window = event.window else { return nil }
        // Use window/screen coordinates: contentView excludes the hidden title-bar
        // strip on this macOS version, so measuring against contentView.bounds missed
        // double-clicks near the very top of the bar.
        let frame = window.frame
        let screenPoint = window.convertPoint(toScreen: event.locationInWindow)
        guard screenPoint.x - frame.minX > trafficLightGuard else { return nil }
        guard screenPoint.y >= frame.maxY - topBarHeight && screenPoint.y <= frame.maxY + 1 else { return nil }
        return window
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .leftMouseDown:
            guard let window = topBarWindow(for: event) else {
                pendingWindow = nil
                dragging = false
                return event
            }
            if event.clickCount == 2 {
                if ProcessInfo.processInfo.environment["YUZE_TRACE"] == "1" {
                    FileHandle.standardError.write("TRACE TopBarMonitor doubleClick -> toggleZoom\n".data(using: .utf8)!)
                }
                WindowChrome.toggleZoom()
                pendingWindow = nil
                dragging = false
                return nil
            }
            if event.clickCount == 1 {
                pendingWindow = window
                pendingStartMouse = NSEvent.mouseLocation
                pendingStartOrigin = window.frame.origin
                dragging = false
            }
            return event

        case .leftMouseDragged:
            guard let window = pendingWindow, event.window === window else { return event }
            let mouse = NSEvent.mouseLocation
            let dx = mouse.x - pendingStartMouse.x
            let dy = mouse.y - pendingStartMouse.y
            if !dragging && hypot(dx, dy) > 4 {
                dragging = true
            }
            if dragging {
                window.setFrameOrigin(NSPoint(x: pendingStartOrigin.x + dx, y: pendingStartOrigin.y + dy))
                return nil
            }
            return event

        case .leftMouseUp:
            let wasDragging = dragging
            let dragWindow = pendingWindow
            pendingWindow = nil
            dragging = false
            guard wasDragging else { return event }
            if let window = dragWindow {
                let mouse = NSEvent.mouseLocation
                let snapped = WindowChrome.snapToEdge(for: window, mouse: mouse)
                if ProcessInfo.processInfo.environment["YUZE_TRACE"] == "1" {
                    let line = "TRACE TopBarMonitor dragEnd mouse=\(Int(mouse.x)),\(Int(mouse.y)) snapped=\(snapped)\n"
                    FileHandle.standardError.write(line.data(using: .utf8)!)
                }
            }
            return nil

        default:
            return event
        }
    }
}
