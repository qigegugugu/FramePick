import SwiftUI

/// In-app XMP synchronisation helper. It never silently overwrites: both directions
/// scan first, show field-level xmp.conflicts, and require an explicit confirmation step.
struct XMPSyncView: View {
    @EnvironmentObject var state: AppState
    let onClose: () -> Void

    private var xmp: XMPCoordinator { state.xmpCoordinator }

    private var folder: URL? { state.folderURL }
    typealias PendingAction = XMPCoordinator.PendingAction

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 18)).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("XMP 同步助手").font(.system(size: 16, weight: .semibold))
                    Text(folder?.path ?? "未打开文件夹").font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5)).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                if xmp.scanning || xmp.busy { ProgressView().controlSize(.small) }
                Button("关闭", action: onClose).keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider().overlay(Color.white.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    stepBar
                    mappingCard
                    scanCard
                    if !xmp.conflicts.isEmpty { conflictCard }
                    actionCard
                    if !xmp.lastResult.isEmpty {
                        Text(xmp.lastResult).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
                    }
                }
                .padding(16)
            }
            Divider().overlay(Color.white.opacity(0.08))
            HStack(spacing: 8) {
                Text(xmp.status).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text("只读写同名 .xmp sidecar，不改 RAW").font(.system(size: 10)).foregroundStyle(.white.opacity(0.35))
            }
            .padding(.horizontal, 16).padding(.vertical, 9)
        }
        .frame(width: 780, height: 660)
        .background(Color(red: 0.055, green: 0.062, blue: 0.082))
        .preferredColorScheme(.dark)
        .task { await rescan() }
    }

    private var stepBar: some View {
        HStack(spacing: 8) {
            step(1, "扫描 sidecar", active: true)
            Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.white.opacity(0.3))
            step(2, "冲突确认", active: !xmp.conflicts.isEmpty || xmp.pendingAction != nil)
            Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.white.opacity(0.3))
            step(3, "执行并回读结果", active: !xmp.lastResult.isEmpty)
            Spacer()
            Text("当前文件夹 \(xmp.files.count) 张").font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.5))
        }
    }

    private func step(_ n: Int, _ title: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Text("\(n)").font(.system(size: 10, weight: .bold, design: .monospaced))
                .frame(width: 18, height: 18)
                .background(Circle().fill(active ? Color.accentColor.opacity(0.85) : Color.white.opacity(0.08)))
            Text(title).font(.system(size: 11, weight: active ? .semibold : .regular))
                .foregroundStyle(.white.opacity(active ? 0.9 : 0.4))
        }
    }

    private var mappingCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("字段映射（兼容 Adobe XMP）").font(.system(size: 13, weight: .semibold))
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                GridRow {
                    Text("帧择字段").foregroundStyle(.white.opacity(0.45))
                    Text("XMP 标签").foregroundStyle(.white.opacity(0.45))
                    Text("Lightroom / C1 / Bridge 兼容说明").foregroundStyle(.white.opacity(0.45))
                }
                GridRow {
                    Text("星级 0–5★")
                    Text("xmp:Rating").font(.system(size: 11, design: .monospaced))
                    Text("Adobe 通用；0 表示未评分，Lightroom/C1/Bridge 可读")
                }
                GridRow {
                    Text("保留 / 拒绝")
                    Text("xmpDM:pick = 1 / -1").font(.system(size: 11, design: .monospaced))
                    Text("保留/拒绝写入此字段，清除时移除；不同软件对旗标支持不同，颜色与星级最通用")
                }
                GridRow {
                    Text("颜色标签")
                    Text("xmp:Label = Red / Yellow / Green / Blue / Purple").font(.system(size: 11, design: .monospaced))
                    Text("Adobe 通用颜色名；其他软件可能使用自己的 label 映射")
                }
            }
            .font(.system(size: 11))
            Text("未识别的 XMP 字段（如 crs:Exposure2012、CreatorTool、关键词）原样保留；首次写入新建同名 .xmp。")
                .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45))
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.07)))
    }

    private var scanCard: some View {
        HStack(spacing: 14) {
            infoPill("照片", "\(xmp.files.count)")
            infoPill("已有 sidecar", "\(xmp.existingCount)")
            infoPill("无 sidecar", "\(max(0, xmp.files.count - xmp.existingCount))")
            infoPill("字段冲突", "\(xmp.conflicts.count)", warn: !xmp.conflicts.isEmpty)
            Spacer()
            Button("重新扫描") { Task { await rescan() } }
                .disabled(xmp.scanning || xmp.busy)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.07)))
    }

    private func infoPill(_ title: String, _ value: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
            Text(value).font(.system(size: 16, weight: .semibold, design: .monospaced))
                .foregroundStyle(warn ? Color(red: 1.0, green: 0.68, blue: 0.30) : Color.white.opacity(0.9))
        }
    }

    private var conflictCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(red: 1.0, green: 0.68, blue: 0.30))
                Text("发现 \(xmp.conflicts.count) 个 sidecar 与应用内标记不一致").font(.system(size: 12, weight: .semibold))
                Spacer()
            }
            Text("请选择下面动作前先确认：读回会用 sidecar 覆盖应用内标记；写入会用应用内标记覆盖这些 sidecar 字段。其他 XMP 字段始终保留。")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(xmp.conflicts.prefix(40)) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(.white.opacity(0.9))
                            Text("应用：\(markText(c.memory))    XMP：\(markText(c.sidecar))")
                                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    if xmp.conflicts.count > 40 {
                        Text("… 其余 \(xmp.conflicts.count - 40) 个冲突未在此展开").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.4))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 150)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(red: 0.28, green: 0.18, blue: 0.05).opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color(red: 1.0, green: 0.68, blue: 0.30).opacity(0.32)))
    }

    private var actionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("同步方式（方向必须由你确认）").font(.system(size: 13, weight: .semibold))
            HStack(alignment: .top, spacing: 12) {
                actionTile(title: "从 XMP 读回",
                           detail: "以磁盘 sidecar 为准：把星级、保留/拒绝、颜色读回应用内并刷新筛选。",
                           icon: "arrow.down.doc") {
                    Task { await xmp.requestAction(.readBack) }
                }
                actionTile(title: "把应用标记写入 XMP",
                           detail: "以应用内为准：把当前星级、旗标、颜色写入所有同名 sidecar，保留未知字段。",
                           icon: "arrow.up.doc") {
                    Task { await xmp.requestAction(.writeMemory) }
                }
            }
            if let pending = xmp.pendingAction {
                HStack(spacing: 10) {
                    Text(pending == .readBack ? "存在冲突：确认从 XMP 覆盖应用内标记？" : "存在冲突：确认以应用标记覆盖上述 sidecar 字段？")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(red: 1.0, green: 0.74, blue: 0.36))
                    Spacer()
                    Button("取消") { xmp.cancelPendingAction() }
                    Button(pending == .readBack ? "确认从 XMP 读回" : "确认以应用为准写入") {
                        Task { await xmp.perform(pending) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(xmp.busy)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(red: 0.28, green: 0.18, blue: 0.05).opacity(0.6)))
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.07)))
    }

    private func actionTile(title: String, detail: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                    Text(title).font(.system(size: 12, weight: .semibold))
                }
                Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.055)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.09)))
        }
        .buttonStyle(.plain)
        .disabled(xmp.busy || xmp.scanning || xmp.files.isEmpty)
    }

    private func markText(_ m: PhotoMarks) -> String {
        var parts = ["\(m.rating)★"]
        if let f = m.flag { parts.append(f == .pick ? "保留" : "拒绝") }
        if let c = m.color { parts.append(c.chineseName) }
        return parts.joined(separator: " ")
    }

    private func rescan() async { await xmp.rescanCurrentFolder() }

}
