import SwiftUI
import AppKit

// Top bar, folder/photo menus and in-app folder-picker target flow. Extracted from
// ContentView.swift as a gradual UI split; behaviour is unchanged.
extension ContentView {
    var topBar: some View {
        ViewThatFits(in: .horizontal) {
            topBarContent(compact: false)
            topBarContent(compact: true)
        }
        .padding(.horizontal, 12)
        .padding(.top, 30)   // clear the traffic lights under hiddenTitleBar
        .padding(.bottom, 10)
        // Double-click-to-fill, drag-to-move and edge snapping are handled by
        // TopBarMonitor at the AppKit event level (SwiftUI gestures proved unreliable).
        .background(bar)
    }

    private func topBarContent(compact: Bool) -> some View {
        HStack(spacing: compact ? 6 : 8) {
            Button(action: {
                withAnimation(.easeOut(duration: 0.15)) { state.showSidebar.toggle() }
            }) {
                Image(systemName: "sidebar.left")
            }
            .buttonStyle(PillButtonStyle(active: state.showSidebar, horizontal: 8))
            .help("显示 / 隐藏左侧目录树")

            Button(action: {
                withAnimation(.easeOut(duration: 0.15)) { state.showFilmstrip.toggle() }
            }) {
                Image(systemName: "rectangle.bottomthird.inset.filled")
            }
            .buttonStyle(PillButtonStyle(active: state.showFilmstrip, horizontal: 8))
            .help("显示 / 隐藏底部照片栏（胶片条）")

            Button(action: chooseSourceFolder) {
                Label("文件夹", systemImage: "folder")
            }
            .buttonStyle(PillButtonStyle())
            .help("选择照片文件夹（⌘O）")

            Button(action: state.openParentFolder) {
                Image(systemName: "arrow.up")
            }
            .buttonStyle(PillButtonStyle(horizontal: 8))
            .disabled(state.parentFolderURL == nil)
            .opacity(state.parentFolderURL == nil ? 0.35 : 1.0)
            .help("打开上级文件夹")

            Button { showFileManager = true } label: {
                Label("文件管理", systemImage: "folder.badge.gearshape")
            }
            .buttonStyle(PillButtonStyle())
            .help("应用内文件管理：新建文件夹、重命名、复制、移动、移入废纸篓")

            folderMenu(compact: compact)
            photoActionMenu()
            Button(action: state.toggleCompare) {
                Label(state.compareEnabled ? "退出对比"
                      : (state.compareSelection.count >= 2
                         ? "对比 \(min(state.compareSelection.count, AppState.maxCompareCount))"
                         : "对比"),
                      systemImage: state.compareEnabled ? "xmark" : "rectangle.split.2x2")
            }
            .buttonStyle(PillButtonStyle(active: state.compareEnabled))
            .disabled(state.files.count < 2)
            .opacity(state.files.count < 2 ? 0.35 : 1.0)
            .help("连拍对比：胶片条 ⇧ 连续选 / ⌘ 单选多张 / ⌘A 全选；对比最多显示 \(AppState.maxCompareCount) 张（安全上限），复制/移动仍作用于全部已选；未多选则从当前起取 4 张")

            if compact {
                Spacer(minLength: 4)
            } else {
                Spacer(minLength: 8)
                if let url = state.currentURL {
                    Text(url.lastPathComponent)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
            }

            Text("\(state.files.isEmpty ? 0 : state.index + 1) / \(state.files.count)")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55))
                .monospacedDigit()
                .fixedSize()

            if !compact {
                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 1, height: 18)
            }

            ZoomControls(viewer: state.viewer, compact: compact)
        }
    }

    private func folderMenu(compact: Bool) -> some View {
        Menu {
            Button("上级文件夹") {
                state.openParentFolder()
            }
            .disabled(state.parentFolderURL == nil)

            if !state.subfolders.isEmpty {
                Section("子文件夹") {
                    ForEach(state.subfolders, id: \.path) { url in
                        Button(url.lastPathComponent) {
                            state.openFolder(url)
                        }
                    }
                }
            }

            if !state.recentFolders.isEmpty {
                Section("最近文件夹") {
                    ForEach(state.recentFolders, id: \.path) { url in
                        Button(url.lastPathComponent) {
                            state.openFolder(url)
                        }
                    }
                }
            }

            Divider()
            Button("在 Finder 中显示当前照片") { state.revealCurrentInFinder() }
            Button("在 Finder 中显示文件夹") { state.revealFolderInFinder() }
        } label: {
            HStack(spacing: 5) {
                Text(state.folderName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .frame(maxWidth: compact ? 88 : 150, alignment: .leading)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help(state.folderURL?.path ?? "")
    }

    private func photoActionMenu() -> some View {
        Menu {
            if state.compareSelection.count >= 2 {
                Section("已选 \(state.compareSelection.count) 张") {
                    Button("复制已选 \(state.compareSelection.count) 张到…") {
                        choosePhotoDestination(move: false, urls: state.compareSelection, label: "已选 \(state.compareSelection.count) 张")
                    }
                    Button("移动已选 \(state.compareSelection.count) 张到…") {
                        choosePhotoDestination(move: true, urls: state.compareSelection, label: "已选 \(state.compareSelection.count) 张")
                    }
                }
            }
            if state.ratingFilter > 0 && !state.files.isEmpty {
                Section("≥\(state.ratingFilter)★ 筛选结果（\(state.files.count) 张）") {
                    Button("复制 ≥\(state.ratingFilter)★ 的 \(state.files.count) 张到…") {
                        choosePhotoDestination(move: false, urls: state.files, label: "≥\(state.ratingFilter)★ 的 \(state.files.count) 张")
                    }
                    Button("移动 ≥\(state.ratingFilter)★ 的 \(state.files.count) 张到…") {
                        choosePhotoDestination(move: true, urls: state.files, label: "≥\(state.ratingFilter)★ 的 \(state.files.count) 张")
                    }
                }
            }
            if let group = state.burstGroup(), group.count >= 2 {
                Section("连拍组（\(group.count) 张，按修改时间相邻）") {
                    Button("保留当前，其余标为拒绝") { state.keepOnlyInBurst() }
                    Button("保留当前，其余移入废纸篓…") { confirmTrashBurstPeers(group) }
                }
            }
            Divider()
            Button("复制当前照片到…") { choosePhotoDestination(move: false) }
            Button("移动当前照片到…") { choosePhotoDestination(move: true) }
            Divider()
            Button("XMP 同步助手…") { showXMPSync = true }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 10, weight: .semibold))
                Text("照片")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.62))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(state.currentURL == nil || state.compareEnabled)
        .opacity(state.compareEnabled ? 0.35 : 1.0)
        .help(state.compareEnabled ? "先退出对比，再复制 / 移动照片" : "复制 / 移动当前照片、已选照片或星级筛选结果（同时处理同名 XMP）")
    }

    func choosePhotoDestination(move: Bool, urls: [URL]? = nil, label: String? = nil) {
        let targets = urls ?? (state.currentURL.map { [$0] } ?? [])
        guard !targets.isEmpty else { return }
        let display = label ?? targets[0].lastPathComponent
        let start = state.folderURL ?? targets[0].deletingLastPathComponent()
        folderPickerRequest = FolderPickerRequest(move: move, urls: targets, label: display, startURL: start)
    }

    func chooseSourceFolder() {
        let start = state.folderURL ?? FileManager.default.homeDirectoryForCurrentUser
        folderPickerRequest = FolderPickerRequest(
            move: false, urls: [], label: "", startURL: start, opening: true
        )
    }

    func finishPickedDestination(_ request: FolderPickerRequest, folder: URL) {
        if request.opening {
            state.openFolder(folder)
            return
        }
        if request.move {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "移动 \(request.urls.count) 项？"
            alert.informativeText = "会将 \(request.label) 及同名 XMP 评分文件移动到“\(folder.path)”。原位置将不再保留。"
            alert.addButton(withTitle: "移动")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        state.transferPhotos(request.urls, to: folder, move: request.move)
    }

    private func confirmTrashBurstPeers(_ group: BurstGroup) {
        guard let current = state.currentURL else { return }
        let peers = group.urls.filter { $0.path != current.path }
        guard !peers.isEmpty else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "保留 \(current.lastPathComponent)，其余 \(peers.count) 张移入废纸篓？"
        alert.informativeText = "将保留当前照片并标记为 Pick；同连拍组其余 \(peers.count) 张照片及同名 XMP 移入系统废纸篓（可恢复）。"
        alert.addButton(withTitle: "移入废纸篓")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task { await state.trashOtherBurstPeers(current) }
    }

}
