import SwiftUI
import AppKit
import CoreGraphics

/// Burst comparison grid: selected photos from the filmstrip (⌘ single toggle, Shift
/// contiguous range), or the current + next 3 when nothing is multi-selected. All
/// panes share one zoom/pan transform (pinch/⌘-scroll-like magnification + drag).
struct CompareOverlay: View {
    @EnvironmentObject var state: AppState
    @State private var images: [String: CGImage] = [:]
    @State private var zoom: CGFloat = CompareOverlay.debugInitialZoom
    @State private var baseZoom: CGFloat = CompareOverlay.debugInitialZoom
    @State private var pan: CGSize = .zero
    @State private var basePan: CGSize = .zero

    private static var debugInitialZoom: CGFloat {
        let v = Double(ProcessInfo.processInfo.environment["YUZE_COMPARE_ZOOM"] ?? "1") ?? 1
        return CGFloat(min(8.0, max(1.0, v)))
    }

    private var urls: [URL] {
        CompareLayout.displayURLs(selected: state.compareSelection, files: state.files,
                                  anchorIndex: state.compareAnchorIndex)
    }

    private var listKey: String { urls.map(\.path).joined(separator: "|") }

    private func setZoom(_ z: CGFloat) {
        zoom = min(8.0, max(1.0, z))
        baseZoom = zoom
        if zoom <= 1.001 { pan = .zero; basePan = .zero }
    }

    var body: some View {
        GeometryReader { geo in
            let list = urls
            let grid = CompareLayout.grid(count: list.count, width: geo.size.width, height: geo.size.height)
            let cols = grid.columns
            let rows = grid.rows
            let spacing = CompareLayout.spacing
            let cellH = grid.cellHeight
            let maxPanX = max(0, (geo.size.width / 2 - 12) * (zoom - 1))
            let maxPanY = max(0, cellH * (zoom - 1))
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
                    Button("−") { setZoom(zoom / 1.25) }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.65))
                    Text("\(Int((zoom * 100).rounded()))%")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(zoom == 1 ? Color.white.opacity(0.42) : Color.white.opacity(0.88))
                        .frame(width: 36)
                    Button("+") { setZoom(zoom * 1.25) }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.65))
                    Button("适应") { setZoom(1.0) }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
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
                ScrollView(.vertical, showsIndicators: false) {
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
                            .gesture(DragGesture(minimumDistance: 3)
                                .onChanged { value in
                                    pan = CGSize(width: min(maxPanX, max(-maxPanX, basePan.width + value.translation.width)),
                                                 height: min(maxPanY, max(-maxPanY, basePan.height + value.translation.height)))
                                }
                                .onEnded { _ in basePan = pan })
                            .simultaneousGesture(MagnificationGesture()
                                .onChanged { value in zoom = min(8.0, max(1.0, baseZoom * value)) }
                                .onEnded { _ in baseZoom = zoom; basePan = pan; if zoom <= 1.001 { pan = .zero; basePan = .zero } })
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
                            if images[url.path] == nil, let img = await state.compareImage(for: url) {
                                images[url.path] = img
                            }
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
        }
    }
}
