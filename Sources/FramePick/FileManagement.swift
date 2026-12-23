import SwiftUI
import AppKit

// MARK: - Shared request for the in-app destination picker

struct FolderPickerRequest: Identifiable {
    let id = UUID()
    let move: Bool
    let urls: [URL]
    let label: String
    let startURL: URL?
    var opening: Bool = false
}

private let fmBackground = Color(red: 0.055, green: 0.062, blue: 0.082)
private let fmPanel = Color(red: 0.078, green: 0.088, blue: 0.112)
private let fmLine = Color.white.opacity(0.08)

// MARK: - In-app folder picker (replaces NSOpenPanel for destinations)

struct FolderPickerView: View {
    let request: FolderPickerRequest
    let onCancel: () -> Void
    let onPick: (URL) -> Void

    @State private var currentURL: URL
    @State private var subfolders: [URL] = []
    @State private var isLoading = false
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var errorText: String?
    @FocusState private var newFolderFocused: Bool

    init(request: FolderPickerRequest, onCancel: @escaping () -> Void, onPick: @escaping (URL) -> Void) {
        self.request = request
        self.onCancel = onCancel
        self.onPick = onPick
        _currentURL = State(initialValue: request.startURL ?? FileManager.default.homeDirectoryForCurrentUser)
    }

    private var quickPlaces: [(String, String, URL)] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var places: [(String, String, URL)] = [
            ("主目录", "house", home),
            ("桌面", "desktopcomputer", home.appendingPathComponent("Desktop")),
            ("下载", "arrow.down.circle", home.appendingPathComponent("Downloads")),
            ("文稿", "doc.text", home.appendingPathComponent("Documents")),
        ]
        let volumes = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        if let list = try? FileManager.default.contentsOfDirectory(at: volumes, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for v in list.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                places.append((v.lastPathComponent, "externaldrive", v))
            }
        }
        return places.filter { FileManager.default.fileExists(atPath: $0.2.path) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: request.opening ? "folder" : (request.move ? "folder.badge.minus" : "folder.badge.plus"))
                    .foregroundStyle(AppTheme.Colors.folderIcon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.opening ? "打开文件夹" : (request.move ? "移动目标文件夹" : "复制目标文件夹"))
                        .font(.system(size: 14, weight: .semibold))
                    Text(request.opening ? "选择要查看的照片文件夹" : "将\(request.move ? "移动" : "复制")：\(request.label)")
                        .font(AppTheme.Fonts.hint)
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                }
                Spacer()
                Button("取消", action: onCancel)
                    .buttonStyle(FrameButtonStyle())
            }
            .padding(16)
            Divider().overlay(fmLine)

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("位置").font(.system(size: 10, weight: .semibold)).tracking(1)
                        .foregroundStyle(.white.opacity(0.4))
                        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 4)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(quickPlaces, id: \.2.path) { place in
                                Button {
                                    errorText = nil
                                    currentURL = place.2
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: place.1).font(.system(size: 11)).frame(width: 16)
                                        Text(place.0).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength: 0)
                                    }
                                    .foregroundStyle(currentURL.path == place.2.path ? AppTheme.Colors.textPrimary : AppTheme.Colors.textSecondary)
                                    .padding(.horizontal, 8).padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5).fill(currentURL.path == place.2.path ? AppTheme.Colors.raised : Color.clear)
                                    )
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(currentURL.path == place.2.path ? AppTheme.Colors.multiBorder.opacity(0.6) : Color.clear, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                }
                .frame(width: 150)
                .background(Color.black.opacity(0.16))
                Rectangle().fill(fmLine).frame(width: 1)

                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Button { currentURL = currentURL.deletingLastPathComponent() } label: {
                            Image(systemName: "arrow.up").font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.borderless)
                        .disabled(currentURL.path == "/")
                        .help("上一级")
                        Text(currentURL.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                            .lineLimit(1).truncationMode(.middle)
                            .help(currentURL.path)
                        Spacer(minLength: 6)
                        Button("新建文件夹") {
                            newFolderName = ""
                            errorText = nil
                            showNewFolder = true
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.Colors.folderIcon)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    Divider().overlay(fmLine)

                    if isLoading {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if subfolders.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "folder").font(.system(size: 24)).foregroundStyle(.white.opacity(0.22))
                            Text("没有子文件夹").font(.system(size: 12)).foregroundStyle(AppTheme.Colors.textSecondary)
                            Text("可以直接选择当前文件夹，或点右上角新建文件夹")
                                .font(AppTheme.Fonts.hint).foregroundStyle(AppTheme.Colors.textSecondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 1) {
                                ForEach(subfolders, id: \.path) { folder in
                                    Button {
                                        errorText = nil
                                        currentURL = folder
                                    } label: {
                                        HStack(spacing: 7) {
                                            Image(systemName: "folder.fill").font(.system(size: 12))
                                                .foregroundStyle(Color(red: 0.39, green: 0.62, blue: 1.0))
                                            Text(folder.lastPathComponent).font(.system(size: 12))
                                                .foregroundStyle(.white.opacity(0.88)).lineLimit(1).truncationMode(.middle)
                                            Spacer(minLength: 4)
                                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                                                .foregroundStyle(.white.opacity(0.28))
                                        }
                                        .padding(.horizontal, 10).padding(.vertical, 7)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 340)

            if let errorText = errorText {
                Text(errorText).font(.system(size: 11)).foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.4))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 6)
            }
            Divider().overlay(fmLine)
            HStack(spacing: 10) {
                Image(systemName: "folder").foregroundStyle(.white.opacity(0.4))
                Text(currentURL.path).font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AppTheme.Colors.textSecondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(FrameButtonStyle())
                Button(request.opening ? "打开这个文件夹" : (request.move ? "移动到这里" : "复制到这里")) { onPick(currentURL) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(FrameButtonStyle(kind: .primary, horizontal: 12))
            }
            .padding(14)
        }
        .frame(width: 700, height: 520)
        .background(fmBackground)
        .preferredColorScheme(.dark)
        .task(id: currentURL.path) {
            isLoading = true
            let url = currentURL
            let subs = await Task.detached(priority: .userInitiated) { AppState.scanFolder(url).folders }.value
            if currentURL == url {
                subfolders = subs
                isLoading = false
            }
        }
        .overlay {
            if showNewFolder {
                promptCard(title: "新建文件夹", placeholder: "文件夹名称", text: $newFolderName,
                           confirmTitle: "新建", focused: $newFolderFocused, onCancel: { showNewFolder = false },
                           onConfirm: {
                               guard let name = AppState.validManagedName(newFolderName) else {
                                   errorText = "名称无效：不能为空，也不能包含 / : 等字符"; return
                               }
                               let dest = currentURL.appendingPathComponent(name, isDirectory: true)
                               do {
                                   try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
                                   showNewFolder = false
                                   // refresh by bouncing current URL
                                   let old = currentURL
                                   currentURL = old.deletingLastPathComponent()
                                   DispatchQueue.main.async { currentURL = old }
                               } catch {
                                   errorText = error.localizedDescription
                                   showNewFolder = false
                               }
                           })
            }
        }
    }

    private func promptCard(title: String, placeholder: String, text: Binding<String>, confirmTitle: String,
                            focused: FocusState<Bool>.Binding,
                            onCancel: @escaping () -> Void, onConfirm: @escaping () -> Void) -> some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.system(size: 14, weight: .semibold))
                TextField(placeholder, text: text)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 300)
                    .focused(focused)
                    .onSubmit { onConfirm() }
                    .task {
                        // The overlay just appeared: make the name field first responder
                        // so the user can type immediately without clicking it first.
                        try? await Task.sleep(nanoseconds: 80_000_000)
                        focused.wrappedValue = true
                    }
                HStack {
                    Spacer()
                    Button("取消", action: onCancel)
                    Button(confirmTitle, action: onConfirm)
                        .buttonStyle(FrameButtonStyle(kind: .primary, horizontal: 12))
                }
            }
            .overlayCard(padding: 18)
        }
    }
}

// MARK: - In-app file manager panel

struct ManagedItem: Identifiable {
    let url: URL
    let isFolder: Bool
    let rating: Int
    var id: String { url.path }
}

struct FileManagerView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var marks: MarksStore
    let onClose: () -> Void

    @State private var workingFolder: URL?
    @State private var items: [ManagedItem] = []
    @State private var selection: Set<URL> = []
    @State private var showDirPicker = false
    @State private var dropTargetRow: URL?
    @State private var pendingDrop: PendingDrop?
    @State private var isLoading = false
    @State private var isWorking = false
    @State private var statusText = ""
    @State private var promptKind: ManagerPromptKind?
    @State private var promptText = ""
    @State private var promptError: String?
    @FocusState private var promptFocused: Bool
    @State private var showTrashConfirm = false
    @State private var showPicker = false
    @State private var pickerMove = false
    @State private var pendingMove: PendingMove?

    enum ManagerPromptKind {
        case createFolder
        case rename(URL)
    }
    struct PendingMove: Identifiable {
        let id = UUID()
        let urls: [URL]
        let folder: URL
    }
    struct PendingDrop: Identifiable {
        let id = UUID()
        let urls: [URL]
        let folder: URL
    }
    private var effectiveFolder: URL? { workingFolder ?? state.folderURL }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                Divider().overlay(fmLine)
                toolbar
                Divider().overlay(fmLine)
                content
                Divider().overlay(fmLine)
                footer
            }
            .background(fmBackground)

            if let kind = promptKind { namePromptOverlay(kind) }
            if let pending = pendingMove { moveConfirmOverlay(pending) }
            if let drop = pendingDrop { dropConfirmOverlay(drop) }
            if showTrashConfirm { trashConfirmOverlay }
        }
        .frame(width: 860, height: 620)
        .preferredColorScheme(.dark)
        .task {
            if workingFolder == nil { workingFolder = state.folderURL }
            reload()
        }
        .onChange(of: state.fileOperationSerial) { _, _ in reload() }
        .onChange(of: state.folderURL) { _, newFolder in
            if !showDirPicker { workingFolder = newFolder }
            selection = []
            reload()
        }
        .onChange(of: state.transferProgress) { _, newValue in
            if newValue == nil { reload() }
        }
        .sheet(isPresented: $showDirPicker) {
            FolderPickerView(
                request: FolderPickerRequest(move: false, urls: [], label: "", startURL: effectiveFolder,
                                             opening: true),
                onCancel: { showDirPicker = false },
                onPick: { folder in
                    showDirPicker = false
                    workingFolder = folder
                    selection = []
                    reload()
                }
            )
        }
        .sheet(isPresented: $showPicker) {
            FolderPickerView(
                request: FolderPickerRequest(move: pickerMove, urls: Array(selection),
                                             label: "已选 \(selection.count) 项", startURL: state.folderURL),
                onCancel: { showPicker = false },
                onPick: { folder in
                    showPicker = false
                    let targets = Array(selection)
                    if pickerMove {
                        pendingMove = PendingMove(urls: targets, folder: folder)
                    } else {
                        runTransfer(targets, to: folder, move: false)
                    }
                }
            )
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.badge.gearshape").font(.system(size: 18))
                .foregroundStyle(AppTheme.Colors.folderIcon)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text("文件管理").font(.system(size: 16, weight: .semibold))
                    if let wf = effectiveFolder, wf.path != state.folderURL?.path {
                        Text("独立目录").font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(AppTheme.Colors.raised))
                            .overlay(Capsule().stroke(AppTheme.Colors.hairline, lineWidth: 1))
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                }
                Text(effectiveFolder?.path ?? "")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AppTheme.Colors.textSecondary).lineLimit(1).truncationMode(.middle)
                    .help(effectiveFolder?.path ?? "")
            }
            Spacer()
            Button {
                if let wf = effectiveFolder { workingFolder = wf.deletingLastPathComponent(); selection = []; reload() }
            } label: { Label("上级", systemImage: "arrow.up") }
                .buttonStyle(FrameButtonStyle())
            Button { showDirPicker = true } label: { Label("切换目录…", systemImage: "folder") }
                .buttonStyle(FrameButtonStyle())
            if isWorking || state.transferProgress != nil { ProgressView().controlSize(.small) }
            Button("关闭", action: onClose)
                .keyboardShortcut(.cancelAction)
                .buttonStyle(FrameButtonStyle())
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            toolbarButton("新建文件夹", "folder.badge.plus") {
                promptText = ""
                promptError = nil
                promptKind = .createFolder
            }
            toolbarButton("重命名", "pencil") {
                guard selection.count == 1, let url = selection.first else { return }
                promptText = url.lastPathComponent
                promptError = nil
                promptKind = .rename(url)
            }
            .disabled(selection.count != 1)
            Divider().frame(height: 18).overlay(fmLine)
            toolbarButton("复制到…", "doc.on.doc") {
                pickerMove = false
                showPicker = true
            }
            .disabled(selection.isEmpty)
            toolbarButton("移动到…", "folder.badge.minus") {
                pickerMove = true
                showPicker = true
            }
            .disabled(selection.isEmpty)
            toolbarButton("废纸篓", "trash", tint: Color(red: 1.0, green: 0.45, blue: 0.40)) {
                showTrashConfirm = true
            }
            .disabled(selection.isEmpty || state.transferProgress != nil)
            toolbarButton("撤销", "arrow.uturn.backward") {
                Task { await state.undoLastFileOperation() }
            }
            .disabled(!state.canUndoFileOp || state.transferProgress != nil)
            Spacer()
            Button(selection.count == items.count && !items.isEmpty ? "取消全选" : "全选") {
                if selection.count == items.count { selection = [] }
                else { selection = Set(items.map { $0.url }) }
            }
            .buttonStyle(.plain).font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.68))
            .disabled(items.isEmpty)
            Text("已选 \(selection.count) / \(items.count)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(AppTheme.Colors.textSecondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }

    private func toolbarButton(_ title: String, _ icon: String, tint: Color = .white.opacity(0.8),
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 11))
                Text(title).font(.system(size: 11))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "folder").font(.system(size: 32)).foregroundStyle(.white.opacity(0.2))
                Text("这个文件夹是空的").font(.system(size: 13)).foregroundStyle(AppTheme.Colors.textSecondary)
                Text("可以新建文件夹，或关闭后切换到有照片的文件夹").font(AppTheme.Fonts.hint).foregroundStyle(AppTheme.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        row(item)
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func row(_ item: ManagedItem) -> some View {
        let selected = selection.contains(item.url)
        let isDropTarget = dropTargetRow?.path == item.url.path && item.isFolder
        return Button {
            if selected { selection.remove(item.url) } else { selection.insert(item.url) }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 12))
                    .foregroundStyle(selected ? AppTheme.Colors.textPrimary : AppTheme.Colors.textSecondary.opacity(0.6))
                Image(systemName: item.isFolder ? "folder.fill" : "photo")
                    .font(.system(size: 12))
                    .foregroundStyle(item.isFolder ? AppTheme.Colors.folderIcon : AppTheme.Colors.textSecondary)
                    .frame(width: 16)
                Text(item.url.lastPathComponent)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? AppTheme.Colors.textPrimary : AppTheme.Colors.textSecondary)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if item.rating > 0 {
                    RatingView(rating: item.rating, variant: .compact)
                }
                Text(item.isFolder ? "文件夹" : item.url.pathExtension.uppercased())
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(AppTheme.Colors.textSecondary.opacity(0.8))
                    .frame(width: 52, alignment: .trailing)
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 4).fill(isDropTarget ? AppTheme.Colors.multiBorder.opacity(0.10) : (selected ? AppTheme.Colors.raised : Color.clear)))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke((selected || isDropTarget) ? AppTheme.Colors.multiBorder.opacity(0.5) : Color.clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .draggable(item.url)
        .dropDestination(for: URL.self) { dropped, _ in
            guard item.isFolder else { return false }
            handleDrop(dropped, onto: item.url)
            return true
        } isTargeted: { targeted in
            if item.isFolder {
                if targeted { dropTargetRow = item.url }
                else if dropTargetRow?.path == item.url.path { dropTargetRow = nil }
            }
        }
        .contextMenu {
            if item.isFolder {
                Button("进入文件夹") { openFolderInManager(item.url) }
                Divider()
            }
            Button("复制到…") { selection = [item.url]; pickerMove = false; showPicker = true }
            Button("移动到…") { selection = [item.url]; pickerMove = true; showPicker = true }
            Button("重命名…") { promptText = item.url.lastPathComponent; promptError = nil; promptKind = .rename(item.url) }
            Button("移入废纸篓…") { selection = [item.url]; showTrashConfirm = true }
        }
        .overlay(alignment: .trailing) {
            if item.isFolder {
                Button { openFolderInManager(item.url) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.35)).frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .help("进入这个文件夹（不影响看图窗口当前文件夹）")
                .padding(.trailing, 58)
            }
        }
    }

    private func openFolderInManager(_ folder: URL) {
        workingFolder = folder
        selection = []
        dropTargetRow = nil
        reload()
    }

    private func handleDrop(_ dropped: [URL], onto folder: URL) {
        let valid = dropped.filter { $0.path != folder.path && FileManager.default.fileExists(atPath: $0.path) }
        guard !valid.isEmpty else { return }
        pendingDrop = PendingDrop(urls: valid, folder: folder)
    }

    private var footer: some View {
        VStack(spacing: 6) {
            if let p = state.transferProgress {
                HStack(spacing: 8) {
                    ProgressView(value: Double(p.done), total: Double(max(1, p.total)))
                        .progressViewStyle(.linear)
                        .accessibilityLabel("传输进度")
                        .accessibilityValue("\(p.title) \(p.done)/\(p.total)")
                    Text("\(p.title)  \(p.done)/\(p.total)")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(.white.opacity(0.82))
                        .lineLimit(1)
                    Button("取消") { state.cancelActiveTransfer() }
                        .buttonStyle(FrameButtonStyle())
                        .buttonStyle(.bordered).controlSize(.small)
                        .help("取消剩余项目；已完成的项不会回滚（移动可用撤销恢复）")
                }
            }
            HStack(spacing: 8) {
                if !statusText.isEmpty {
                    Text(statusText).font(AppTheme.Fonts.hint).foregroundStyle(AppTheme.Colors.textSecondary)
                        .lineLimit(1).truncationMode(.middle)
                } else {
                    Text("点行选择；拖拽到文件夹行可复制/移动；支持单独操作照片或子文件夹；移动/删除会同步处理 XMP 评分文件")
                        .font(AppTheme.Fonts.hint).foregroundStyle(AppTheme.Colors.textSecondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                if state.hasActiveFilter {
                    Text("看图筛选保留中：\(state.filterLabel)").font(AppTheme.Fonts.hint).foregroundStyle(AppTheme.Colors.warning)
                        .lineLimit(1)
                }
                Text(effectiveFolder?.lastPathComponent ?? state.folderName)
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(AppTheme.Colors.textSecondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }

    private func namePromptOverlay(_ kind: ManagerPromptKind) -> some View {
        let isCreate: Bool
        switch kind { case .createFolder: isCreate = true; case .rename: isCreate = false }
        return ZStack {
            Color.black.opacity(0.48).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text(isCreate ? "新建文件夹" : "重命名").font(.system(size: 14, weight: .semibold))
                if !isCreate, case .rename(let url) = kind {
                    Text("当前名称：\(url.lastPathComponent)").font(.system(size: 11)).foregroundStyle(AppTheme.Colors.textSecondary)
                }
                TextField(isCreate ? "文件夹名称" : "新名称", text: $promptText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 320)
                    .focused($promptFocused)
                    .onSubmit { commitPrompt(kind) }
                    .task(id: String(describing: kind)) {
                        try? await Task.sleep(nanoseconds: 80_000_000)
                        promptFocused = true
                    }
                if let promptError = promptError {
                    Text(promptError).font(.system(size: 11)).foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.4))
                }
                HStack {
                    Spacer()
                    Button("取消") { promptKind = nil; promptError = nil }
                        .buttonStyle(FrameButtonStyle())
                    Button(isCreate ? "新建" : "重命名") { commitPrompt(kind) }
                        .buttonStyle(FrameButtonStyle(kind: .primary, horizontal: 12))
                }
            }
            .overlayCard(padding: 18)
        }
    }

    private func commitPrompt(_ kind: ManagerPromptKind) {
        guard let name = AppState.validManagedName(promptText) else {
            promptError = "名称无效：不能为空，也不能包含 / : 等字符"
            return
        }
        let text = promptText
        Task {
            isWorking = true
            promptKind = nil
            promptError = nil
            var error: String?
            switch kind {
            case .createFolder:
                guard let folder = effectiveFolder else { isWorking = false; return }
                error = await state.createManagedFolder(named: name, in: folder)
            case .rename(let url):
                error = await state.renameManagedItem(url, to: name)
            }
            isWorking = false
            if let error = error {
                statusText = error
                promptError = error
                promptKind = kind
                promptText = text
            } else {
                statusText = "已完成"
                reload()
            }
        }
    }

    private func moveConfirmOverlay(_ pending: PendingMove) -> some View {
        ZStack {
            Color.black.opacity(0.48).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text("移动 \(pending.urls.count) 项？").font(.system(size: 14, weight: .semibold))
                Text("将移动到“\(pending.folder.path)”。原位置不再保留，同名 XMP 评分文件会一起移动。")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true).frame(width: 360, alignment: .leading)
                HStack {
                    Spacer()
                    Button("取消") { pendingMove = nil }
                        .buttonStyle(FrameButtonStyle())
                    Button("移动") {
                        let urls = pending.urls
                        let folder = pending.folder
                        pendingMove = nil
                        runTransfer(urls, to: folder, move: true)
                    }
                    .buttonStyle(FrameButtonStyle(kind: .primary, horizontal: 12))
                }
            }
            .overlayCard(padding: 18)
        }
    }

    private var trashConfirmOverlay: some View {
        ZStack {
            Color.black.opacity(0.48).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text("将 \(selection.count) 项移入废纸篓？").font(.system(size: 14, weight: .semibold))
                Text("不会永久删除，可以从系统废纸篓恢复。照片对应的同名 XMP 评分文件会一起移入废纸篓。")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true).frame(width: 360, alignment: .leading)
                HStack {
                    Spacer()
                    Button("取消") { showTrashConfirm = false }
                        .buttonStyle(FrameButtonStyle())
                    Button("移入废纸篓") {
                        showTrashConfirm = false
                        let targets = Array(selection)
                        Task {
                            isWorking = true
                            let result = await state.trashManagedItems(targets)
                            isWorking = false
                            selection = []
                            statusText = "已移入废纸篓 \(result.removed.count) 项" + (result.failed > 0 ? "，\(result.failed) 项失败" : "")
                            reload()
                        }
                    }
                    .buttonStyle(FrameButtonStyle(kind: .primary, horizontal: 12))
                    .tint(Color(red: 0.78, green: 0.25, blue: 0.22))
                }
            }
            .overlayCard(padding: 18)
        }
    }

    private func runTransfer(_ urls: [URL], to folder: URL, move: Bool) {
        statusText = "\(move ? "移动" : "复制") \(urls.count) 项 → \(folder.lastPathComponent)（后台进行，可在底部取消）"
        state.transferPhotos(urls, to: folder, move: move)
    }

    private func dropConfirmOverlay(_ drop: PendingDrop) -> some View {
        ZStack {
            Color.black.opacity(0.48).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text("将 \(drop.urls.count) 项放到“\(drop.folder.lastPathComponent)”").font(.system(size: 14, weight: .semibold))
                Text("请选择对拖入项目的操作。移动前会再次确认；复制不会改动原文件；同名将自动加 -1/-2 后缀，XMP 一起处理。")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true).frame(width: 360, alignment: .leading)
                HStack {
                    Button("取消") { pendingDrop = nil }
                        .buttonStyle(FrameButtonStyle())
                    Spacer()
                    Button("复制到这里") {
                        let urls = drop.urls, folder = drop.folder
                        pendingDrop = nil
                        runTransfer(urls, to: folder, move: false)
                    }
                    Button("移动到…") {
                        let urls = drop.urls, folder = drop.folder
                        pendingDrop = nil
                        pendingMove = PendingMove(urls: urls, folder: folder)
                    }
                    .buttonStyle(FrameButtonStyle(kind: .primary, horizontal: 12))
                }
            }
            .overlayCard(padding: 18)
        }
    }

    private func reload() {
        guard let folder = effectiveFolder else { items = []; selection = []; return }
        isLoading = items.isEmpty
        let ratings = marks.ratings
        Task {
            let scan = await Task.detached(priority: .userInitiated) { AppState.scanFolder(folder) }.value
            var newItems: [ManagedItem] = []
            newItems.append(contentsOf: scan.folders.map { ManagedItem(url: $0, isFolder: true, rating: 0) })
            newItems.append(contentsOf: scan.files.map { ManagedItem(url: $0, isFolder: false, rating: ratings[$0.path] ?? 0) })
            items = newItems
            let valid = Set(newItems.map { $0.url })
            selection = selection.intersection(valid)
            isLoading = false
        }
    }
}
