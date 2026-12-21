import SwiftUI
import AppKit
import CoreGraphics

/// Burst comparison grid: selected photos from the filmstrip (⌘ single toggle, Shift
/// contiguous range), or the current + next 3 when nothing is multi-selected. All
/// panes share one zoom/pan transform (pinch/⌘-scroll-like magnification + drag).
struct CompareOverlay: View {
    @EnvironmentObject var state: AppState
    @Environment(\.displayScale) private var displayScale
    @State private var images: [String: CGImage] = [:]
    @State private var pixelSizes: [String: CGSize] = [:]
    @State private var scrollPanLimit: CGSize = .zero
    @State private var scrollMonitor: Any?
    @State private var zoom: CGFloat = CompareOverlay.debugInitialZoom
    @State private var baseZoom: CGFloat = CompareOverlay.debugInitialZoom
    @State private var pinchStartZoom: CGFloat?
    @State private var pan: CGSize = .zero
    @State private var basePan: CGSize = .zero
    @State private var keyMonitor: Any?

    /// Compare uses 2048px preview images; >4× only magnifies blur and produces
    /// confusing huge percentages (e.g. 596%) without adding real detail.
    private static let maxZoom: CGFloat = 4.0

    private static var debugInitialZoom: CGFloat {
        let v = Double(ProcessInfo.processInfo.environment["YUZE_COMPARE_ZOOM"] ?? "1") ?? 1
        return CGFloat(min(8.0, max(1.0, v)))
    }

    private var urls: [URL] {
        CompareLayout.displayURLs(selected: state.compareSelection, files: state.files,
                                  anchorIndex: state.compareAnchorIndex)
    }

    private var listKey: String { urls.map(\.path).joined(separator: "|") }

    private func setZoom(_ z: CGFloat, maxPan: CGSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)) {
        zoom = min(Self.maxZoom, max(1.0, z))
        baseZoom = zoom
        if zoom <= 1.001 {
            pan = .zero; basePan = .zero
        } else {
            pan = CGSize(width: min(maxPan.width, max(-maxPan.width, pan.width)),
                         height: min(maxPan.height, max(-maxPan.height, pan.height)))
            basePan = pan
        }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [self] event in
            guard let window = event.window, window.isKeyWindow,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            guard zoom > 1.001 else { return event }
            let dx = event.scrollingDeltaX
            let dy = event.scrollingDeltaY
            guard abs(dx) > 0.01 || abs(dy) > 0.01 else { return event }
            let mx = scrollPanLimit.width, my = scrollPanLimit.height
            pan = CGSize(width: min(mx, max(-mx, pan.width + dx)),
                         height: min(my, max(-my, pan.height + dy)))
            basePan = pan
            return nil
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [self] event in
            guard let window = event.window, window.isKeyWindow else { return event }
            if let responder = window.firstResponder, responder is NSTextView { return event }
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            switch chars {
            case "=", "+": setZoom(zoom * 1.25); return nil
            case "-", "_": setZoom(zoom / 1.25); return nil
            case "z": setZoom(1.0); return nil
            default: return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        if let m = scrollMonitor { NSEvent.removeMonitor(m); scrollMonitor = nil }
    }

    var body: some View {
        GeometryReader { geo in
            let list = urls
            let grid = CompareLayout.grid(count: list.count, width: geo.size.width, height: geo.size.height)
            let cols = grid.columns
            let rows = grid.rows
            let spacing = CompareLayout.spacing
            let cellH = grid.cellHeight
            let cellW = max(1, (geo.size.width - 24 - spacing * CGFloat(max(cols - 1, 0))) / CGFloat(max(cols, 1)))
            // Pan bounds belong to ONE cell, not the whole grid. Scaling is centered on
            // each cell; the same pan is applied to every pane synchronously.
            let maxPanX = max(0, cellW * (zoom - 1) / 2)
            let maxPanY = max(0, max(1, cellH - 26) * (zoom - 1) / 2)
            let panLimit = CGSize(width: maxPanX, height: maxPanY)
            // Zoom semantics match the main viewer: 100% = 1 original-image pixel per
            // device pixel. Compare panes still use a 2048px preview texture, so >100%
            // may upscale; fit adjusts the ratio to the current cell size.
            let original = list.first.flatMap { pixelSizes[$0.path] }
                ?? images[list.first?.path ?? ""].map { CGSize(width: $0.width, height: $0.height) }
                ?? CGSize(width: 1, height: 1)
            let imageAreaW = max(1, cellW - 12)
            let imageAreaH = max(1, cellH - 12 - 22)
            let fitRatio = min(imageAreaW * displayScale / max(original.width, 1),
                               imageAreaH * displayScale / max(original.height, 1))
            VStack(spacing: spacing) {
                HStack(spacing: 10) {
                    Text(state.compareSelection.count >= 2
                         ? (state.compareSelection.count > AppState.maxCompareCount
                            ? "自选对比 · \(list.count)/共 \(state.compareSelection.count) 张（上限 \(AppState.maxCompareCount)）"
                            : "自选对比 · \(state.compareSelection.count) 张")
                         : "连拍对比 · \(list.count) 张")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                    if let first = list.first, let last = list.last {
                        Text("\(first.lastPathComponent) — \(last.lastPathComponent)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.42))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("−") { setZoom(zoom / 1.25, maxPan: panLimit) }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.65))
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                        .help("缩小对比（− 键）")
                    Text("\(Int((fitRatio * zoom * 100).rounded()))%")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(zoom == 1 ? Color.white.opacity(0.42) : Color.white.opacity(0.88))
                        .frame(width: 46)
                        .help("100% = 原图 1 像素对屏幕 1 设备像素；适应窗口时为 \(Int((fitRatio * 100).rounded()))%；对比预览分辨率约 2048px")
                    Button("+") { setZoom(zoom * 1.25, maxPan: panLimit) }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.65))
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                        .help("放大对比（+ 键）")
                    Button("适应") { setZoom(1.0, maxPan: panLimit) }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
                        .help("适应窗口（Z 键）")
                    Button("100%") { setZoom(1.0 / max(fitRatio, 0.0001), maxPan: panLimit) }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
                        .help("按原图像素 1:1 显示（对比预览可能被放大）")
                    if state.compareSelection.count < 2 {
                        Button("◀") { state.shiftCompare(-1) }
                            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
                            .help("上一组")
                        Button("▶") { state.shiftCompare(1) }
                            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
                            .help("下一组")
                    }
                    Button("关闭") { state.closeCompare() }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.85))
                }
                .font(.system(size: 11, weight: .medium))
                .frame(height: 26)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: cols), spacing: spacing) {
                    ForEach(list, id: \.path) { url in
                        VStack(spacing: 5) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.035))
                                if let img = images[url.path] {
                                    Image(nsImage: NSImage(cgImage: img, size: .zero))
                                        .resizable()
                                        .interpolation(.high)
                                        .aspectRatio(contentMode: .fit)
                                        .scaleEffect(zoom)
                                        .offset(pan)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                } else {
                                    ProgressView().controlSize(.small)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                            .contentShape(Rectangle())
                            .onTapGesture { state.pickCompare(url) }
                            .highPriorityGesture(DragGesture(minimumDistance: 3)
                                .onChanged { value in
                                    pan = CGSize(width: min(maxPanX, max(-maxPanX, basePan.width + value.translation.width)),
                                                 height: min(maxPanY, max(-maxPanY, basePan.height + value.translation.height)))
                                }
                                .onEnded { _ in basePan = pan })
                            .simultaneousGesture(MagnificationGesture()
                                .onChanged { value in
                                    if pinchStartZoom == nil { pinchStartZoom = zoom; basePan = pan }
                                    let newZoom = min(CompareOverlay.maxZoom, max(1.0, (pinchStartZoom ?? zoom) * value))
                                    zoom = newZoom
                                    let mx = max(0, cellW * (newZoom - 1) / 2)
                                    let my = max(0, max(1, cellH - 26) * (newZoom - 1) / 2)
                                    pan = CGSize(width: min(mx, max(-mx, pan.width)),
                                                 height: min(my, max(-my, pan.height)))
                                }
                                .onEnded { _ in
                                    pinchStartZoom = nil
                                    baseZoom = zoom; basePan = pan
                                    if zoom <= 1.001 { pan = .zero; basePan = .zero }
                                })
                            HStack(spacing: 6) {
                                Text(url.lastPathComponent)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                let rating = state.rating(for: url)
                                Text(String(repeating: "★", count: rating) + String(repeating: "☆", count: 5 - rating))
                                    .font(.system(size: 10))
                                    .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.30).opacity(0.9))
                            }
                        }
                        .padding(6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(0.035))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                        .frame(height: cellH)
                        .help("点击将 \(url.lastPathComponent) 设为当前照片；双指捏合/拖动可同步缩放平移")
                        .task(id: url.path) {
                            if images[url.path] == nil, let result = await state.compareImage(for: url) {
                                images[url.path] = result.image
                                pixelSizes[url.path] = result.pixelSize
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color.black.opacity(0.92))
            .onChange(of: listKey) { _, _ in
                setZoom(1.0)
            }
            .onChange(of: panLimit) { _, new in scrollPanLimit = new }
            .onAppear { installKeyMonitor(); scrollPanLimit = panLimit }
            .onDisappear { removeKeyMonitor() }
        }
    }
}
