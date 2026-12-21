import SwiftUI

/// Preview + explicit confirmation before any burst group flags are changed.
struct BurstReviewView: View {
    @EnvironmentObject var state: AppState
    let onClose: () -> Void
    @State private var selectedKeep: [String: String] = [:]
    private var coordinator: BurstCoordinator { state.burstCoordinator }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "squareshape.split.3x3").font(.system(size: 18)).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("连拍分组审阅").font(.system(size: 16, weight: .semibold))
                    Text("按 EXIF 拍摄时间 + 相机 + 画面相似度；缺少拍摄时间不自动分组").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                if coordinator.scanning { ProgressView().controlSize(.small) }
                Button("重新扫描") { Task { await coordinator.scan() } }.disabled(coordinator.scanning)
                Button("关闭", action: onClose).keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider().overlay(Color.white.opacity(0.08))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if coordinator.scanning {
                        ProgressView("正在分析连拍…").frame(maxWidth: .infinity, alignment: .center).padding(30)
                    } else if coordinator.groups.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("没有可信的连拍组").font(.system(size: 14, weight: .semibold))
                            Text(coordinator.lastScanNote.isEmpty ? "当前文件夹没有检测到可确认的连拍组。" : coordinator.lastScanNote)
                                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
                        }.padding(16)
                    } else {
                        Text(coordinator.lastScanNote).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                        if coordinator.canUndo {
                            Button("撤销上次连拍打组（恢复原旗标）") { coordinator.undoLastGroupMark() }
                                .buttonStyle(.bordered)
                        }
                        ForEach(Array(coordinator.groups.enumerated()), id: \.element.id) { idx, group in
                            groupCard(idx: idx + 1, group: group)
                        }
                        Text("确认后只改旗标：保留一张 Pick，其余 Reject；不影响星级/颜色、不删除文件。分组判断只作辅助，请人工确认。")
                            .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45))
                    }
                }.padding(16)
            }
            Divider().overlay(Color.white.opacity(0.08))
            HStack {
                Text("想关闭此功能？「配置」菜单 → 启用连拍分组").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                Spacer()
                Button("关闭", action: onClose)
            }.padding(.horizontal, 16).padding(.vertical, 9)
        }
        .frame(width: 900, height: 680)
        .background(Color(red: 0.055, green: 0.062, blue: 0.082))
        .preferredColorScheme(.dark)
        .task { if coordinator.groups.isEmpty && !coordinator.scanning { await coordinator.scan() } }
    }

    private func groupCard(idx: Int, group: SmartBurstGroup) -> some View {
        let keepPath = selectedKeep[group.id]
        let duration = group.end.timeIntervalSince(group.start)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("组 \(idx) · \(group.count) 张 · \(String(format: "%.2f", group.maxGap))s 最大间隔 · 相似度 \(Int((group.averageSimilarity * 100).rounded()))%")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button("保留所选，其余标为拒绝") {
                    guard let keepPath = keepPath, let keep = group.urls.first(where: { $0.path == keepPath }) else { return }
                    let alert = NSAlert()
                    alert.messageText = "确认连拍打组标记？"
                    alert.informativeText = "将保留 \(keep.lastPathComponent) 为 Pick；本组其余 \(group.count - 1) 张标为 Reject。\n只写 XMP 旗标，不删除文件，也不改星级/颜色；可在审阅窗口撤销本次打组。"
                    alert.addButton(withTitle: "标为拒绝")
                    alert.addButton(withTitle: "取消")
                    if alert.runModal() == .alertFirstButtonReturn {
                        coordinator.applyKeep(in: group, keep: keep)
                    }
                }.disabled(keepPath == nil || coordinator.scanning)
            }
            ScrollView(.horizontal, showsIndicators: true) {
                LazyHStack(spacing: 8) {
                    ForEach(group.urls, id: \.self) { url in
                        Button {
                            selectedKeep[group.id] = url.path
                        } label: {
                            VStack(spacing: 3) {
                                BurstReviewThumb(url: url, isSelected: keepPath == url.path)
                                Text(url.lastPathComponent).font(.system(size: 9)).lineLimit(1).truncationMode(.middle).frame(width: 128)
                                if let r = state.ratings[url.path], r > 0 { Text(String(repeating: "★", count: r)).font(.system(size: 9)).foregroundStyle(.yellow.opacity(0.85)) }
                            }
                            .padding(4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(keepPath == url.path ? Color.accentColor.opacity(0.25) : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(keepPath == url.path ? Color.accentColor : Color.white.opacity(0.08), lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.08)))
    }
}

private struct BurstReviewThumb: View {
    @EnvironmentObject var state: AppState
    let url: URL
    let isSelected: Bool
    @State private var image: CGImage?
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(Color.black.opacity(0.35))
            if let image = image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: 128, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .task(id: url.path) { image = await state.thumbnail(for: url) }
    }
}
