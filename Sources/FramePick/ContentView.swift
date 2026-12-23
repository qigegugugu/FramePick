import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var viewer: ViewerController
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var marks: MarksStore
    @State private var dropTargeted = false
    @State var showFileManager = false
    @State var showXMPSync = false
    @State private var showColorInfo = false
    @State private var focusHovered = false
    @State private var focusPulse = false
    @State var folderPickerRequest: FolderPickerRequest?

    private let background = Color(red: 0.039, green: 0.043, blue: 0.055)
    let bar = Color(red: 0.070, green: 0.078, blue: 0.100)
    private let sidebarBackground = Color(red: 0.055, green: 0.062, blue: 0.082)

    var body: some View {
        ZStack {
            background.ignoresSafeArea()

            if state.folderURL == nil {
                emptyState
            } else {
                mainLayout
            }

            if dropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(AppTheme.Colors.textPrimary.opacity(0.65), lineWidth: 3)
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .frame(minWidth: 720, minHeight: 460)
        .preferredColorScheme(.dark)
        .onChange(of: state.openSourcePickerRequest) { _, _ in
            chooseSourceFolder()
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            state.open(url)
            return true
        } isTargeted: { targeted in
            dropTargeted = targeted
        }
        .task {
            state.bootstrap()
#if DEBUG || FRAMEPICK_INTERNAL_TESTING
            if let toast = TestHooks.env(.testToast), !toast.isEmpty {
                try? await Task.sleep(nanoseconds: 900_000_000)
                state.setTransferNotice(toast == "error"
                    ? "文件操作失败：测试提示（可手动关闭）"
                    : "已复制 2 张照片（测试提示）")
            }
#endif
            if TestHooks.env(.showFileManager) == "1" {
                try? await Task.sleep(nanoseconds: 500_000_000)
                showFileManager = true
            }
            if TestHooks.env(.showFolderPicker) == "1" {
                try? await Task.sleep(nanoseconds: 700_000_000)
                guard let folder = state.folderURL else { return }
                folderPickerRequest = FolderPickerRequest(
                    move: false,
                    urls: state.files.isEmpty ? [folder] : Array(state.files.prefix(2)),
                    label: "\(min(state.files.count, 2)) 张照片",
                    startURL: folder
                )
            }
            if TestHooks.env(.showXmpSync) == "1" {
                try? await Task.sleep(nanoseconds: 700_000_000)
                showXMPSync = true
            }
        }
        .sheet(isPresented: $showXMPSync) {
            XMPSyncView(onClose: { showXMPSync = false })
                .environmentObject(state)
                .environmentObject(viewer)
        }
        .sheet(isPresented: $showFileManager) {
            FileManagerView(onClose: { showFileManager = false })
                .environmentObject(state)
                .environmentObject(viewer)
        }
        .sheet(isPresented: $state.showBurstReview) {
            BurstReviewView(onClose: { state.showBurstReview = false })
                .environmentObject(state)
        }
        .sheet(isPresented: $state.showShortcuts) {
            ShortcutsView(onClose: { state.showShortcuts = false })
        }
        .sheet(item: $folderPickerRequest) { request in
            FolderPickerView(
                request: request,
                onCancel: { folderPickerRequest = nil },
                onPick: { folder in
                    folderPickerRequest = nil
                    finishPickedDestination(request, folder: folder)
                }
            )
        }
    }

    // MARK: - Main layout

    private var mainLayout: some View {
        VStack(spacing: 0) {
            topBar
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            HStack(spacing: 0) {
                if settings.showSidebar {
                    folderSidebar
                        .frame(width: 232)
                        .frame(maxHeight: .infinity)
                    Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1)
                }
                ZStack {
                    PhotoCanvasView(
                        image: state.currentImage,
                        fitImage: state.currentFitImage,
                        gpuImage: state.currentGPUImage,
                        gpuFitImage: state.currentGPUFitImage,
                        clipMode: state.clipMode,
                        focusMode: settings.focusPeakingMode,
                        pixelSize: state.imagePixelSize,
                        selectionID: state.selectionID,
                        resetToken: state.resetToken,
                        focusPoint: state.focusPoint,
                        followFocus: state.followFocusWhenZoomed,
                        compareActive: state.compareEnabled,
                        controller: state.viewer,
                        onStep: { delta, isRepeat in state.step(delta, isRepeat: isRepeat) },
                        onRate: { state.setRating($0) },
                        onMarkKey: { state.handleMarkKey($0) },
                        onEscape: {
                            if state.compareEnabled { state.closeCompare(); return true }
                            return false
                        },
                        onExposure: { state.adjustExposure($0) },
                        onContrast: { state.adjustContrast($0) },
                        onToggleEXIF: { settings.showExif.toggle() },
                        onToggleHistogram: { settings.showHistogram.toggle() },
                        onToggleFocus: { toggleFocusOverlay() },
                        onToggleSidebar: { settings.showSidebar.toggle() },
                        onToggleFilmstrip: { settings.showFilmstrip.toggle() },
                        onToggleUSM: { state.toggleUSM() },
                        onToggleCompare: { state.toggleCompare() }
                    )
                    .onHover { focusHovered = $0 }
                    .accessibilityLabel("照片画布：左右方向键上一张/下一张，+/- 缩放")
                    // Never cover a frame that is still visible while the next one
                    // decodes; only the very first load of a folder may show the badge.
                    if state.showLoadingBadge {
                        loadingBadge
                    } else if state.files.isEmpty && !state.message.isEmpty {
                        VStack(spacing: 10) {
                            Text(state.message)
                                .font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.68))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 560)
                            if state.hasActiveFilter {
                                Button("清除全部筛选") { state.clearAllFilters() }
                                    .buttonStyle(FrameButtonStyle(kind: .primary, horizontal: 12))
                                    .help("回到全部照片；不会修改或删除文件")
                            }
                        }
                    } else if state.currentImage == nil && !state.message.isEmpty {
                        Text(state.message)
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    if settings.showExif && !state.files.isEmpty && !state.compareEnabled {
                        exifOverlay
                    }
                    if settings.showHistogram && !state.files.isEmpty && !state.compareEnabled, let hist = state.histogram {
                        histogramOverlay(hist)
                    }
                    if state.focusOverlayVisible && !state.files.isEmpty && !state.compareEnabled,
                       let fp = state.focusPoint {
                        focusPointOverlay(fp)
                    }
                    if state.compareEnabled {
                        CompareOverlay()
                    }
                    if let notice = state.transferNotice {
                        GeometryReader { geo in
                            let overlays = !state.compareEnabled
                            let left: CGFloat = overlays && settings.showExif ? 344 : 0
                            let right: CGFloat = overlays && settings.showHistogram ? 228 : 0
                            let gap = max(0, geo.size.width - left - right - 32)
                            let narrow = gap < 320
                            FrameToast(message: notice,
                                       kind: state.transferNoticeIsError ? .error : .info,
                                       onClose: { state.dismissTransferNotice() })
                                .frame(maxWidth: narrow ? min(480, max(240, geo.size.width - 32)) : min(480, gap))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                .padding(.top, narrow ? 132 : 10)
                                .padding(.leading, narrow ? 16 : left + 16)
                                .padding(.trailing, narrow ? 16 : right + 16)
                        }
                        .allowsHitTesting(true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(background)
            }
            .frame(maxHeight: .infinity)
            if settings.showFilmstrip && state.files.count > 1 && TestHooks.env(.noFilm) != "1" {
                filmstrip
            }
            bottomBar
        }
    }

    private var folderSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "folder").font(.system(size: 10, weight: .semibold))
                Text("目录").font(.system(size: 11, weight: .semibold)).tracking(1)
                Spacer()
                if let root = state.treeRoot {
                    Text(root.lastPathComponent)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.3))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(root.path)
                }
            }
            .foregroundStyle(.white.opacity(0.5))
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(state.folderRows) { row in
                            FolderRowView(
                                row: row,
                                isCurrent: row.url.path == state.folderURL?.path,
                                onSelect: { state.openFolder(row.url) },
                                onToggle: { state.toggleFolder(row.url) }
                            )
                            .id(row.id)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 8)
                }
                .onChange(of: state.folderURL) { _, _ in
                    if let current = state.folderURL {
                        // Immediate scroll: repeated animated scrollTo while rapidly
                        // clicking folders made the sidebar stutter even though the
                        // main photo had already switched.
                        proxy.scrollTo(current.path, anchor: .center)
                    }
                }
                .onAppear {
                    if let current = state.folderURL {
                        proxy.scrollTo(current.path, anchor: .center)
                    }
                }
            }

            Text("点文件夹直接查看；三角展开子目录")
                .font(AppTheme.Fonts.hint)
                .foregroundStyle(AppTheme.Colors.textSecondary.opacity(0.72))
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .fixedSize(horizontal: false, vertical: true)
        }
        .background(sidebarBackground)
    }

    // MARK: - Filmstrip

    private var filmstrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(state.files.indices, id: \.self) { offset in
                        let url = state.files[offset]
                        FilmstripThumbnail(
                            url: url,
                            index: offset + 1,
                            rating: marks.rating(for: url),
                            flag: marks.flag(for: url),
                            color: marks.colorLabel(for: url),
                            isCurrent: offset == state.index,
                            isSelected: state.compareSelection.contains { $0.path == url.path },
                            compareActive: state.compareEnabled,
                            load: { await state.thumbnail(for: $0) },
                            onTap: { state.filmstripSelect(index: offset, modifiers: NSEvent.modifierFlags) }
                        )
                        .id(offset)
                        .contextMenu {
                            let targets = state.actionTargets(for: url)
                            let targetLabel = targets.count > 1 ? "已选 \(targets.count) 张" : url.lastPathComponent
                            Menu {
                                Button("发送原文件（\(targets.count) 张）") {
                                    state.sendToPureRaw(targets, copy: false)
                                }
                                Button("发送副本（原片不动）") {
                                    state.sendToPureRaw(targets, copy: true)
                                }
                            } label: {
                                Label("发送到 DxO PureRAW", systemImage: "arrow.up.right.square")
                            }
                            Divider()
                            if targets.count > 1 {
                                Button {
                                    choosePhotoDestination(move: false, urls: targets, label: targetLabel)
                                } label: {
                                    Label("复制 \(targets.count) 张到…", systemImage: "doc.on.doc")
                                }
                                Button {
                                    choosePhotoDestination(move: true, urls: targets, label: targetLabel)
                                } label: {
                                    Label("移动 \(targets.count) 张到…", systemImage: "folder")
                                }
                            } else {
                                Button {
                                    choosePhotoDestination(move: false, urls: [url], label: targetLabel)
                                } label: {
                                    Label("复制到…", systemImage: "doc.on.doc")
                                }
                                Button {
                                    choosePhotoDestination(move: true, urls: [url], label: targetLabel)
                                } label: {
                                    Label("移动到…", systemImage: "folder")
                                }
                            }
                            Divider()
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            } label: {
                                Label("在 Finder 中显示", systemImage: "magnifyingglass")
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .frame(height: 84)
            .background(bar)
            .onChange(of: state.index) { _, newIndex in
                proxy.scrollTo(newIndex, anchor: .center)
            }
            .onAppear {
                proxy.scrollTo(state.index, anchor: .center)
            }
        }
        .overlay(
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1),
            alignment: .top
        )
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 10) {
            StarRatingView(rating: marks.rating(for: state.currentURL)) { newValue in
                state.setRating(newValue)
            }
            .disabled(state.currentURL == nil)
            .opacity(state.currentURL == nil ? 0.35 : 1.0)

            Menu {
                Button("全部照片（清除筛选）") { state.clearAllFilters() }
                Divider()
                Section("星级") {
                    Button("不限星级") { state.setRatingFilter(0) }
                    ForEach(1...5, id: \.self) { n in
                        Button("≥ \(String(repeating: "★", count: n))") { state.setRatingFilter(n) }
                    }
                }
                Section("旗标") {
                    ForEach(FlagFilter.allCases, id: \.rawValue) { f in
                        Button(f.title) { state.setFlagFilter(f) }
                    }
                }
                Section("颜色标签") {
                    Button("不限颜色") { state.setColorFilter(.all) }
                    Button("无颜色") { state.setColorFilter(.none) }
                    ForEach(ColorLabel.allCases, id: \.rawValue) { c in
                        Button("\(c.chineseName)色（\(c.rawValue)）") { state.setColorFilter(.label(c)) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 10, weight: .semibold))
                    Text(state.filterLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .foregroundStyle(state.hasActiveFilter
                                 ? Color(red: 1.0, green: 0.78, blue: 0.30)
                                 : Color.white.opacity(0.42))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(state.hasActiveFilter ? Color.white.opacity(0.08) : Color.clear)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(state.files.isEmpty && !state.hasActiveFilter)
            .help("按星级、保留/拒绝旗标、颜色标签组合筛选；不删除或修改任何文件")

            // Pick / reject / colour label controls
            Menu {
                Button("保留（P）") { state.setFlag(.pick) }
                Button("拒绝（X）") { state.setFlag(.reject) }
                Button("清除旗标（U）") { state.clearFlag() }
                Divider()
                ForEach(ColorLabel.allCases, id: \.rawValue) { c in
                    Button("\(c.chineseName)色标签") { state.setColorLabel(c) }
                }
                Button("清除颜色标签") { state.setColorLabel(nil) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: marks.flag(for: state.currentURL) == .pick ? "flag.fill" : (marks.flag(for: state.currentURL) == .reject ? "flag.slash.fill" : "flag"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(marks.flag(for: state.currentURL) == .pick ? Color(red: 0.38, green: 0.92, blue: 0.55) : (marks.flag(for: state.currentURL) == .reject ? Color(red: 1.0, green: 0.42, blue: 0.36) : Color.white.opacity(0.45)))
                    if let c = marks.colorLabel(for: state.currentURL) {
                        Circle().fill(colorLabelColor(c)).frame(width: 8, height: 8)
                    }
                }
                .padding(.horizontal, 5).padding(.vertical, 3)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(state.currentURL == nil)
            .help("旗标与颜色标签：P 保留 / X 拒绝 / U 清除；R 红、Y 黄、G 绿、B 蓝、V 紫（再按一次取消）；写入 XMP sidecar")

            if state.hasActiveFilter {
                Text("筛选 \(state.files.count)/\(state.allFileCount)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.40))
                    .fixedSize()
            }

            Text(state.statusText.isEmpty ? "—" : state.statusText)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.55))
                .monospacedDigit()

            Spacer()

            HStack(spacing: 0) {
                Button(action: { state.adjustExposure(-0.33) }) {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(FrameButtonStyle(kind: .icon))
                .disabled(settings.exposureEV <= -3.0)
                .foregroundStyle(.white.opacity(settings.exposureEV <= -3.0 ? 0.2 : 0.72))
                .help("EV −0.33（仅显示；不改写照片）")
                .accessibilityLabel("EV −0.33")
                Button(action: { state.resetExposure() }) {
                    Text(String(format: "EV %+.2f", settings.exposureEV))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(settings.exposureEV == 0 ? AppTheme.Colors.textSecondary.opacity(0.55) : AppTheme.Colors.textPrimary.opacity(0.9))
                        .monospacedDigit()
                        .frame(width: 62, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("点击恢复 0 EV；曝光仅影响预览，不改写照片")
                .accessibilityLabel("曝光 EV")
                .accessibilityValue(String(format: "EV %+.2f", settings.exposureEV))
                Button(action: { state.adjustExposure(0.33) }) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(FrameButtonStyle(kind: .icon))
                .disabled(settings.exposureEV >= 3.0)
                .foregroundStyle(.white.opacity(settings.exposureEV >= 3.0 ? 0.2 : 0.72))
                .help("EV +0.33（仅显示；不改写照片）")
                .accessibilityLabel("EV +0.33")
            }

            HStack(spacing: 0) {
                Button(action: { state.adjustContrast(-1) }) {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(FrameButtonStyle(kind: .icon))
                .disabled(settings.contrastGrade <= -5)
                .foregroundStyle(.white.opacity(settings.contrastGrade <= -5 ? 0.2 : 0.72))
                .help("降低对比度（−1 档，仅显示）")
                .accessibilityLabel("对比度 −1")
                Button(action: { state.resetContrast() }) {
                    Text("对比 \(settings.contrastGrade >= 0 ? "+" : "")\(settings.contrastGrade)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(settings.contrastGrade == 0 ? AppTheme.Colors.textSecondary.opacity(0.55) : AppTheme.Colors.textPrimary.opacity(0.9))
                        .monospacedDigit()
                        .frame(width: 52, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("FRV 风格对比度档位 -5…+5；点击恢复 0")
                .accessibilityLabel("对比度")
                .accessibilityValue("对比 \(settings.contrastGrade)")
                Button(action: { state.adjustContrast(1) }) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(FrameButtonStyle(kind: .icon))
                .disabled(settings.contrastGrade >= 5)
                .foregroundStyle(.white.opacity(settings.contrastGrade >= 5 ? 0.2 : 0.72))
                .help("提高对比度（+1 档，仅显示）")
                .accessibilityLabel("对比度 +1")
            }

            Button(action: state.toggleUSM) {
                Text("USM")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(settings.usmEnabled ? Color.white.opacity(0.72) : Color.white.opacity(0.32))
            }
            .buttonStyle(.plain)
            .help("屏幕锐化（USM）开关；只在显示层生效")
            .accessibilityLabel(L10n.t("USM"))

            Button(action: state.cycleFocusPeaking) {
                Text("峰值")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(focusPeakColor)
            }
            .buttonStyle(.plain)
            .help("对焦峰值：关 → 高对比边缘（绿 E）→ 细微细节（红 D）→ 两者")
            .accessibilityLabel(L10n.t("对焦峰值"))

            Button(action: { state.highlightClipping.toggle() }) {
                Text("高光")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(state.highlightClipping
                                     ? Color(red: 1.0, green: 0.42, blue: 0.30)
                                     : Color.white.opacity(0.36))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("高光溢出提示")
            .help("高光溢出提示：显示为红色" + (state.histogram.map { h in h.highClippedChannels.isEmpty ? "；当前无明显高光剪切" : "；当前通道：\(h.highClippedChannels.joined(separator: "/"))" } ?? ""))

            Button(action: { state.shadowClipping.toggle() }) {
                Text("暗部")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(state.shadowClipping
                                     ? Color(red: 0.42, green: 0.66, blue: 1.0)
                                     : Color.white.opacity(0.36))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("暗部溢出提示")
            .help("暗部溢出提示：显示为蓝色" + (state.histogram.map { h in h.lowClippedChannels.isEmpty ? "；当前无明显暗部剪切" : "；当前通道：\(h.lowClippedChannels.joined(separator: "/"))" } ?? ""))

            Button(action: { settings.showExif.toggle() }) {
                Text("EXIF")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(settings.showExif ? Color.white.opacity(0.72) : Color.white.opacity(0.35))
            .help("显示 / 隐藏 EXIF 信息")
            .accessibilityLabel(L10n.t("EXIF 信息"))

            Button(action: { settings.showHistogram.toggle() }) {
                Text("直方图")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(settings.showHistogram ? Color.white.opacity(0.72) : Color.white.opacity(0.35))
            .help("显示 / 隐藏 RGB 直方图。数据来源：\(state.isRawApplied ? "RAW 分析视图" : "相机 JPEG / 预览")；sRGB 8-bit 显示统计，不管理 ICC/广色域或 HDR")
            .accessibilityLabel(L10n.t("RGB 直方图"))

            Button(action: { showColorInfo.toggle() }) {
                Image(systemName: "info.circle")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .foregroundStyle(showColorInfo ? AppTheme.Colors.textPrimary : AppTheme.Colors.textSecondary.opacity(0.72))
            .help("色彩与数据可信说明：数据来源、R/G/B 逐通道剪切、ICC/广色域策略")
            .popover(isPresented: $showColorInfo, arrowEdge: .top) {
                ColorPolicyView(isRaw: state.isRawApplied, histogram: state.histogram)
            }

            Button(action: { settings.showFocusPoint.toggle() }) {
                Text(state.focusApproxHiddenBySetting ? "焦点≈已隐藏" : (state.focusIsApproxGrid ? "焦点≈" : "焦点"))
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(settings.showFocusPoint ? AppTheme.Colors.textPrimary.opacity(0.86) : AppTheme.Colors.textSecondary.opacity(0.45))
            .accessibilityLabel(state.focusPoint == nil ? "相机对焦点：无数据" : "相机对焦点")
            .accessibilityValue(state.focusIsApproxGrid ? "近似网格" : (settings.showFocusPoint ? "显示" : "隐藏"))
            .help(state.focusPoint == nil ? "相机对焦点：这张没有可用的 AF 位置元数据" : (state.focusIsApproxGrid ? (state.focusApproxHiddenBySetting ? "已按配置隐藏近似对焦网格；可在「配置」菜单重新开启，真实 X/Y 对焦点不受影响" : "近似网格：按 Nikon AFPointsUsed 点名/机型网格估算，尚未用实拍样片校准；仅作参考；可在「配置」菜单关闭") : "显示 / 隐藏相机记录的对焦点位置（\(state.focusPoint?.areaMode ?? "") \(state.focusPoint?.mode ?? "")）"))

            Button(action: state.revealCurrentInFinder) {
                Text("在 Finder 中显示")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(AppTheme.Colors.textSecondary.opacity(0.80))
            .help("在 Finder 中定位当前照片")

            Text("←→ 连播 · Z 适应/100% · 0–5★ · ⌘A 全选")
                .font(AppTheme.Fonts.hint)
                .foregroundStyle(AppTheme.Colors.textSecondary.opacity(0.75))
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(height: 32)
        .background(bar)
    }

    private var loadingBadge: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(state.files.isEmpty ? "正在读取文件夹…" : "读取中…")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Capsule().fill(Color.black.opacity(0.55)))
    }

    private var focusPeakColor: Color {
        switch settings.focusPeakingMode {
        case 1: return Color(red: 0.45, green: 1.0, blue: 0.55)
        case 2: return Color(red: 1.0, green: 0.42, blue: 0.35)
        case 3: return Color(red: 1.0, green: 0.85, blue: 0.35)
        default: return Color.white.opacity(0.36)
        }
    }

    private func colorLabelColor(_ c: ColorLabel) -> Color {
        switch c {
        case .red: return Color(red: 1.0, green: 0.32, blue: 0.30)
        case .yellow: return Color(red: 1.0, green: 0.82, blue: 0.28)
        case .green: return Color(red: 0.35, green: 0.88, blue: 0.48)
        case .blue: return Color(red: 0.34, green: 0.62, blue: 1.0)
        case .purple: return Color(red: 0.74, green: 0.48, blue: 1.0)
        }
    }

    private var exifPanel: some View {
        Group {
            if let exif = state.exif {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(state.currentURL?.lastPathComponent ?? "")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.90))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(state.currentURL?.lastPathComponent ?? "")
                        let w = Int(state.imagePixelSize.width)
                        let h = Int(state.imagePixelSize.height)
                        if w > 0 && h > 0 {
                            Text("\(w)×\(h) · \(exif.fileType)")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(AppTheme.Colors.textSecondary.opacity(0.88))
                                .monospacedDigit()
                        }
                    }
                    Rectangle()
                        .fill(Color.white.opacity(0.09))
                        .frame(height: 1)
                    compactExifRow("相机", exif.camera)
                    compactExifRow("镜头", exif.lens)
                    compactExifRow("参数", exif.settingsLine)
                    compactExifRow("时间", exif.dateTime)
                }
            } else if state.currentURL != nil {
                Text("读取 EXIF…")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .overlayCard()
    }

    /// Lightroom-style Loupe Info: the metadata card is anchored to the top-left of
    /// the *displayed photo*, not the whole canvas — in fit mode it sits inside the
    /// photo bounds and never over the letterboxed black bars. In manual zoom the
    /// photo fills the viewport (top-left is clipped), so it anchors to the viewport.
    private var exifOverlay: some View {
        // Observed via @EnvironmentObject so window resizes (which only change the
        // NSView's layout, not AppState) re-anchor the card immediately.
        let rect = viewer.fitImageRect
        let hasRect = rect.width > 1 && rect.height > 1
        let anchorX = hasRect ? rect.minX + 12 : 12
        let anchorY = hasRect ? rect.minY + 12 : 12
        let available = hasRect ? max(210, rect.width - 24) : 320
        let cardWidth = min(320, available)
        return exifPanel
            .frame(maxWidth: cardWidth, alignment: .leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .offset(x: anchorX, y: anchorY)
            .allowsHitTesting(false)
    }

    private func histogramOverlay(_ hist: HistogramData) -> some View {
        GeometryReader { geo in
            let fit = viewer.isFit
            let rect = viewer.fitImageRect
            let hasRect = fit && rect.width > 1 && rect.height > 1
            let rightInset = hasRect ? max(12, geo.size.width - rect.maxX + 12) : 12
            let topInset = hasRect ? max(rect.minY, 0) + 12 : 12
            let narrowPortrait = hasRect && rect.width < 560
            let y = narrowPortrait ? max(topInset + 10, rect.minY + rect.height - 54) : topInset + 54
            HistogramCard(data: hist, source: state.isRawApplied ? "RAW" : "预览")
                .frame(width: 200, height: 108)
                .position(x: geo.size.width - rightInset - 100, y: y)
        }
        .allowsHitTesting(false)
    }

    /// Camera AF point/frame recorded in the RAW, mapped onto the currently displayed
    /// upright photo (follows fit/zoom/pan via ViewerController.fullImageRect).
    private func toggleFocusOverlay() {
        settings.showFocusPoint.toggle()
        guard settings.showFocusPoint else { return }
        focusPulse = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            focusPulse = false
        }
    }

    private func focusPointOverlay(_ fp: FocusPoint) -> some View {
        GeometryReader { geo in
            let rect = viewer.fullImageRect
            if let layout = FocusOverlayLayout.frame(for: fp, in: rect) {
                let cx = layout.center.x, cy = layout.center.y
                let w = layout.size.width, h = layout.size.height
                let emphasized = focusHovered || focusPulse
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(AppTheme.Colors.focusFrameUnder.opacity(0.92), lineWidth: 3)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(AppTheme.Colors.focusFrame, lineWidth: 1.5)
                    // small center tick so tiny eye-AF boxes remain visible
                    Rectangle().fill(AppTheme.Colors.focusFrame).frame(width: 1.2, height: 9)
                    Rectangle().fill(AppTheme.Colors.focusFrame).frame(width: 9, height: 1.2)
                    Circle().fill(AppTheme.Colors.focusFrameUnder.opacity(0.9)).frame(width: 3.6, height: 3.6)
                }
                .frame(width: w, height: h)
                .position(x: cx, y: cy)
                .opacity(emphasized ? 1.0 : 0.75)
                .animation(.easeOut(duration: 0.12), value: emphasized)
                .allowsHitTesting(false)
                if fp.isApproximateGrid {
                    HStack(spacing: 3) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 8, weight: .semibold))
                        Text("近似网格 · 未实拍校准")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                    .padding(.horizontal, 6).padding(.vertical, 2.5)
                    .background(Capsule().fill(AppTheme.Colors.raised.opacity(0.94)))
                    .overlay(Capsule().stroke(AppTheme.Colors.hairline, lineWidth: 1))
                    .position(x: cx, y: max(10, cy - h / 2 - 12))
                    .allowsHitTesting(false)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
    }

    private func compactExifRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(AppTheme.Fonts.hint)
                .foregroundStyle(AppTheme.Colors.textSecondary.opacity(0.78))
                .frame(width: 28, alignment: .leading)
            if !value.isEmpty {
                Text(value)
                    .font(AppTheme.Fonts.secondary)
                    .foregroundStyle(AppTheme.Colors.textPrimary.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(value)
            }
        }
    }

    // MARK: - Empty state (no folder selected yet)

    private var emptyState: some View {
        VStack(spacing: 0) {
            Spacer()

            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 116, height: 116)
                .padding(.bottom, 12)

            Text("帧择")
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .tracking(8)
                .foregroundStyle(.white)

            Text("为摄影人做的快速选图工具")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .padding(.top, 10)

            Text("Sony · Canon · Nikon · Fujifilm · OM System · DNG… · GPU RAW · 极速切图")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.36))
                .padding(.top, 6)

            Button(action: chooseSourceFolder) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.badge.plus")
                    Text("选择照片文件夹")
                }
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 24)
                .padding(.vertical, 11)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(red: 0.19, green: 0.43, blue: 0.93))
            )
            .padding(.top, 34)

            Text("也可以把文件夹直接拖进窗口")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.3))
                .padding(.top, 14)

            if !state.recentFolders.isEmpty {
                VStack(spacing: 6) {
                    Text("最近打开")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(2)
                        .foregroundStyle(.white.opacity(0.28))
                        .padding(.bottom, 4)
                    ForEach(state.recentFolders.prefix(5), id: \.path) { url in
                        Button(action: { state.openFolder(url) }) {
                            HStack(spacing: 6) {
                                Image(systemName: "folder")
                                Text(url.lastPathComponent)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.045))
                            )
                        }
                        .buttonStyle(.plain)
                        .help(url.path)
                    }
                }
                .padding(.top, 24)
            }

            if !state.message.isEmpty {
                Text(state.message)
                    .font(.system(size: 12))
                    .foregroundStyle(.orange.opacity(0.85))
                    .padding(.top, 16)
            }

            Spacer()

            Text("v1.0.3 (67) · \(AppState.librawVersion)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.white.opacity(0.22))
                .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Zoom controls

struct ZoomControls: View {
    @ObservedObject var viewer: ViewerController
    var compact: Bool = false

    var body: some View {
        ZoomSegmentedControl(
            percentText: viewer.zoomLabel,
            isFit: viewer.isFit,
            isActual: viewer.isActual,
            onZoomOut: viewer.zoomOut,
            onZoomIn: viewer.zoomIn,
            onFit: viewer.fit,
            onActual: viewer.actual,
            compact: compact
        )
    }
}

// MARK: - Star rating

struct StarRatingView: View {
    let rating: Int
    let onSet: (Int) -> Void

    var body: some View {
        RatingView(rating: rating, variant: .footer, onSet: onSet,
                   starSize: 12, hitSize: CGSize(width: 17, height: 20))
    }
}

// MARK: - Folder tree row

struct FolderRowView: View {
    let row: FolderRow
    let isCurrent: Bool
    let onSelect: () -> Void
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 3) {
            Button(action: onToggle) {
                Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 15, height: 22)
                    // Keep a visible (disabled) disclosure marker for known leaf folders;
                    // 0.14 looked like the arrow vanished after children loaded.
                    .foregroundStyle(.white.opacity(row.hasChildren ? 0.55 : 0.30))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!row.hasChildren && !row.isExpanded)
            .accessibilityLabel(row.isExpanded ? "折叠 \(row.url.lastPathComponent)" : "展开 \(row.url.lastPathComponent)")

            Button(action: onSelect) {
                HStack(spacing: 5) {
                    Image(systemName: row.isExpanded ? "folder.fill" : "folder")
                        .font(.system(size: 11))
                        .foregroundStyle(isCurrent ? AppTheme.Colors.textPrimary : AppTheme.Colors.textSecondary.opacity(0.78))
                        .frame(width: 15)
                    Text(row.url.lastPathComponent)
                        .font(.system(size: 11.5, weight: isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? AppTheme.Colors.textPrimary : AppTheme.Colors.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.url.lastPathComponent)
            .accessibilityValue(row.isExpanded ? "已展开" : "已折叠")
        }
        .padding(.leading, 4 + CGFloat(row.depth) * 12)
        .padding(.trailing, 6)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                .fill(isCurrent ? AppTheme.Colors.raised : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                .stroke(isCurrent ? AppTheme.Colors.multiBorder.opacity(0.72) : Color.clear, lineWidth: 1)
        )
    }
}

// MARK: - Filmstrip thumbnail

struct FilmstripThumbnail: View {
    let url: URL
    let index: Int
    let rating: Int
    let flag: PhotoFlag?
    let color: ColorLabel?
    let isCurrent: Bool
    let isSelected: Bool
    var compareActive: Bool = false
    let load: (URL) async -> CGImage?
    let onTap: () -> Void
    @State private var image: CGImage?

    private var isPortrait: Bool {
        guard let image = image else { return false }
        return image.height > Int(Double(image.width) * 1.05)
    }
    // Keep the landscape filmstrip height unchanged; portrait cells are narrower
    // (≈2:3) rather than taller, so the strip stays one calm horizontal row.
    private var thumbWidth: CGFloat { isPortrait ? 43 : 92 }
    private var thumbHeight: CGFloat { 64 }

    var body: some View {
        Button(action: onTap) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(0.055))
                if let image = image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.18))
                }
            }
            .frame(width: thumbWidth, height: thumbHeight)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(
                        isCurrent ? AppTheme.Colors.textPrimary
                        : ((isSelected && !compareActive) ? AppTheme.Colors.multiBorder : AppTheme.Colors.hairline.opacity(0.72)),
                        lineWidth: isCurrent ? 1.5 : 1
                    )
            )
            .overlay(alignment: .topTrailing) {
                if isSelected && compareActive {
                    SelectionBadge().padding(3)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if rating > 0 {
                    RatingView(rating: rating, variant: .compact).padding(3)
                }
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 2) {
                    if let color = color {
                        Circle()
                            .fill(filmstripColor(color))
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Color.black.opacity(0.55), lineWidth: 0.8))
                    }
                    if flag == .pick {
                        Image(systemName: "flag.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color(red: 0.38, green: 0.93, blue: 0.56))
                            .shadow(color: .black.opacity(0.65), radius: 1.5)
                    } else if flag == .reject {
                        Image(systemName: "flag.slash.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color(red: 1.0, green: 0.38, blue: 0.34))
                            .shadow(color: .black.opacity(0.65), radius: 1.5)
                    }
                }
                .padding(3)
            }
            .opacity(isCurrent || isSelected ? 1.0 : 0.86)
        }
        .buttonStyle(.plain)
        .help("\(url.lastPathComponent)\(rating > 0 ? " · \(rating) 星" : "")\(flag == .pick ? " · 保留" : (flag == .reject ? " · 拒绝" : ""))\(color.map { " · \($0.chineseName)色" } ?? "") · ⇧连续选 ⌘单选多张")
        .accessibilityLabel(url.lastPathComponent)
        .accessibilityValue("第 \(index) 张 · \(rating) 星\(flag == .pick ? " · 保留" : (flag == .reject ? " · 拒绝" : ""))\(color.map { " · \($0.chineseName)色" } ?? "") \(isCurrent ? "· 当前" : "") \(isSelected ? "· 已选" : "")")
        .task(id: url) {
            if let loaded = await load(url) {
                image = loaded
            }
        }
    }
}

private func filmstripColor(_ c: ColorLabel) -> Color {
    switch c {
    case .red: return Color(red: 1.0, green: 0.32, blue: 0.30)
    case .yellow: return Color(red: 1.0, green: 0.82, blue: 0.28)
    case .green: return Color(red: 0.35, green: 0.88, blue: 0.48)
    case .blue: return Color(red: 0.34, green: 0.62, blue: 1.0)
    case .purple: return Color(red: 0.74, green: 0.48, blue: 1.0)
    }
}

// MARK: - Window chrome helpers

/// Window-level actions for the custom top bar. Using explicit screen frames makes
/// "double-click the top bar to fill the desktop" deterministic with our
/// hidden-title-bar window (visibleFrame leaves out the menu bar and Dock).
@MainActor
enum WindowChrome {
    private static var savedFrame: NSRect?
    private static var dragStartMouse: NSPoint?
    private static var dragStartOrigin: NSPoint?

    private static var activeWindow: NSWindow? {
        NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
    }

    static func toggleZoom() {
        guard let window = activeWindow, let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let frame = window.frame
        let filled = abs(frame.width - visible.width) < 2
            && abs(frame.height - visible.height) < 2
            && abs(frame.minX - visible.minX) < 2
            && abs(frame.minY - visible.minY) < 2

        if filled {
            if let saved = savedFrame {
                window.setFrame(saved, display: true, animate: true)
                savedFrame = nil
            } else {
                let width = min(1280, visible.width * 0.82)
                let height = min(800, visible.height * 0.82)
                let restore = NSRect(
                    x: visible.midX - width / 2, y: visible.midY - height / 2,
                    width: width, height: height
                )
                window.setFrame(restore, display: true, animate: true)
            }
        } else {
            savedFrame = frame
            window.setFrame(visible, display: true, animate: true)
        }
    }

    /// Called when a title-bar drag ends: dragging to the top fills the visible desktop,
    /// the left/right edge tiles that half, and screen corners make quarters. This mirrors
    /// the macOS window-snapping behaviour while keeping our custom hidden-title-bar drag.
    /// Pure geometry helper (also used by the self-test): the snap destination for a
    /// cursor position inside a screen's visible frame, or nil when not near an edge.
    static func snapTarget(for v: NSRect, mouse: NSPoint, edge: CGFloat = 22) -> NSRect? {
        let nearLeft = mouse.x <= v.minX + edge
        let nearRight = mouse.x >= v.maxX - edge
        let nearTop = mouse.y >= v.maxY - edge
        let nearBottom = mouse.y <= v.minY + edge
        let halfW = floor(v.width / 2)
        let halfH = floor(v.height / 2)
        let rightW = v.width - halfW
        let topH = v.height - halfH

        var target: NSRect?
        if nearTop && nearLeft {
            target = NSRect(x: v.minX, y: v.minY + halfH, width: halfW, height: topH)
        } else if nearTop && nearRight {
            target = NSRect(x: v.minX + halfW, y: v.minY + halfH, width: rightW, height: topH)
        } else if nearBottom && nearLeft {
            target = NSRect(x: v.minX, y: v.minY, width: halfW, height: halfH)
        } else if nearBottom && nearRight {
            target = NSRect(x: v.minX + halfW, y: v.minY, width: rightW, height: halfH)
        } else if nearTop {
            target = v
        } else if nearLeft {
            target = NSRect(x: v.minX, y: v.minY, width: halfW, height: v.height)
        } else if nearRight {
            target = NSRect(x: v.minX + halfW, y: v.minY, width: rightW, height: v.height)
        }
        return target
    }

    static func snapToEdge(for window: NSWindow, mouse: NSPoint) -> Bool {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? window.screen ?? NSScreen.main else { return false }
        let v = screen.visibleFrame
        guard let target = snapTarget(for: v, mouse: mouse) else { return false }
        let current = window.frame
        if abs(current.minX - target.minX) < 1.5, abs(current.minY - target.minY) < 1.5,
           abs(current.width - target.width) < 1.5, abs(current.height - target.height) < 1.5 {
            return true
        }
        let alreadyFilled = abs(current.minX - v.minX) < 1.5 && abs(current.minY - v.minY) < 1.5
            && abs(current.width - v.width) < 1.5 && abs(current.height - v.height) < 1.5
        if !(alreadyFilled && savedFrame != nil) {
            savedFrame = current
        }
        window.setFrame(target, display: true, animate: true)
        return true
    }

    static func dragUpdate() {
        guard let window = activeWindow else { return }
        let mouse = NSEvent.mouseLocation
        if dragStartMouse == nil || dragStartOrigin == nil {
            dragStartMouse = mouse
            dragStartOrigin = window.frame.origin
            return
        }
        guard let startMouse = dragStartMouse, let startOrigin = dragStartOrigin else { return }
        window.setFrameOrigin(NSPoint(
            x: startOrigin.x + mouse.x - startMouse.x,
            y: startOrigin.y + mouse.y - startMouse.y
        ))
    }

    static func dragEnd() {
        dragStartMouse = nil
        dragStartOrigin = nil
    }
}

struct PillButtonStyle: ButtonStyle {
    var active: Bool = false
    /// The single strongest action in context (e.g. 退出对比): light neutral fill +
    /// dark text. Never use blue fill for ordinary controls.
    var primary: Bool = false
    var horizontal: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(primary ? AppTheme.Colors.app
                             : (active ? AppTheme.Colors.textPrimary : AppTheme.Colors.textSecondary))
            .padding(.horizontal, horizontal)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                    .fill(
                        primary
                            ? (configuration.isPressed ? Color(red: 0.78, green: 0.82, blue: 0.86) : Color(red: 0.87, green: 0.89, blue: 0.93))
                            : (active ? AppTheme.Colors.raised : Color.white.opacity(configuration.isPressed ? 0.12 : 0.035))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                    .stroke(primary ? Color.clear
                             : (active ? AppTheme.Colors.multiBorder.opacity(0.62) : AppTheme.Colors.hairline.opacity(0.72)),
                            lineWidth: active ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
    }
}
