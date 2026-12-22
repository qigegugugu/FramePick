import SwiftUI
import AppKit
import CoreGraphics
import CLibRaw
import Darwin
import Combine

struct FolderRow: Identifiable, Equatable {
    let url: URL
    let depth: Int
    let isExpanded: Bool
    let hasChildren: Bool
    var id: String { url.path }
}

@MainActor
final class AppState: ObservableObject {
    /// Safety cap for the comparison grid (3×3). Larger multi-selections remain valid
    /// for batch copy/move; compare just shows the first `maxCompareCount` photos.
    static let maxCompareCount = CompareLayout.maxSelected
    static let librawVersion: String = String(cString: cb_libraw_version())
    static weak var shared: AppState?

    @Published var folderURL: URL?
    @Published var files: [URL] = []
    @Published var index: Int = 0
    @Published var currentImage: CGImage?
    @Published var currentFitImage: CGImage?
    /// GPU RAW textures for direct CAMetalLayer display (no CPU readback).
    @Published var currentGPUImage: GPURawTexture?
    @Published var currentGPUFitImage: GPURawTexture?
    @Published var histogram: HistogramData?
    @Published var showHistogram: Bool = true
    /// 0 = all photos; 1...5 = only photos rated at least this many stars.
    @Published var ratingFilter: Int = 0
    @Published var flagFilter: FlagFilter = .all
    @Published var colorFilter: ColorFilter = .all
    @Published var compareEnabled: Bool = false
    @Published var compareAnchorIndex: Int = 0
    @Published var compareSelection: [URL] = []
    /// Incremented after any file-manager / transfer mutation so in-app panels can
    /// reload their listings without polling the file system.
    @Published var fileOperationSerial: Int = 0
    @Published var openSourcePickerRequest: Int = 0
    private var lastFilmstripIndex: Int?
    @Published var transferNotice: String?
    @Published var transferNoticeIsError = false
    @Published var exposureEV: Double = 0
    @Published var contrastGrade: Int = 0
    /// 0 off, 1 high-contrast edges (green E), 2 fine details (red D), 3 both.
    @Published var focusPeakingMode: Int = 0
    @Published var usmEnabled: Bool = true
    @Published var highlightClipping: Bool = false
    @Published var shadowClipping: Bool = false
    var clipMode: Int { (highlightClipping ? 1 : 0) | (shadowClipping ? 2 : 0) }
    private var allFiles: [URL] = []
    @Published var imagePixelSize: CGSize = .zero
    @Published var resetToken: Int = 0
    /// Increments only when a different photo becomes current (not on RAW upgrades of
    /// the same photo), so the canvas can crossfade preview→RAW without ghosting steps.
    @Published var selectionID: Int = 0
    @Published var exif: PhotoEXIF?
    @Published var showExif: Bool = true
    @Published var focusPoint: FocusPoint?
    @Published var showFocusPoint: Bool = true
    var focusIsApproxGrid: Bool { focusPoint?.areaMode.localizedCaseInsensitiveContains("grid approx") == true }
    /// Approximate Nikon grids obey the configurable showApproxFocusGrid switch; real
    /// X/Y focus points are never hidden by it.
    var focusOverlayVisible: Bool {
        showFocusPoint && !(focusIsApproxGrid && !AppConfigStore.shared.config.showApproxFocusGrid)
    }
    var focusApproxHiddenBySetting: Bool {
        showFocusPoint && focusIsApproxGrid && !AppConfigStore.shared.config.showApproxFocusGrid
    }
    /// Internal readiness flag for the navigation pump/selftest. Deliberately NOT
    /// @Published: toggling it on every selection used to trigger an extra SwiftUI
    /// render before the new frame arrived (~18ms main-actor stall per frame).
    var isLoading: Bool = false
    /// True only for the very first frame of a folder (when no previous photo exists).
    @Published var showLoadingBadge: Bool = false
    @Published var message: String = ""
    @Published var statusText: String = ""
    @Published var folderName: String = ""
    /// Default ON (real RAW look like FRV/Quick Look): fast embedded preview while
    /// stepping, then the settled fit frame / 100% frame is rendered as real RAW by
    /// the Metal GPU pipeline. Turning the toolbar RAW 精解 button OFF shows only the
    /// embedded JPEG previews (fastest, but not the RAW rendering).
    @Published var rawMode: Bool = true
    @Published var isRawApplied: Bool = false
    @Published var subfolders: [URL] = []
    @Published var recentFolders: [URL] = []
    @Published var folderRows: [FolderRow] = []
    @Published var treeRoot: URL?
    @Published var showSidebar: Bool = true
    @Published var showFilmstrip: Bool = true

    let viewer = ViewerController()
    /// Child store: owns ratings/flags/colors/knownSidecars. The computed properties
    /// below keep the old AppState API stable for views and existing selftests.
    let marksStore = MarksStore()
    /// Child store: owns transfer progress/cancellable task/last Undo record.
    let transferCoordinator = TransferCoordinator()
    /// Child store: owns XMP sync assistant state + sidecar read/write logic.
    let xmpCoordinator: XMPCoordinator
    /// v0.42: trusted burst grouping review (EXIF capture time + thumbnail similarity).
    let burstCoordinator = BurstCoordinator()
    @Published var showBurstReview = false
    @Published var showShortcuts = false
    @Published var updateCheckInFlight = false
    var transferProgress: TransferProgress? { transferCoordinator.transferProgress }
    var canUndoFileOp: Bool { transferCoordinator.canUndoFileOp }
    var isTransferActive: Bool { transferCoordinator.isTransferActive }
    var lastUndoRecord: FileUndoRecord? {
        get { transferCoordinator.undoRecord }
        set { transferCoordinator.undoRecord = newValue }
    }
    var ratings: [String: Int] {
        get { marksStore.ratings }
        set { marksStore.ratings = newValue }
    }
    var flags: [String: PhotoFlag] {
        get { marksStore.flags }
        set { marksStore.flags = newValue }
    }
    var colors: [String: ColorLabel] {
        get { marksStore.colors }
        set { marksStore.colors = newValue }
    }
    private var knownSidecars: Set<String> {
        get { marksStore.knownSidecars }
        set { marksStore.knownSidecars = newValue }
    }
    let decode = DecodeService()
    private let thumbnailService = ThumbnailService()
    private let exifService = EXIFService()
    private let focusService = FocusService()

    private var mainTask: Task<Void, Never>?
    private var prefetchTasks: [Task<Void, Never>] = []
    /// I/O-only read-ahead that warms the OS page cache for upcoming ARW files while
    /// LibRaw renders the current one. This overlaps external-disk reads with CPU work
    /// without touching LibRaw from multiple threads.
    private var filePrefetchTask: Task<Void, Never>?
    private var prefetchForward: Bool = true
    private var rawFullTask: Task<Void, Never>?
    private var fullPreviewTask: Task<Void, Never>?
    /// Dwell task that upgrades the last fast-preview frame to RAW once navigation stops.
    private var settleTask: Task<Void, Never>?
    private var exifTask: Task<Void, Never>?
    /// True while a held arrow key is rapidly cycling photos: show the JPEG preview
    /// bundle (≈18fps) instead of blocking every step on a half-RAW decode. A single
    /// step / the frame you stop on is upgraded to RAW after a short dwell.
    private var fastPreviewActive = false
    private var rawFullURL: URL?
    private var cancellables: Set<AnyCancellable> = []
    private var selectionGeneration: Int = 0
    var selectionEpoch: Int = 0
    private var selectionStartedAt: CFAbsoluteTime = 0
    var folderGeneration: Int = 0
    var pendingSelectionName: String?
    private var didBootstrap = false
    private var didApplyDebugZoom = false
    var pendingSteps: Int = 0       // queued navigation, consumed one frame at a time
    private var pumpTask: Task<Void, Never>?
    private var fullPrefetchTask: Task<Void, Never>?
    private var focusPrefetchTask: Task<Void, Never>?
    private var folderScanTask: Task<Void, Never>?
    var quitFlushFailureMessage: String?
    private var lastFramePresentedAt: CFAbsoluteTime = 0
    var presentedFrameCount: Int = 0
    private var expandedFolderPaths: Set<String> = []
    private var folderChildrenCache: [String: [URL]] = [:]
    private var loadingFolders: Set<String> = []

    var currentURL: URL? {
        files.indices.contains(index) ? files[index] : nil
    }
    var allFileCount: Int { allFiles.count }

    var parentFolderURL: URL? {
        guard let url = folderURL else { return nil }
        let parent = url.deletingLastPathComponent()
        return parent.path == url.path ? nil : parent
    }

    init() {
        xmpCoordinator = XMPCoordinator(marksStore: marksStore)
        AppState.shared = self
        marksStore.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        transferCoordinator.host = self
        transferCoordinator.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        xmpCoordinator.host = self
        xmpCoordinator.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        burstCoordinator.host = self
        burstCoordinator.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        applyInterfaceSettingsFromConfig()
        let saved = UserDefaults.standard.stringArray(forKey: "recentFolders") ?? []
        recentFolders = saved.map { URL(fileURLWithPath: $0) }
        // When the viewer enters a manual zoom (100%, pinch, +/-), upgrade the
        // displayed image from the embedded JPEG to the full-size RAW render.
        viewer.$isFit
            .removeDuplicates()
            .sink { [weak self] isFit in
                guard let self = self else { return }
                Task { @MainActor in
                    self.handleZoomModeChange(isFit: isFit)
                }
            }
            .store(in: &cancellables)
    }

    /// Gate 2: AppDelegate uses the async variant and replies normally (no _exit).
    /// Synchronous helper remains for compatibility/tests.
    /// Synchronously cancel every owned task (kept for compatibility/tests).
    @discardableResult
    private func cancelAllOwnedTasks() -> [Task<Void, Never>] {
        var tasks: [Task<Void, Never>] = []
        func take(_ t: inout Task<Void, Never>?) -> Task<Void, Never>? { defer { t = nil }; return t }
        if let t = take(&mainTask) { t.cancel(); tasks.append(t) }
        tasks.append(contentsOf: prefetchTasks); prefetchTasks.forEach { $0.cancel() }; prefetchTasks.removeAll()
        for t in [take(&filePrefetchTask), take(&settleTask), take(&exifTask), take(&rawFullTask),
                  take(&fullPreviewTask), take(&pumpTask), take(&fullPrefetchTask),
                  take(&focusPrefetchTask), take(&folderScanTask)].compactMap({ $0 }) {
            t.cancel(); tasks.append(t)
        }
        return tasks
    }

    func prepareToQuit() {
        _ = cancelAllOwnedTasks()
        XMPWriteCoordinator.shared.flushSync()
    }

    /// Gate 2 normal quit: cancel and await every task, wait for the current transfer
    /// item after cooperative cancellation, and flush XMP through the single actor.
    func prepareToQuitAsync() async {
        quitFlushFailureMessage = nil
        let prep = Task { @MainActor [weak self] in
            guard let self = self else { return }
            let tasks = self.cancelAllOwnedTasks()
            await withTaskGroup(of: Void.self) { group in
                for t in tasks { group.addTask { _ = await t.value } }
            }
            await self.thumbnailService.cancelAllAndWait()
            self.burstCoordinator.cancelScan()
            self.xmpCoordinator.cancelPendingWork()
            _ = await self.transferCoordinator.cancelAndWaitForTransferIfActive()
            let result = await XMPWriteCoordinator.shared.flushAndReport(timeoutSeconds: 5.0)
            if result.failed > 0 || result.timedOut {
                self.quitFlushFailureMessage = "部分 XMP 评分尚未写入（失败 \(result.failed) 项\(result.timedOut ? "，等待超时" : "")）。照片原文件不受影响。"
            }
        }
        let timedOut = await withTaskGroup(of: Bool.self) { group -> Bool in
            group.addTask { await prep.value; return false }
            group.addTask {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                return true
            }
            let first = await group.next() ?? true
            group.cancelAll()
            return first
        }
        if timedOut {
            prep.cancel()
            quitFlushFailureMessage = "退出准备超时（12 秒）：可能仍有网络卷扫描、ExifTool 或文件传输未结束。已完成的复制项目保留，可返回应用等待或重试。"
        }
    }

    // MARK: - Launch / folder selection

    func bootstrap() {
        guard !didBootstrap else { return }
        didBootstrap = true
        if let notice = AppConfigStore.shared.takePendingConfigNotice() {
            setTransferNotice(notice)
        }
        if let journal = FileOps.loadUnfinishedTransferJournal() {
            FileOps.cleanupStaleParts(for: journal)
            let names = journal.entries.prefix(3).map { URL(fileURLWithPath: $0.placed).lastPathComponent }.joined(separator: "、")
            setTransferNotice("检测到上次未完成文件传输记录（\(journal.entries.count) 项：\(names)…）；已清理 .part 临时文件，已复制项目保留，请检查目标目录并决定保留或撤销。")
            FileOps.clearTransferJournal()
        }
        let env = ProcessInfo.processInfo.environment
        if AppConfigStore.shared.config.autoCheckUpdates {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                self?.checkForUpdates(silent: true)
            }
        }
#if DEBUG || FRAMEPICK_INTERNAL_TESTING
        if let configPath = TestHooks.env(.autotestImportConfig), !configPath.isEmpty {
            let err = self.importConfig(from: URL(fileURLWithPath: configPath))
            let cfg = AppConfigStore.shared.config
            let root = CacheLocation.shared.currentRoot?.path ?? "nil"
            FileHandle.standardError.write(
                "SELFTEST config import=\(err ?? "ok") rating=\(cfg.defaultSelectionFilter.rating) flag=\(cfg.defaultSelectionFilter.flag.rawValue) color=\(cfg.defaultSelectionFilter.color) cacheMode=\(cfg.cacheMode.rawValue) cacheRoot=\(root) exif=\(cfg.exifToolStrategy.rawValue)\n".data(using: .utf8)!
            )
            _ = AppConfigStore.shared.resetToDefaults()
            CacheLocation.shared.configure(config: AppConfigStore.shared.config, projectFolder: nil)
            _exit(0)
        }
        if TestHooks.env(.autotestScanBench) == "1" {
            let path = TestHooks.env(.folder) ?? ""
            let url = URL(fileURLWithPath: path, isDirectory: true)
            let t0 = CFAbsoluteTimeGetCurrent()
            let scan = FolderScanner.scan(url)
            let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
            FileHandle.standardError.write(String(format: "SELFTEST scanbench files=%d folders=%d ms=%.1f\n", scan.files.count, scan.folders.count, ms).data(using: .utf8)!)
            _exit(0)
        }
        if TestHooks.env(.autotestPickerRequest) == "1" {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard let self = self else { return }
                // Same action as the ⌘O menu: ContentView observes openSourcePickerRequest
                // and presents FolderPickerView(opening: true).
                self.requestSourceFolderPicker()
                FileHandle.standardError.write(
                    "SELFTEST pickerRequest serial=\(self.openSourcePickerRequest) (ContentView should present in-app FolderPickerView opening mode)\n".data(using: .utf8)!
                )
            }
        }
#endif
        if let rawEnv = TestHooks.env(.raw) {
            rawMode = rawEnv == "1"
        }
#if DEBUG || FRAMEPICK_INTERNAL_TESTING
        if TestHooks.env(.raw) == nil, TestHooks.env(.autotest) != nil {
            // Automated timing runs measure the preview/prefetch path unless RAW is explicit.
            rawMode = false
        }
        if TestHooks.env(.autoClose) == "1" {
            // Debug hook: verify that closing the last window terminates the app.
            Task {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                let windows = NSApp.windows
                FileHandle.standardError.write("AUTOCLOSE windows=\(windows.count) visible=\(windows.filter { $0.isVisible }.count) delegate=\(String(describing: NSApp.delegate))\n".data(using: .utf8)!)
                for window in windows where window.isVisible {
                    let ok = window.performClose(nil)
                    FileHandle.standardError.write("AUTOCLOSE performClose -> \(ok) class=\(type(of: window))\n".data(using: .utf8)!)
                }
            }
        }
#endif
        if let evText = TestHooks.env(.startEv), let ev = Double(evText) {
            exposureEV = min(3.0, max(-3.0, ev))
        }
        if let c = TestHooks.env(.startContrast), let v = Int(c) {
            contrastGrade = max(-5, min(5, v))
        }
        if let f = TestHooks.env(.focus), let v = Int(f) {
            focusPeakingMode = max(0, min(3, v))
        }
        if let clip = TestHooks.env(.clip) {
            if clip == "high" || clip == "both" { highlightClipping = true }
            if clip == "low" || clip == "both" { shadowClipping = true }
        }
        if TestHooks.env(.startCompare) == "1" || TestHooks.env(.startCompareIndices) != nil {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                guard let self = self, self.files.count > 1 else { return }
                if let text = TestHooks.env(.startCompareIndices) {
                    let idxs = text.split(separator: ",").compactMap { Int($0) }.filter { self.files.indices.contains($0) }
                    let urls = idxs.map { self.files[$0] }
                    if urls.count >= 2 {
                        self.compareSelection = urls
                        self.lastFilmstripIndex = idxs.last
                        self.compareAnchorIndex = 0
                        self.compareEnabled = true
                        return
                    }
                }
                self.compareAnchorIndex = self.index
                self.compareEnabled = true
            }
        }
        if let resize = TestHooks.env(.resizeWindow) {
            let parts = resize.split(separator: "x").compactMap { Double($0) }
            if parts.count == 2 {
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                    guard let self = self, let window = NSApp.windows.first(where: { $0.isVisible }) else { return }
                    var f = window.frame
                    f.size = CGSize(width: parts[0], height: parts[1])
                    window.setFrame(f, display: true, animate: false)
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    FileHandle.standardError.write(
                        "RESIZE window=\(window.frame.size) fitRect=\(self.viewer.fitImageRect) zoom=\(self.viewer.zoomLabel)\n".data(using: .utf8)!
                    )
                }
            }
        }
        if TestHooks.env(.empty) == "1" { return }
        if let folder = TestHooks.env(.folder), !folder.isEmpty {
            open(URL(fileURLWithPath: folder))
#if DEBUG || FRAMEPICK_INTERNAL_TESTING
            maybeRunSelfTest()
#endif
            return
        }
        let args = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-") }
        if let first = args.first, !first.isEmpty {
            open(URL(fileURLWithPath: first))
#if DEBUG || FRAMEPICK_INTERNAL_TESTING
            maybeRunSelfTest()
#endif
            return
        }
        // Launched from Finder / Dock with no arguments: return to the last folder.
        if let last = recentFolders.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            openFolder(last)
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "打开"
        panel.message = "选择装 RAW / JPG / HEIC 的文件夹"
        if panel.runModal() == .OK, let url = panel.url {
            openFolder(url)
        }
    }

    /// Accepts a folder or a single image file (drops, CLI args, panels).
    func open(_ url: URL) {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            pendingSelectionName = nil
            openFolder(url)
        } else {
            pendingSelectionName = url.lastPathComponent
            openFolder(url.deletingLastPathComponent())
        }
    }

    func openParentFolder() {
        guard let parent = parentFolderURL else { return }
        pendingSelectionName = nil
        openFolder(parent)
    }

    struct FilterState: Equatable {
        var rating: Int = 0
        var flag: FlagFilter = .all
        var color: ColorFilter = .all
    }

    var currentFilterState: FilterState {
        FilterState(rating: ratingFilter, flag: flagFilter, color: colorFilter)
    }

    var hasActiveFilter: Bool {
        SelectionRules.isActive(minRating: ratingFilter, flagFilter: flagFilter, colorFilter: colorFilter)
    }

    var filterLabel: String {
        SelectionRules.summary(minRating: ratingFilter, flagFilter: flagFilter, colorFilter: colorFilter)
    }

    func filterURLs(_ source: [URL]) -> [URL] {
        SelectionRules.apply(files: source, ratings: ratings, flags: flags, colors: colors,
                             minRating: ratingFilter, flagFilter: flagFilter, colorFilter: colorFilter)
    }

    func requestSourceFolderPicker() {
        openSourcePickerRequest += 1
    }

    func openFolder(_ url: URL) {
        openFolderInternal(url, restoreFilter: nil)
    }

    private func openFolderInternal(_ url: URL, restoreFilter: FilterState?) {
        folderGeneration += 1
        let gen = folderGeneration
        selectionGeneration += 1
        mainTask?.cancel()
        prefetchTasks.forEach { $0.cancel() }
        prefetchTasks.removeAll()
        filePrefetchTask?.cancel()
        filePrefetchTask = nil
        settleTask?.cancel()
        settleTask = nil
        exifTask?.cancel()
        exifTask = nil
        fastPreviewActive = false
        fullPrefetchTask?.cancel(); fullPrefetchTask = nil
        focusPrefetchTask?.cancel(); focusPrefetchTask = nil
        folderScanTask?.cancel(); folderScanTask = nil
        rawFullTask?.cancel()
        rawFullTask = nil
        fullPreviewTask?.cancel()
        fullPreviewTask = nil
        rawFullURL = nil
        pendingSteps = 0
        Task {
            await thumbnailService.beginFolder()
            await decode.clearCache()
        }

        folderURL = url
        folderName = url.lastPathComponent
        CacheLocation.shared.configure(config: AppConfigStore.shared.config, projectFolder: url)
        files = []
        allFiles = []
        let restore = restoreFilter
        let defaults = AppConfigStore.shared.config.defaultSelectionFilter
        ratingFilter = restore?.rating ?? defaults.rating
        flagFilter = restore?.flag ?? defaults.flag
        colorFilter = restore?.color ?? defaults.color
        compareEnabled = false
        compareAnchorIndex = 0
        compareSelection = []
        lastFilmstripIndex = nil
        subfolders = []
        index = 0
        currentImage = nil
        currentFitImage = nil
        currentGPUImage = nil
        currentGPUFitImage = nil
        histogram = nil
        imagePixelSize = .zero
        exif = nil
        focusPoint = nil
        marksStore.reset()
        isRawApplied = false
        resetToken += 1
        isLoading = true
        showLoadingBadge = true
        message = ""
        statusText = "正在读取文件夹…"
        recordRecentFolder(url)
        prepareFolderTree(for: url, gen: gen)

        folderScanTask = Task { [weak self] in
            let scanTask = Task.detached(priority: .userInitiated) {
                AppState.scanFolder(url)
            }
            let scan = await withTaskCancellationHandler(operation: { await scanTask.value }, onCancel: { scanTask.cancel() })
            guard !Task.isCancelled, let self = self, gen == self.folderGeneration else { return }
            self.allFiles = scan.files
            self.files = self.filterURLs(scan.files)
            self.subfolders = scan.folders
            self.xmpCoordinator.loadRatings(for: scan.files, gen: gen)
            if scan.files.isEmpty {
                self.isLoading = false
                self.showLoadingBadge = false
                self.statusText = ""
                self.message = "这个文件夹里没有找到 RAW / JPG / HEIC 文件"
                return
            }
            // When restoring a filter across a refresh, wait for XMP metadata then let
            // loadRatings -> rebuildFilteredFiles pick the preserved/preferred photo.
            if self.hasActiveFilter { return }
            var start = 0
            if let wanted = self.pendingSelectionName,
               let i = scan.files.firstIndex(where: { $0.lastPathComponent == wanted }) {
                start = i
            }
            self.pendingSelectionName = nil
            self.select(index: start)
        }
    }

    nonisolated static func scanFolder(_ url: URL) -> (files: [URL], folders: [URL]) {
        FolderScanner.scan(url)
    }

    private func recordRecentFolder(_ url: URL) {
        let path = url.path
        recentFolders.removeAll { $0.path == path }
        recentFolders.insert(url, at: 0)
        if recentFolders.count > 8 {
            recentFolders = Array(recentFolders.prefix(8))
        }
        UserDefaults.standard.set(recentFolders.map { $0.path }, forKey: "recentFolders")
    }

    // MARK: - Ratings (Adobe-compatible XMP sidecars)

    // MARK: - Burst comparison

    func toggleCompare() {
        guard !files.isEmpty else { return }
        if compareEnabled {
            compareEnabled = false
            compareSelection = []
            lastFilmstripIndex = nil
            return
        }
        let valid = compareSelection.filter { sel in files.contains { $0.path == sel.path } }
        if valid.count >= 2 {
            // Keep the user's chosen photos, ordered like the folder/filmstrip.
            compareSelection = files.filter { url in valid.contains { $0.path == url.path } }
            compareAnchorIndex = 0
            if compareSelection.count > AppState.maxCompareCount {
                setTransferNotice("对比最多显示 \(AppState.maxCompareCount) 张（已选 \(compareSelection.count) 张，显示前 \(AppState.maxCompareCount) 张）；复制/移动仍作用于全部已选")
            }
        } else {
            compareSelection = []
            compareAnchorIndex = index
        }
        compareEnabled = true
    }

    /// Filmstrip click with modifiers: plain = single, ⌘ = toggle one photo,
    /// Shift = contiguous range from the last clicked photo.
    func filmstripSelect(index i: Int, modifiers: NSEvent.ModifierFlags) {
        guard files.indices.contains(i) else { return }
        let url = files[i]
        if modifiers.contains(.shift), let anchor = lastFilmstripIndex, files.indices.contains(anchor) {
            let lo = min(anchor, i), hi = max(anchor, i)
            compareSelection = Array(files[lo...hi])
        } else if modifiers.contains(.command) {
            if let existing = compareSelection.firstIndex(where: { $0.path == url.path }) {
                compareSelection.remove(at: existing)
            } else {
                compareSelection.append(url)
            }
            lastFilmstripIndex = i
        } else {
            compareSelection = [url]
            lastFilmstripIndex = i
            if compareEnabled { compareAnchorIndex = i }
        }
        jumpTo(index: i)
    }

    func shiftCompare(_ delta: Int) {
        guard !files.isEmpty else { return }
        if compareSelection.count >= 2 { return }
        compareAnchorIndex = min(max(0, compareAnchorIndex + (delta >= 0 ? CompareLayout.autoCount : -CompareLayout.autoCount)), files.count - 1)
    }

    func pickCompare(_ url: URL) {
        guard let i = files.firstIndex(where: { $0.path == url.path }) else { return }
        compareEnabled = false
        compareSelection = []
        lastFilmstripIndex = nil
        select(index: i)
    }

    func closeCompare() {
        compareEnabled = false
        compareSelection = []
        lastFilmstripIndex = nil
    }

    /// Right-click target resolution for the filmstrip: if the clicked thumbnail is
    /// part of a multi-photo Shift/Command selection, act on the whole selection in
    /// folder order; otherwise only that one photo.
    func actionTargets(for url: URL) -> [URL] {
        let selected = compareSelection.filter { sel in files.contains { $0.path == sel.path } }
        if selected.count >= 2 && selected.contains(where: { $0.path == url.path }) {
            return files.filter { file in selected.contains { $0.path == file.path } }
        }
        return [url]
    }

    /// ⌘A: multi-select every photo currently in the filmstrip (respects the star
    /// filter). Does not change the current photo; use the compare button or right-
    /// click / 照片 menu to act on the whole selection.
    func selectAllForActions() {
        guard !files.isEmpty else { return }
        compareSelection = files
        lastFilmstripIndex = 0
    }

    /// Compare grid thumbnails use the same GPU RAW colour as the main view for ARW,
    /// and the normal full image for JPEGs.
    func compareImage(for url: URL) async -> (image: CGImage, pixelSize: CGSize)? {
        let t0 = CFAbsoluteTimeGetCurrent()
        if RAWFormats.isRAW(url) {
            // P2-1: compare grid intentionally uses small embedded-JPEG previews for
            // uncalibrated Bayer (gpuRawFit returns nil); do not decode Apple RAW/full per tile.
            if let gpu = await decode.gpuRawFit(for: url, priority: .userInitiated) {
                if TestHooks.env(.trace) == "1" { FileHandle.standardError.write("COMPARE_PANE_READY \(url.lastPathComponent) source=gpu ms=\(Int((CFAbsoluteTimeGetCurrent()-t0)*1000))\n".data(using:.utf8)!) }
                return (gpu.image, gpu.pixelSize)
            }
            if let fast = await decode.fitPreview(for: url, priority: .userInitiated) {
                if !Task.isCancelled, TestHooks.env(.trace) == "1" { FileHandle.standardError.write("COMPARE_PANE_READY \(url.lastPathComponent) source=preview ms=\(Int((CFAbsoluteTimeGetCurrent()-t0)*1000))\n".data(using:.utf8)!) }
                return Task.isCancelled ? nil : (fast.image, fast.pixelSize)
            }
            return nil
        }
        if let bundle = await decode.images(for: url, priority: .userInitiated) {
            return Task.isCancelled ? nil : (bundle.full, CGSize(width: bundle.full.width, height: bundle.full.height))
        }
        return nil
    }

    private func invalidateTreeChildren(_ parent: URL) {
        let key = parent.path
        folderChildrenCache[key] = nil
        loadingFolders.remove(key)
        if expandedFolderPaths.contains(key) {
            rebuildFolderRows()
            loadFolderChildren(parent, gen: folderGeneration)
        }
    }

    private func refreshCurrentFolder(preserve: URL? = nil) {
        guard let folder = folderURL else { return }
        let restore = currentFilterState
        pendingSelectionName = preserve?.lastPathComponent ?? currentURL?.lastPathComponent
        openFolderInternal(folder, restoreFilter: restore)
    }

    nonisolated static func validManagedName(_ raw: String) -> String? {
        FileOps.validName(raw)
    }

    func createManagedFolder(named rawName: String, in parent: URL) async -> String? {
        let result = await Task.detached(priority: .userInitiated) {
            FileOps.createFolder(named: rawName, in: parent)
        }.value
        switch result {
        case .failure(let error): return error.errorDescription ?? "新建文件夹失败"
        case .success(let dest):
            if parent.path == folderURL?.path { subfolders = AppState.scanFolder(parent).folders }
            invalidateTreeChildren(parent)
            fileOperationSerial += 1
            setTransferNotice("已新建文件夹 \(dest.lastPathComponent)")
            return nil
        }
    }

    func renameManagedItem(_ url: URL, to rawName: String) async -> String? {
        let result = await Task.detached(priority: .userInitiated) {
            FileOps.renameItem(url, to: rawName)
        }.value
        let outcome: RenameOutcome
        switch result {
        case .failure(let error): return error.errorDescription ?? "重命名失败"
        case .success(let value): outcome = value
        }
        let dest = outcome.placed
        guard dest.path != url.path else { return nil }
        if outcome.isDirectory {
            let oldPrefix = url.path + "/"
            let newPrefix = dest.path + "/"
            var newCache: [String: [URL]] = [:]
            for (key, value) in folderChildrenCache {
                if key == url.path { newCache[dest.path] = value }
                else if key.hasPrefix(oldPrefix) { newCache[newPrefix + key.dropFirst(oldPrefix.count)] = value }
                else { newCache[key] = value }
            }
            folderChildrenCache = newCache
            expandedFolderPaths = Set(expandedFolderPaths.map { path in
                if path == url.path { return dest.path }
                if path.hasPrefix(oldPrefix) { return newPrefix + path.dropFirst(oldPrefix.count) }
                return path
            })
            if let f = folderURL, f.path == url.path || f.path.hasPrefix(oldPrefix) {
                let newFolder = URL(fileURLWithPath: newPrefix + f.path.dropFirst(oldPrefix.count), isDirectory: true)
                let restore = currentFilterState
                pendingSelectionName = currentURL?.lastPathComponent
                openFolderInternal(newFolder, restoreFilter: restore)
            } else {
                subfolders = subfolders.map { $0.path == url.path ? dest : $0 }
                invalidateTreeChildren(url.deletingLastPathComponent())
                rebuildFolderRows()
            }
        } else {
            let oldPath = url.path
            let newPath = dest.path
            allFiles = allFiles.map { $0.path == oldPath ? dest : $0 }
            files = files.map { $0.path == oldPath ? dest : $0 }
            compareSelection = compareSelection.map { $0.path == oldPath ? dest : $0 }
            marksStore.renamePath(from: oldPath, to: newPath)
            if currentURL?.path == oldPath { refreshCurrentFolder(preserve: dest) }
        }
        lastUndoRecord = FileUndoRecord(kind: .rename(outcome.pairs, isDirectory: outcome.isDirectory,
                                                     original: url, placed: dest), label: "重命名")
        fileOperationSerial += 1
        setTransferNotice("已重命名 \(url.lastPathComponent) → \(dest.lastPathComponent)")
        return nil
    }

    func trashManagedItems(_ urls: [URL]) async -> (removed: [URL], failed: Int) {
        guard !urls.isEmpty else { return ([], 0) }
        let outcome: TrashOutcome = await Task.detached(priority: .userInitiated) {
            FileOps.trashItems(urls)
        }.value
        let removed = outcome.removed
        if !removed.isEmpty {
            lastUndoRecord = FileUndoRecord(kind: .trash(outcome.pairs), label: "移入废纸篓")
            let removedPaths = Set(removed.map { $0.path })
            let wasCurrent = currentURL
            let wasIndex = index
            let removedFiles = removed.filter { allFiles.contains($0) }
            let removedFilePaths = Set(removedFiles.map { $0.path })
            allFiles.removeAll { removedPaths.contains($0.path) }
            subfolders.removeAll { removedPaths.contains($0.path) }
            marksStore.remove(paths: removedFilePaths)
            compareSelection.removeAll { removedPaths.contains($0.path) }
            if let was = wasCurrent, removedPaths.contains(was.path) {
                compareEnabled = false
                files = filterURLs(allFiles)
                if files.isEmpty {
                    index = 0
                    currentImage = nil; currentFitImage = nil
                    currentGPUImage = nil; currentGPUFitImage = nil
                    histogram = nil; exif = nil; focusPoint = nil; imagePixelSize = .zero
                    isRawApplied = false; isLoading = false; showLoadingBadge = false
                    statusText = ""
                    message = "照片已移入废纸篓，当前筛选下没有更多照片"
                } else {
                    index = min(wasIndex, files.count - 1)
                    select(index: index)
                }
            } else {
                files = filterURLs(allFiles)
                if let was = wasCurrent, let i = files.firstIndex(where: { $0.path == was.path }) { index = i }
            }
            if let folder = folderURL { invalidateTreeChildren(folder) }
        }
        fileOperationSerial += 1
        var notice = "已移入废纸篓 \(removed.count) 项"
        if outcome.failed > 0 { notice += "，\(outcome.failed) 项失败" }
        if removed.isEmpty && outcome.failed > 0 { notice = "移入废纸篓失败：\(outcome.failed) 项" }
        setTransferNotice(notice)
        return (removed, outcome.failed)
    }

    // MARK: - Transfer / Undo (state + orchestration in TransferCoordinator)

    func transferCurrentPhoto(to folder: URL, move: Bool) {
        transferCoordinator.transferCurrentPhoto(to: folder, move: move)
    }
    func cancelActiveTransfer() { transferCoordinator.cancelActiveTransfer() }
    func transferPhotos(_ urls: [URL], to folder: URL, move: Bool) {
        transferCoordinator.transferPhotos(urls, to: folder, move: move)
    }

    /// Applies only view/list consequences after TransferCoordinator finishes a batch.
    func applyTransferCompletion(_ result: TransferOutcome, movedSrc: [URL], movedDirs: [URL],
                                 folder: URL, move: Bool, wasIndex: Int, wasCurrent: URL?) {
        let movedPaths = Set(movedSrc.map { $0.path })
        if move && !movedSrc.isEmpty {
            allFiles.removeAll { movedPaths.contains($0.path) }
            for p in movedPaths { ratings[p] = nil; flags[p] = nil; colors[p] = nil }
            compareSelection.removeAll { movedPaths.contains($0.path) }
            subfolders.removeAll { movedPaths.contains($0.path) }
            compareEnabled = false
            files = filterURLs(allFiles)
            if files.isEmpty {
                index = 0
                currentImage = nil; currentFitImage = nil
                currentGPUImage = nil; currentGPUFitImage = nil
                histogram = nil; exif = nil; focusPoint = nil; imagePixelSize = .zero
                isRawApplied = false; isLoading = false; showLoadingBadge = false
                statusText = ""
                message = "照片已移动，当前筛选下没有更多照片"
            } else {
                if let wasCurrent = wasCurrent, let i = files.firstIndex(where: { $0.path == wasCurrent.path }) {
                    index = i
                } else {
                    index = min(wasIndex, files.count - 1)
                }
                select(index: index)
            }
        }
        if !movedDirs.isEmpty, move || folder.path == folderURL?.path {
            let preserve = currentURL
            refreshCurrentFolder(preserve: preserve)
        } else if let current = folderURL {
            invalidateTreeChildren(current)
            subfolders = AppState.scanFolder(current).folders
        }
    }

    /// Undo entry: TransferCoordinator runs FileOps + clears the record; AppState
    /// refreshes the open folder and shows the result notice.
    func undoLastFileOperation() async {
        guard let undo = await transferCoordinator.performUndo() else {
            setTransferNotice("没有可撤销的文件操作")
            return
        }
        let record = undo.record, result = undo.result
        if let folder = folderURL {
            var targetFolder = folder
            if case .rename(_, let isDir, let original, let placed) = record.kind, isDir,
               folder.path == placed.path || folder.path.hasPrefix(placed.path + "/") {
                targetFolder = URL(fileURLWithPath: original.path + folder.path.dropFirst(placed.path.count), isDirectory: true)
            }
            var prefer: URL? = currentURL
            if prefer == nil || !FileManager.default.fileExists(atPath: prefer!.path) {
                switch record.kind {
                case .move(let pairs), .rename(let pairs, _, _, _): prefer = pairs.first?.original
                case .trash(let pairs): prefer = pairs.first?.original
                }
            }
            pendingSelectionName = prefer?.lastPathComponent
            openFolderInternal(targetFolder, restoreFilter: currentFilterState)
        }
        fileOperationSerial += 1
        setTransferNotice(result.message ?? "已撤销\(record.label)（\(result.restored) 项）")
    }

    func setTransferNotice(_ text: String) {
        transferNotice = text
        let isError = text.contains("失败") || text.contains("错误") || text.contains("无法") || text.contains("取消")
        transferNoticeIsError = isError
        let duration: UInt64 = isError ? 6_000_000_000 : 3_200_000_000
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: duration)
            guard let self = self, self.transferNotice == text else { return }
            self.transferNotice = nil
            self.transferNoticeIsError = false
        }
    }

    func dismissTransferNotice() {
        transferNotice = nil
        transferNoticeIsError = false
    }

    // MARK: - Rendering adjustments (RAW GPU preview only; never writes the photo)

    func adjustExposure(_ delta: Double) {
        let next = min(3.0, max(-3.0, ((exposureEV + delta) * 100).rounded() / 100))
        guard abs(next - exposureEV) > 0.0001 else { return }
        exposureEV = next
        reloadGPUAdjustments()
    }

    func resetExposure() {
        guard exposureEV != 0 else { return }
        exposureEV = 0
        reloadGPUAdjustments()
    }

    func toggleUSM() {
        usmEnabled.toggle()
        reloadGPUAdjustments()
    }

    func adjustContrast(_ delta: Int) {
        let next = max(-5, min(5, contrastGrade + delta))
        guard next != contrastGrade else { return }
        contrastGrade = next
        reloadGPUAdjustments()
    }

    func resetContrast() {
        guard contrastGrade != 0 else { return }
        contrastGrade = 0
        reloadGPUAdjustments()
    }

    func cycleFocusPeaking() {
        focusPeakingMode = (focusPeakingMode + 1) % 4
    }

    private func reloadGPUAdjustments() {
        guard rawMode, GPURawRenderer.shared.isAvailable,
              let url = currentURL, RAWFormats.isRAW(url) else { return }
        select(index: index)
    }

    func rebuildFilteredFiles(prefer: URL?) {
        let preferred = prefer ?? currentURL
        let filtered = filterURLs(allFiles)

        selectionGeneration += 1
        mainTask?.cancel()
        prefetchTasks.forEach { $0.cancel() }
        prefetchTasks.removeAll()
        settleTask?.cancel(); settleTask = nil
        rawFullTask?.cancel(); rawFullTask = nil
        fullPreviewTask?.cancel(); fullPreviewTask = nil
        rawFullURL = nil
        pendingSteps = 0
        files = filtered
        compareEnabled = false
        compareSelection = []
        lastFilmstripIndex = nil

        guard !filtered.isEmpty else {
            index = 0
            currentImage = nil
            currentFitImage = nil
            currentGPUImage = nil
            currentGPUFitImage = nil
            histogram = nil
            exif = nil
            focusPoint = nil
            imagePixelSize = .zero
            isRawApplied = false
            isLoading = false
            showLoadingBadge = false
            statusText = ""
            message = hasActiveFilter
                ? xmpCoordinator.emptyFilterMessage(files: allFiles, knownSidecars: knownSidecars, filterLabel: filterLabel)
                : "这个文件夹里没有找到 RAW / JPG / HEIC 文件"
            return
        }
        message = ""
        if let preferred = preferred,
           let i = filtered.firstIndex(where: { $0.path == preferred.path }) {
            index = i
        } else {
            let oldAllIndex = preferred.flatMap { p in
                allFiles.firstIndex(where: { $0.path == p.path })
            } ?? 0
            var chosen = 0
            for (i, url) in filtered.enumerated() {
                guard let ai = allFiles.firstIndex(where: { $0.path == url.path }) else { continue }
                if ai <= oldAllIndex { chosen = i } else { break }
            }
            index = chosen
        }
        select(index: index)
    }

    // MARK: - Folder tree sidebar

    nonisolated static func treeRoot(for url: URL) -> URL {
        FolderScanner.treeRoot(for: url)
    }

    nonisolated static func listSubfolders(_ url: URL) -> [URL] {
        FolderScanner.listSubfolders(url)
    }

    private func prepareFolderTree(for url: URL, gen: Int) {
        let root = Self.treeRoot(for: url)
        if treeRoot?.path != root.path {
            treeRoot = root
            expandedFolderPaths = []
            folderChildrenCache = [:]
        }
        loadingFolders.removeAll()

        var chain: [URL] = []
        var cursor = url
        while cursor.path.count > root.path.count, cursor.path != "/" {
            chain.append(cursor)
            cursor = cursor.deletingLastPathComponent()
        }
        let paths = [root.path] + chain.reversed().map { $0.path }
        for p in paths {
            if let cached = folderChildrenCache[p], cached.isEmpty {
                expandedFolderPaths.remove(p) // known leaf: never keep it in expanded state
            } else {
                expandedFolderPaths.insert(p)
            }
        }
        rebuildFolderRows()
        for path in paths {
            loadFolderChildren(URL(fileURLWithPath: path, isDirectory: true), gen: gen)
        }
    }

    private func loadFolderChildren(_ url: URL, gen: Int) {
        let key = url.path
        if folderChildrenCache[key] != nil || loadingFolders.contains(key) { return }
        loadingFolders.insert(key)
        Task { [weak self] in
            let children = await Task.detached(priority: .userInitiated) {
                AppState.listSubfolders(url)
            }.value
            guard let self = self, gen == self.folderGeneration else { return }
            self.loadingFolders.remove(key)
            self.folderChildrenCache[key] = children
            if children.isEmpty {
                // A leaf that was auto-expanded by opening it must go back to the
                // collapsed/right-arrow state; otherwise its disabled chevron was
                // stuck pointing down and could not be collapsed by clicking.
                self.expandedFolderPaths.remove(key)
            }
            self.rebuildFolderRows()
        }
    }

    func toggleFolder(_ url: URL) {
        let key = url.path
        if expandedFolderPaths.contains(key) {
            expandedFolderPaths.remove(key)
        } else {
            if let cached = folderChildrenCache[key], cached.isEmpty { return }
            expandedFolderPaths.insert(key)
            loadFolderChildren(url, gen: folderGeneration)
        }
        rebuildFolderRows()
    }

    private func rebuildFolderRows() {
        guard let root = treeRoot else {
            folderRows = []
            return
        }
        var rows: [FolderRow] = []
        func append(_ url: URL, depth: Int) {
            let key = url.path
            let cachedChildren = folderChildrenCache[key]
            let hasChildren = cachedChildren == nil ? true : !(cachedChildren?.isEmpty ?? true)
            let expanded = hasChildren && expandedFolderPaths.contains(key)
            rows.append(FolderRow(url: url, depth: depth, isExpanded: expanded, hasChildren: hasChildren))
            if expanded, let children = cachedChildren {
                for child in children { append(child, depth: depth + 1) }
            }
        }
        append(root, depth: 0)
        folderRows = rows
    }

    // MARK: - Navigation

    /// Navigation requests are queued and consumed by a frame-paced pump: the next
    /// frame is requested only after the previous one is on screen (with a short
    /// minimum display time), so holding an arrow key plays through photos like a
    /// flip-book instead of blanking and skipping straight to the key release index.
    /// A held-key repeat only ever keeps a single pending frame in its direction;
    /// discrete presses queue individually so fast taps are never lost.
    func step(_ delta: Int, isRepeat: Bool = false) {
        guard !files.isEmpty else { return }
        if !isRepeat {
            compareSelection = []
            lastFilmstripIndex = nil
            if compareEnabled { compareAnchorIndex = index }
        }
        if isRepeat {
            // Held arrow key: stop waiting for RAW on every step. The preview bundle
            // path is roughly 2–3× faster; the frame where the key stops is upgraded
            // to RAW after `scheduleRawSettle`'s dwell.
            if rawMode { fastPreviewActive = true }
            pendingSteps = delta
        } else {
            pendingSteps = max(-50, min(50, pendingSteps + delta))
        }
        startNavigationPump()
    }

    func jumpTo(index newIndex: Int) {
        guard files.indices.contains(newIndex) else { return }
        pendingSteps = 0
        select(index: newIndex)
    }

    private func startNavigationPump() {
        guard pumpTask == nil else { return }
        pumpTask = Task { [weak self] in
            guard let self = self else { return }
            await self.runNavigationPump()
            self.pumpTask = nil
        }
    }

    /// Called on the main actor. The 1/60 s minimum frame time keeps a flip-book feel
    /// during a held-key run without adding a 33ms tax to every RAW decode;
    /// decode time on top of that is naturally respected because we wait for isLoading.
    private func runNavigationPump() async {
        let minFrameInterval: CFAbsoluteTime = 1.0 / 60.0
        while !Task.isCancelled && pendingSteps != 0 {
            trace("pump-start pending=\(pendingSteps) loading=\(isLoading)")
            while isLoading {
                try? await Task.sleep(nanoseconds: 2_000_000)
                if Task.isCancelled { return }
            }
            if pendingSteps == 0 { return }
            let sinceLast = CFAbsoluteTimeGetCurrent() - lastFramePresentedAt
            if sinceLast >= 0 && sinceLast < minFrameInterval {
                trace("pump-pace sleepMs=\(Int((minFrameInterval - sinceLast) * 1000)) sinceLastMs=\(Int(sinceLast * 1000))")
                try? await Task.sleep(nanoseconds: UInt64((minFrameInterval - sinceLast) * 1_000_000_000))
                if Task.isCancelled || pendingSteps == 0 { return }
                if isLoading { continue }
            }
            trace("pump-select")
            let direction = pendingSteps > 0 ? 1 : -1
            let target = index + direction
            guard files.indices.contains(target) else {
                pendingSteps = 0
                return
            }
            pendingSteps -= direction
            select(index: target)
        }
    }

    func select(index newIndex: Int) {
        guard files.indices.contains(newIndex) else { return }
        let oldIndex = index
        if newIndex != oldIndex { prefetchForward = newIndex > oldIndex }
        let url = files[newIndex]

        selectionGeneration += 1
        let gen = selectionGeneration
        selectionEpoch = DecodeEpoch.shared.bump()
        selectionStartedAt = CFAbsoluteTimeGetCurrent()
        focusPoint = nil
        mainTask?.cancel()
        prefetchTasks.forEach { $0.cancel() }
        prefetchTasks.removeAll()
        filePrefetchTask?.cancel()
        filePrefetchTask = nil
        settleTask?.cancel()
        settleTask = nil
        fullPrefetchTask?.cancel()
        fullPrefetchTask = nil
        focusPrefetchTask?.cancel()
        focusPrefetchTask = nil
        rawFullTask?.cancel()
        rawFullTask = nil
        fullPreviewTask?.cancel()
        fullPreviewTask = nil
        rawFullURL = nil

        isLoading = true
        if currentImage == nil && currentFitImage == nil && currentGPUImage == nil && currentGPUFitImage == nil { showLoadingBadge = true }
        if !message.isEmpty { message = "" }
        let started = CFAbsoluteTimeGetCurrent()
        let isARW = RAWFormats.isRAW(url)
        let selectFit = viewer.isFit
        let selectHold = fastPreviewActive
        // FRV-like RAW-by-default path: every ARW frame is GPU RAW. Parallel
        // unpack-only LibRaw workers + GPU RAW LRU/prefetch make this fast enough
        // to use as the primary culling representation (not just a settle upgrade).
        // Only classic Bayer files wait for the GPU texture before first paint.
        // Non-Bayer (Apple CIRAWFilter) goes through the preview-first branches below:
        // embedded JPEG/tiny preview paints immediately, Apple RAW upgrades in the
        // background via scheduleRawSettle().
        let hasBayerGpu = GPURawRenderer.shared.supports(url)
        let useGpuRaw = isARW && rawMode && GPURawRenderer.shared.isAvailable && hasBayerGpu
        // Like the fastest Windows viewers: every ARW fit frame is shown immediately
        // from a tiny embedded-preview decode; RAW half/full are layered in afterwards.
        // Pure RAW is still used directly when already zoomed (manual ratio).
        let useFastFit = isARW && viewer.isFit
        // Manual zoom: show the full-resolution embedded JPEG immediately (fast, sharp);
        // after the dwell the full RAW render replaces it. No full RAW decode per step.
        let useZoomPreview = isARW && !useFastFit
        let useRaw = isARW && rawMode && !useFastFit && !useZoomPreview
        if useRaw {
            startFilePrefetch(around: newIndex, forward: newIndex >= oldIndex)
        }

        mainTask = Task { [weak self] in
            guard let self = self else { return }
            // Use prefetched/cached AF metadata before the new pixels are published so
            // the focus-centered viewport is applied in the same paint (no late jump).
            let cachedFlip = RAWFormats.isRAW(url) ? DecodeService.rawFlip(for: url) : 0
            let cachedFocus = await self.focusService.cachedFocus(for: url, flip: cachedFlip)
            guard gen == self.selectionGeneration, !Task.isCancelled else { return }
            self.focusPoint = cachedFocus
            if useFastFit && rawMode && self.shouldDirectFinalNonBayer(url) {
                // FRV-like: no visually different embedded JPEG placeholder for RAF.
                // Wait for the final Apple RAW texture (cached/prefetched = instant;
                // uncached usually ~0.3–0.8s), showing a neutral loading indicator.
                self.index = newIndex
                self.selectionID += 1
                self.loadExif(for: url, gen: gen)
                self.currentImage = nil
                self.currentFitImage = nil
                self.currentGPUImage = nil
                self.currentGPUFitImage = nil
                self.histogram = nil
                // keep previous imagePixelSize until the new texture arrives: zeroing it makes
                // PhotoNSView treat geometry as invalid and clear manualRatio (fit reset).
                self.isLoading = true
                self.showLoadingBadge = true
                self.statusText = ""
                self.isRawApplied = false
                self.rawFullURL = nil
                let epoch = self.selectionEpoch
                if let gpu = await self.decode.gpuTextureFit(for: url, priority: .userInitiated,
                                                              exposureEV: Float(self.exposureEV),
                                                              usmEnabled: self.usmEnabled,
                                                              contrastGrade: self.contrastGrade, epoch: epoch) {
                    guard gen == self.selectionGeneration, !Task.isCancelled else { return }
                    self.applyFitGPUTexture(gpu, url: url, apple: true)
                    return
                }
            }
            if useZoomPreview && rawMode && !self.fastPreviewActive && self.shouldDirectFinalNonBayer(url) {
                // Calm zoom: wait for the 2560px Apple RAW directly. While the arrow key is
                // held (fastPreviewActive), keep the fast preview path below so repeat
                // switching stays responsive; the preview→Apple texture switch on settle is
                // now softened by the 160ms Metal crossfade (Phase 1).
                self.index = newIndex
                self.selectionID += 1
                self.loadExif(for: url, gen: gen)
                self.currentImage = nil
                self.currentFitImage = nil
                self.currentGPUImage = nil
                self.currentGPUFitImage = nil
                self.histogram = nil
                // keep previous imagePixelSize until the new texture arrives: zeroing it makes
                // PhotoNSView treat geometry as invalid and clear manualRatio (fit reset).
                self.isLoading = true
                self.showLoadingBadge = true
                self.statusText = ""
                self.isRawApplied = false
                self.rawFullURL = nil
                let epoch = self.selectionEpoch
                if let gpu = await self.decode.gpuTextureZoom(for: url, priority: .userInitiated,
                                                               exposureEV: Float(self.exposureEV),
                                                               usmEnabled: self.usmEnabled,
                                                               contrastGrade: self.contrastGrade, epoch: epoch) {
                    guard gen == self.selectionGeneration, !Task.isCancelled else { return }
                    self.applyZoomGPUTexture(gpu, url: url)
                    return
                }
            }
            if useGpuRaw {
                // FRV-like settled zoom: for a single/calm zoom step, request the final
                // full GPU texture directly (A1 8660×5784 measured ~109ms) rather than
                // painting an upscaled 2560px texture then swapping to full. While the
                // user holds the arrow key (selectHold), keep the fast 2560 preview.
                let directFullZoom = !selectFit && !selectHold
                    && AppConfigStore.shared.config.preferFinalNonBayer
                let gpu: GPURawTexture?
                if selectFit || selectHold {
                    gpu = await self.decode.gpuTextureFit(for: url, priority: .userInitiated,
                                                          exposureEV: Float(self.exposureEV), usmEnabled: self.usmEnabled, contrastGrade: self.contrastGrade, epoch: self.selectionEpoch)
                } else if directFullZoom {
                    gpu = await self.decode.gpuTextureFull(for: url, priority: .userInitiated,
                                                           exposureEV: Float(self.exposureEV), usmEnabled: self.usmEnabled, contrastGrade: self.contrastGrade, epoch: self.selectionEpoch)
                } else {
                    gpu = await self.decode.gpuTextureZoom(for: url, priority: .userInitiated,
                                                           exposureEV: Float(self.exposureEV), usmEnabled: self.usmEnabled, contrastGrade: self.contrastGrade, epoch: self.selectionEpoch)
                }
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000
                self.trace("select gpuTexDone \(url.lastPathComponent) \(Int(elapsedMs))ms")
                self.timingLog("bayer \(url.lastPathComponent) \(Int(elapsedMs))ms")
                guard gen == self.selectionGeneration, !Task.isCancelled else { return }
                if let gpu = gpu {
                    let w = Int(gpu.pixelSize.width)
                    let h = Int(gpu.pixelSize.height)
                    self.index = newIndex
                    self.selectionID += 1
                    self.loadExif(for: url, gen: gen)
                    self.currentImage = nil
                    self.currentFitImage = nil
                    self.currentGPUImage = selectFit ? nil : gpu
                    self.currentGPUFitImage = selectFit ? gpu : nil
                    self.histogram = gpu.histogram
                    self.imagePixelSize = gpu.pixelSize
                    self.isLoading = false
                    self.showLoadingBadge = false
                    self.isRawApplied = true
                    self.rawFullURL = directFullZoom ? url : nil
                    self.lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
                    self.presentedFrameCount += 1
                    let timing = elapsedMs < 40 ? "缓存命中" : String(format: "%.0f ms", elapsedMs)
                    self.statusText = "\(w) × \(h) · RAW 色彩 · \(timing)"
                    self.applyDebugZoomIfNeeded()
                    self.startPrefetch()
                    if directFullZoom {
                        // Already the final full-resolution GPU texture. After a short
                        // dwell in zoom, optionally warm the next photo's full texture
                        // (one neighbor only, memory-aware) so the next zoom step is instant.
                        self.scheduleIdleFullPrefetch()
                    } else if selectFit && !self.viewer.isFit {
                        self.ensureFullRawForCurrent()
                    } else if !selectFit {
                        // Held/rapid zoom: this 2048/2560px GPU RAW is a fast culling
                        // preview; render full-resolution RAW once the key settles.
                        self.scheduleRawSettle(gen: gen, url: url)
                    }
                } else {
                    self.index = newIndex
                    self.failDecode(url)
                }
            } else if useRaw {
                // RAW-first primary path: the embedded JPEG is never shown in RAW mode,
                // so there is no JPEG→RAW colour flash while stepping.
                let rawHalf = await self.decode.rawHalf(for: url, priority: .userInitiated)
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000
                self.trace("select rawHalfDone \(url.lastPathComponent) \(Int(elapsedMs))ms")
                guard gen == self.selectionGeneration, !Task.isCancelled else { return }
                if let rawHalf = rawHalf {
                    let fullW = rawHalf.width * 2
                    let fullH = rawHalf.height * 2
                    self.index = newIndex
                    self.selectionID += 1
                    self.loadExif(for: url, gen: gen)
                    self.currentImage = nil
                    self.currentFitImage = rawHalf
                    self.imagePixelSize = CGSize(width: fullW, height: fullH)
                    self.isLoading = false
                    self.showLoadingBadge = false
                    self.isRawApplied = true
                    self.rawFullURL = nil
                    self.lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
                    self.presentedFrameCount += 1
                    let timing = elapsedMs < 40 ? "缓存命中" : String(format: "%.0f ms", elapsedMs)
                    self.statusText = "\(fullW) × \(fullH) · RAW 色彩 · \(timing)"
                    self.applyDebugZoomIfNeeded()
                    if !self.viewer.isFit { self.ensureFullRawForCurrent() }
                    self.startPrefetch()
                } else {
                    self.index = newIndex
                    self.failDecode(url)
                }
            } else if useFastFit {
                let fast = await self.decode.fitPreview(for: url, priority: .userInitiated)
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000
                self.trace("select fitPreviewDone \(url.lastPathComponent) \(Int(elapsedMs))ms")
                self.timingLog("placeholder \(url.lastPathComponent) \(Int(elapsedMs))ms fitPreview")
                guard gen == self.selectionGeneration, !Task.isCancelled else { return }
                if let fast = fast {
                    let w = Int(fast.pixelSize.width)
                    let h = Int(fast.pixelSize.height)
                    self.index = newIndex
                    self.selectionID += 1
                    self.loadExif(for: url, gen: gen)
                    self.currentImage = nil
                    self.currentFitImage = fast.image
                    self.currentGPUImage = nil
                    self.currentGPUFitImage = nil
                    self.histogram = nil
                    self.imagePixelSize = fast.pixelSize
                    self.isLoading = false
                    self.showLoadingBadge = false
                    self.isRawApplied = false
                    self.rawFullURL = nil
                    self.lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
                    self.presentedFrameCount += 1
                    let timing = elapsedMs < 40 ? "缓存命中" : String(format: "%.0f ms", elapsedMs)
                    let rawOn = self.rawMode
                    let label = rawOn ? (self.fastPreviewActive ? "快速预览" : "预览") : nil
                    self.statusText = label.map { "\(w) × \(h) · \($0) · \(timing)" }
                        ?? "\(w) × \(h) · \(timing)"
                    self.applyDebugZoomIfNeeded()
                    self.startPrefetch()
                    if rawOn {
                        // Non-Bayer: a cached placeholder (fitPreview returned in <40ms)
                        // settles almost immediately so a cached Apple texture lands
                        // inside the <100ms cache-hit target; uncached RAF keeps the
                        // 260ms dwell. (A synchronous actor cache probe here stalled DNG
                        // scheduling in the v0.36 experiment, so use elapsed time instead.)
                        let settleDelay: UInt64 = (!GPURawRenderer.shared.supports(url) && elapsedMs < 40) ? 20 : 260
                        self.scheduleRawSettle(gen: gen, url: url, delayMs: settleDelay)
                    } else {
                        self.scheduleEmbeddedSettle(gen: gen, url: url)
                    }
                } else {
                    self.index = newIndex
                    self.failDecode(url)
                }
            } else if useZoomPreview {
                // While holding an arrow key in a zoomed view, use the tiny 2048px
                // preview (same as fit culling) so Core Animation uploads stay cheap;
                // a calm single zoom step gets a sharper 2560px preview. Either way
                // the settled frame is replaced by full RAW.
                let holdPreview = self.fastPreviewActive
                let preview = holdPreview
                    ? await self.decode.fitPreview(for: url, priority: .userInitiated)
                    : await self.decode.zoomPreview(for: url, priority: .userInitiated)
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000
                self.trace("select zoomPreviewDone \(url.lastPathComponent) \(Int(elapsedMs))ms")
                self.timingLog("placeholder \(url.lastPathComponent) \(Int(elapsedMs))ms zoomPreview")
                guard gen == self.selectionGeneration, !Task.isCancelled else { return }
                if let preview = preview {
                    let w = Int(preview.pixelSize.width)
                    let h = Int(preview.pixelSize.height)
                    self.index = newIndex
                    self.selectionID += 1
                    self.loadExif(for: url, gen: gen)
                    self.currentImage = preview.image
                    self.currentFitImage = nil
                    self.currentGPUImage = nil
                    self.currentGPUFitImage = nil
                    self.histogram = nil
                    self.imagePixelSize = preview.pixelSize
                    self.isLoading = false
                    self.showLoadingBadge = false
                    self.isRawApplied = false
                    self.rawFullURL = nil
                    self.lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
                    self.presentedFrameCount += 1
                    let timing = elapsedMs < 40 ? "缓存命中" : String(format: "%.0f ms", elapsedMs)
                    let label = self.rawMode ? (self.fastPreviewActive ? "快速预览" : "预览") : nil
                    self.statusText = label.map { "\(w) × \(h) · \($0) · \(timing)" }
                        ?? "\(w) × \(h) · \(timing)"
                    self.applyDebugZoomIfNeeded()
                    self.startPrefetch()
                    if self.rawMode {
                        self.scheduleRawSettle(gen: gen, url: url)
                    } else {
                        self.scheduleEmbeddedSettle(gen: gen, url: url)
                    }
                } else {
                    self.index = newIndex
                    self.failDecode(url)
                }
            } else {
                // JPEG preview path (JPG files, or RAW mode switched off).
                let bundle = await self.decode.images(for: url)
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000
                self.trace("select decodeDone \(url.lastPathComponent) \(Int(elapsedMs))ms")
                guard gen == self.selectionGeneration, !Task.isCancelled else { return }
                if let bundle = bundle {
                    let image = bundle.full
                    self.index = newIndex
                    self.selectionID += 1
                    self.loadExif(for: url, gen: gen)
                    self.currentImage = image
                    self.currentFitImage = bundle.fit
                    self.currentGPUImage = nil
                    self.currentGPUFitImage = nil
                    self.histogram = HistogramData.from(cgImage: image)
                    self.imagePixelSize = CGSize(width: image.width, height: image.height)
                    self.isLoading = false
                    self.showLoadingBadge = false
                    self.isRawApplied = false
                    self.rawFullURL = nil
                    self.lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
                    self.presentedFrameCount += 1
                    let timing = elapsedMs < 40 ? "缓存命中" : String(format: "%.0f ms", elapsedMs)
                    let fast = self.rawMode && isARW && self.fastPreviewActive
                    self.statusText = fast
                        ? "\(image.width) × \(image.height) · 快速预览 · \(timing)"
                        : "\(image.width) × \(image.height) · \(timing)"
                    self.applyDebugZoomIfNeeded()
                    self.startPrefetch()
                    if fast { self.scheduleRawSettle(gen: gen, url: url) }
                } else {
                    self.index = newIndex
                    self.failDecode(url)
                }
            }
        }
    }

    private func loadExif(for url: URL, gen: Int) {
        // Wait until rapid navigation pauses before touching ImageIO metadata; loading
        // EXIF for every held-key frame added dozens of ms of main-thread churn.
        exifTask?.cancel()
        exifTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard let self = self, !Task.isCancelled,
                  gen == self.selectionGeneration, self.currentURL == url else { return }
            let value = await self.exifService.exif(for: url)
            guard !Task.isCancelled, gen == self.selectionGeneration,
                  self.currentURL == url else { return }
            self.exif = value
            let flip = RAWFormats.isRAW(url) ? DecodeService.rawFlip(for: url) : 0
            let fp = await self.focusService.focus(for: url, flip: flip)
            guard !Task.isCancelled, gen == self.selectionGeneration,
                  self.currentURL == url else { return }
            self.focusPoint = fp
            self.handleApproxFocusNoticeIfNeeded(fp)
        }
    }

    /// One-time explanation the first time an uncalibrated Nikon AFPointsUsed grid is
    /// shown. Persisted in AppConfig so it won't repeat after relaunch.
    func handleApproxFocusNoticeIfNeeded(_ fp: FocusPoint?) {
        guard let fp = fp, fp.areaMode.localizedCaseInsensitiveContains("grid approx") else { return }
        let cfg = AppConfigStore.shared.config
        guard cfg.showApproxFocusGrid, !cfg.firstApproxFocusNoticeShown else { return }
        var updated = cfg
        updated.firstApproxFocusNoticeShown = true
        _ = AppConfigStore.shared.replace(with: updated)
        setTransferNotice("Nikon AFPointsUsed 为近似网格、尚未实拍校准，仅作参考；可在「配置」菜单关闭近似网格显示（真实 X/Y 对焦点不受影响）")
        objectWillChange.send()
    }

    private func applyDebugZoomIfNeeded() {
        if !didApplyDebugZoom, TestHooks.env(.zoomStart) == "actual" {
            didApplyDebugZoom = true
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 150_000_000)
                self?.viewer.actual()
            }
        }
    }

    private func failDecode(_ url: URL) {
        isLoading = false
        showLoadingBadge = false
        currentImage = nil
        currentFitImage = nil
        currentGPUImage = nil
        currentGPUFitImage = nil
        histogram = nil
        imagePixelSize = .zero
        statusText = ""
        message = "解码失败：\(url.lastPathComponent)"
    }

    /// Warm the unified buffer cache for upcoming ARW files. Reading a 68–100MB ARW
    /// from the external SSD costs ~0.1–0.15s; doing that sequentially inside LibRaw
    /// serialises disk I/O with CPU demosaic (≈5 fps). This I/O-only reader runs in the
    /// background while LibRaw decodes the current frame, so the next file is already
    /// in RAM when its turn comes (decode then ≈60–90ms). It never calls LibRaw.
    private func startFilePrefetch(around current: Int, forward: Bool) {
        filePrefetchTask?.cancel()
        filePrefetchTask = nil
        var targets: [URL] = []
        let offsets = forward ? [1, 2, 3, -1] : [-1, -2, -3, 1]
        for delta in offsets {
            let i = current + delta
            if files.indices.contains(i), RAWFormats.isRAW(files[i]) {
                targets.append(files[i])
            }
        }
        guard !targets.isEmpty else { return }
        let chunk = 4 * 1024 * 1024
        filePrefetchTask = Task.detached(priority: .utility) {
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
            defer { buffer.deallocate() }
            for url in targets {
                if Task.isCancelled { break }
                let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
                    guard let path = path else { return -1 }
                    return Darwin.open(path, O_RDONLY)
                }
                guard fd >= 0 else { continue }
                while !Task.isCancelled {
                    let n = Darwin.read(fd, buffer, chunk)
                    if n <= 0 { break }
                }
                Darwin.close(fd)
            }
        }
    }

    /// Quality-first display: non-Bayer fit (except linear DNG) waits for the final
    /// Apple RAW texture instead of flashing a different camera-JPEG placeholder.
    /// Neighbors prefetch final Apple textures so stepping stays responsive.
    private func shouldDirectFinalNonBayer(_ url: URL) -> Bool {
        // With Apple RAW as the default final color for all RAW, also show DNG's
        // first fit frame directly from Apple RAW instead of an embedded-JPEG
        // placeholder (prevents the Ricoh DNG color/sharpness jump at settle).
        AppConfigStore.shared.config.preferFinalNonBayer
            && !GPURawRenderer.shared.supports(url)
            && AppleRawRenderer.shared.supports(url)
    }

    /// Three parallel prefetch lanes: next, next2, next3, previous. Stale lanes are
    /// cancelled on every selection (latest-wins). Fit view prefetches 2048px embedded
    /// previews; manual zoom prefetches full embedded JPEGs (both via ImageIO, 3 lanes).
    /// Half/full RAW is only decoded for the settled frame, never for neighbours.
    /// Gate P2-1f: exclude NSPanel/popup/tooltip windows from the prefetch competition.
    private var visibleMainWindowCount: Int {
        NSApplication.shared.windows.filter {
            PrefetchWindowPolicy.isMainWindow(isPanel: $0 is NSPanel, isVisible: $0.isVisible,
                                               isMiniaturized: $0.isMiniaturized,
                                               isTitled: $0.styleMask.contains(.titled))
        }.count
    }

    private func startPrefetch() {
        prefetchTasks.forEach { $0.cancel() }
        prefetchTasks.removeAll()
        // P2-1c: inactive app windows must not run adjacent fit/zoom prefetch.
        // P2-1e: conservative same-process multi-window guard — without a reliable
        // window→AppState association, skip prefetch for ALL windows while more than
        // one visible window exists (background windows definitely do not prefetch;
        // key window also loses speculative prefetch as the safe tradeoff).
        guard PrefetchWindowPolicy.shouldPrefetch(appActive: NSApplication.shared.isActive,
                                                  mainWindowCount: visibleMainWindowCount) else { return }
        guard !files.isEmpty else { return }

        let current = index
        let gen = selectionGeneration
        let zoomed = !viewer.isFit
        let prefetchFitPreview = !zoomed || fastPreviewActive
        let prefetchGpuRaw = rawMode && GPURawRenderer.shared.isAvailable
        let prefetchAppleFinal = prefetchGpuRaw && (currentURL.map { shouldDirectFinalNonBayer($0) } ?? false)
        let prefetchEpoch = selectionEpoch
        let prefetchEV = Float(exposureEV)
        let prefetchUSM = usmEnabled
        let prefetchContrast = contrastGrade
        var targets: [URL] = []
        // Directional prefetch: the measured sweet spot is 3 ahead + 1 behind with
        // 3 parallel ImageIO preview decoders. Going deeper (10 ahead / 5 lanes) was
        // benchmarked and *slower* on CPU-decoded previews (fit 25 vs 30fps, zoom 21
        // vs 27fps): extra decoders starve the current frame of CPU/memory bandwidth.
        // FRV's deeper prefetch pays off because its decode/render is GPU-backed.
        // Caches are still enlarged so these prefetched previews survive longer.
        // GPU RAW is now the primary culling representation (FRV-style), so use a
        // deeper prefetch window there: 8 ahead + 1 behind, matching FRV's ~10-deep
        // RAW prefetch. Embedded-preview mode keeps the measured 3+1 optimum.
        let offsets: [Int]
        if prefetchAppleFinal {
            offsets = prefetchForward ? [1, 2, -1] : [-1, -2, 1]
        } else if prefetchGpuRaw {
            offsets = prefetchForward ? Array(1...8) + [-1] : Array((-8...(-1)).reversed()) + [1]
        } else {
            offsets = prefetchForward ? [1, 2, 3, -1] : [-1, -2, -3, 1]
        }
        for delta in offsets {
            let i = current + delta
            if files.indices.contains(i) { targets.append(files[i]) }
        }

        let defaultLanes = 3
        let laneCount = max(1, min(4, Int(TestHooks.env(.lanes) ?? "") ?? defaultLanes))
        for lane in 0..<laneCount {
            let laneTargets = targets.enumerated().compactMap { offset, element in
                offset % laneCount == lane ? element : nil
            }
            guard !laneTargets.isEmpty else { continue }
            let task = Task(priority: .utility) { [weak self] in
                guard let self = self else { return }
                for url in laneTargets {
                    if Task.isCancelled || gen != self.selectionGeneration { return }
                    if RAWFormats.isRAW(url) {
                        if prefetchGpuRaw && GPURawRenderer.shared.supports(url) {
                            if prefetchFitPreview {
                                _ = await self.decode.gpuTextureFit(for: url, priority: .utility, exposureEV: prefetchEV, usmEnabled: prefetchUSM, contrastGrade: prefetchContrast, epoch: prefetchEpoch)
                            } else {
                                _ = await self.decode.gpuTextureZoom(for: url, priority: .utility, exposureEV: prefetchEV, usmEnabled: prefetchUSM, contrastGrade: prefetchContrast, epoch: prefetchEpoch)
                            }
                        } else if prefetchAppleFinal && AppleRawRenderer.shared.supports(url) {
                            if prefetchFitPreview {
                                _ = await self.decode.gpuTextureFit(for: url, priority: .utility, exposureEV: prefetchEV, usmEnabled: prefetchUSM, contrastGrade: prefetchContrast, epoch: prefetchEpoch)
                            } else {
                                _ = await self.decode.gpuTextureZoom(for: url, priority: .utility, exposureEV: prefetchEV, usmEnabled: prefetchUSM, contrastGrade: prefetchContrast, epoch: prefetchEpoch)
                            }
                        } else if prefetchFitPreview {
                            _ = await self.decode.fitPreview(for: url, priority: .utility)
                        } else {
                            _ = await self.decode.zoomPreview(for: url, priority: .utility)
                        }
                    } else {
                        _ = await self.decode.images(for: url, priority: .utility)
                    }
                }
            }
            prefetchTasks.append(task)
        }
        scheduleFocusPrefetch(gen: gen)
    }

    /// Prefetch AF metadata for the next/previous photo after the current frame has
    /// settled, so zoomed switching can center on the focus point in the first paint.
    private func scheduleFocusPrefetch(gen: Int) {
        focusPrefetchTask?.cancel()
        focusPrefetchTask = nil
        guard !viewer.isFit, AppConfigStore.shared.config.followFocusWhenZoomed,
              !files.isEmpty else { return }
        let offsets = prefetchForward ? [1, 2, -1] : [-1, -2, 1]
        let urls = offsets.compactMap { delta -> URL? in
            let i = index + delta
            return files.indices.contains(i) ? files[i] : nil
        }
        guard !urls.isEmpty else { return }
        focusPrefetchTask = Task(priority: .utility) { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self = self, !Task.isCancelled else { return }
            for url in urls {
                guard !Task.isCancelled, gen == self.selectionGeneration else { return }
                let flip = RAWFormats.isRAW(url) ? DecodeService.rawFlip(for: url) : 0
                _ = await self.focusService.focus(for: url, flip: flip)
            }
        }
    }

    // MARK: - RAW mode switch / full-size RAW on zoom

    func setRawMode(_ enabled: Bool) {
        guard rawMode != enabled else { return }
        rawMode = enabled
        fastPreviewActive = false
        settleTask?.cancel()
        settleTask = nil
        filePrefetchTask?.cancel()
        filePrefetchTask = nil
        rawFullTask?.cancel()
        rawFullTask = nil
        rawFullURL = nil
        // Reload the current ARW through the new primary path (RAW half or embedded JPEG).
        if let url = currentURL, RAWFormats.isRAW(url) {
            select(index: index)
        }
    }

    private func handleZoomModeChange(isFit: Bool) {
        guard !isFit else { return }
        if rawMode && isRawApplied {
            ensureFullRawForCurrent()
            return
        }
        guard let url = currentURL, RAWFormats.isRAW(url) else { return }
        // Preview stage (or RAW off): show a sharp full-size embedded JPEG right away.
        ensureZoomPreviewForCurrent()
        if rawMode {
            // RAW on: after showing the sharp preview frame, render full RAW once.
            if fastPreviewActive {
                // Still holding an arrow key: don't start a 0.7s full-RAW decode in the
                // middle of culling; subsequent zoom-preview frames schedule a dwell-settle.
                settleTask?.cancel()
                settleTask = nil
            } else {
                settleTask?.cancel()
                scheduleRawSettle(gen: selectionGeneration, url: url, delayMs: 0)
            }
        } else {
            // Camera-look mode: after the fast preview, settle on the full-size
            // embedded camera JPEG (8640×5760) — the same camera-processed look
            // Quick Look shows, with real 100% detail instead of an upscaled 2560px preview.
            scheduleEmbeddedSettle(gen: selectionGeneration, url: url, delayMs: 80)
        }
    }

    private func ensureZoomPreviewForCurrent() {
        guard let url = currentURL, RAWFormats.isRAW(url),
              !isRawApplied, currentImage == nil, currentGPUImage == nil, currentGPUFitImage == nil else { return }
        let gen = selectionGeneration
        fullPreviewTask?.cancel()
        fullPreviewTask = Task { [weak self] in
            guard let self = self else { return }
            let preview = await self.decode.zoomPreview(for: url, priority: .userInitiated)
            guard let preview = preview else { return }
            guard !Task.isCancelled, gen == self.selectionGeneration,
                  self.currentURL == url, !self.isRawApplied, !self.viewer.isFit else { return }
            self.currentImage = preview.image
            self.currentGPUImage = nil
            self.currentGPUFitImage = nil
            self.imagePixelSize = preview.pixelSize
        }
    }

    /// Camera-look mode (RAW 精解 OFF): replace the fast 2048/2560 preview by the
    /// full-resolution embedded camera JPEG once navigation pauses. This gives Quick
    /// Look-like camera colour + sharpness without touching GPU RAW (which is the
    /// accurate RAW rendering available with RAW 精解 ON).
    private func scheduleEmbeddedSettle(gen: Int, url: URL, delayMs: UInt64 = 260) {
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            guard let self = self else { return }
            if delayMs > 0 {
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
                if Task.isCancelled { return }
            }
            guard !Task.isCancelled, gen == self.selectionGeneration,
                  self.currentURL == url, !self.rawMode else { return }
            let bundle = await self.decode.images(for: url, priority: .userInitiated)
            guard let bundle = bundle, !Task.isCancelled,
                  gen == self.selectionGeneration, self.currentURL == url,
                  !self.rawMode else { return }
            self.currentImage = nil
            self.currentFitImage = bundle.full
            self.currentGPUImage = nil
            self.currentGPUFitImage = nil
            self.histogram = HistogramData.from(cgImage: bundle.full)
            self.imagePixelSize = CGSize(width: bundle.full.width, height: bundle.full.height)
            self.isLoading = false
            self.showLoadingBadge = false
            self.isRawApplied = false
            self.rawFullURL = nil
            self.fastPreviewActive = false
            self.statusText = "\(bundle.full.width) × \(bundle.full.height) · 相机 JPEG"
            self.trace("embeddedSettle \(url.lastPathComponent) \(bundle.full.width)x\(bundle.full.height)")
            self.startPrefetch()
        }
    }

    /// After the last fast-preview frame, wait a short dwell (so key-repeat keeps
    /// showing preview only), then decode half RAW for that frame and swap it in.
    /// The whole frame swaps once, in RAW colours; the next single step takes the
    /// pure-RAW path again (fastPreviewActive becomes false when the swap lands).
    private func scheduleRawSettle(gen: Int, url: URL, delayMs: UInt64 = 260) {
        settleTask?.cancel()
        let epoch = selectionEpoch
        settleTask = Task { [weak self] in
            guard let self = self else { return }
            if delayMs > 0 {
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
                if Task.isCancelled { return }
            }
            guard !Task.isCancelled, gen == self.selectionGeneration, self.currentURL == url,
                  self.rawMode else { return }
            if self.viewer.isFit {
                if !GPURawRenderer.shared.supports(url), AppleRawRenderer.shared.supports(url) {
                    // Non-Bayer: the placeholder (embedded JPEG / tiny DNG thumb) is
                    // already on screen. Upgrade to the Apple RAW texture in the
                    // background; never block the first paint on CIRAWFilter.
                    self.timingLog("apple settle start \(url.lastPathComponent) elapsed=\(Int((CFAbsoluteTimeGetCurrent() - self.selectionStartedAt) * 1000))ms")
                    if let gpu = await self.decode.gpuTextureFit(for: url, priority: .userInitiated,
                                                                  exposureEV: Float(self.exposureEV), usmEnabled: self.usmEnabled, contrastGrade: self.contrastGrade, epoch: epoch) {
                        guard !Task.isCancelled, gen == self.selectionGeneration,
                              self.currentURL == url, self.rawMode else { return }
                        self.applyFitGPUTexture(gpu, url: url, apple: true)
                        return
                    }
                } else if let gpu = await self.decode.gpuRawFit(for: url, priority: .userInitiated) {
                    guard !Task.isCancelled, gen == self.selectionGeneration,
                          self.currentURL == url, self.rawMode else { return }
                    self.applyGPUPreview(gpu, url: url)
                    return
                }
                let rawHalf = await self.decode.rawHalf(for: url, priority: .userInitiated)
                guard let rawHalf = rawHalf else {
                    if !Task.isCancelled, gen == self.selectionGeneration, self.currentURL == url {
                        self.markPreviewOnlyAfterRawFailure(url: url)
                    }
                    return
                }
                guard !Task.isCancelled, gen == self.selectionGeneration,
                      self.currentURL == url, self.rawMode else { return }
                self.applyRawHalf(rawHalf, url: url)
            } else {
                if let gpu = await self.decode.gpuTextureFull(for: url, priority: .userInitiated,
                                                              exposureEV: Float(self.exposureEV), usmEnabled: self.usmEnabled, contrastGrade: self.contrastGrade, epoch: epoch) {
                    guard !Task.isCancelled, gen == self.selectionGeneration,
                          self.currentURL == url, self.rawMode else { return }
                    self.applyFullGPUTexture(gpu, url: url)
                    return
                }
                if let gpu = await self.decode.gpuRawFull(for: url, priority: .userInitiated) {
                    guard !Task.isCancelled, gen == self.selectionGeneration,
                          self.currentURL == url, self.rawMode else { return }
                    self.applyFullRaw(gpu.image, url: url)
                    return
                }
                let raw = await Task.detached(priority: .userInitiated) {
                    DecodeService.decodeRawFull(url)
                }.value
                guard let raw = raw else {
                    if !Task.isCancelled, gen == self.selectionGeneration, self.currentURL == url {
                        self.markPreviewOnlyAfterRawFailure(url: url)
                    }
                    return
                }
                guard !Task.isCancelled, gen == self.selectionGeneration,
                      self.currentURL == url, self.rawMode else { return }
                self.applyFullRaw(raw, url: url)
            }
        }
    }

    /// Gate4D: for a nonstandard RAW with neither GPU nor Apple RAW, CPU LibRaw is a
    /// real fallback but must not be advertised as the normal "RAW 色彩" success path.
    private func cpuFallbackLabel(_ url: URL) -> String {
        guard let info = DecodeService.rawInspection(url) else { return "RAW 色彩" }
        return RawFallbackStatus.cpuLabel(
            calibrated: CameraExposureProfile.calibrated(forMake: info.make, model: info.model) != nil,
            gpuBlocked: CameraExposureProfile.isGPUBlocked(make: info.make, model: info.model),
            appleSupported: AppleRawRenderer.shared.supports(url)
        )
    }

    /// Gate6B: Apple RAW failed and CPU also produced nothing: the embedded preview
    /// is still on screen, but the status must not pretend a high-quality RAW succeeded.
    private func markPreviewOnlyAfterRawFailure(url: URL) {
        guard currentURL == url, !isRawApplied, currentGPUImage == nil, currentGPUFitImage == nil else { return }
        isLoading = false
        showLoadingBadge = false
        let w = Int(imagePixelSize.width), h = Int(imagePixelSize.height)
        statusText = RawFallbackStatus.previewOnlyLabel(width: w, height: h, appleSupported: AppleRawRenderer.shared.supports(url))
    }

    private func applyRawHalf(_ rawHalf: CGImage, url: URL) {
        let fullW = rawHalf.width * 2
        let fullH = rawHalf.height * 2
        currentImage = nil
        currentFitImage = rawHalf
        currentGPUImage = nil
        currentGPUFitImage = nil
        histogram = HistogramData.from(cgImage: rawHalf)
        imagePixelSize = CGSize(width: fullW, height: fullH)
        isLoading = false
        showLoadingBadge = false
        isRawApplied = true
        rawFullURL = nil
        fastPreviewActive = false
        lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
        statusText = "\(fullW) × \(fullH) · \(cpuFallbackLabel(url))"
        if !viewer.isFit { ensureFullRawForCurrent() }
        startPrefetch()
    }

    /// Settled fit frame rendered by Metal from the Bayer plane (real RAW colour).
    private func applyGPUPreview(_ preview: FastFitPreview, url: URL) {
        currentImage = nil
        currentFitImage = preview.image
        currentGPUImage = nil
        currentGPUFitImage = nil
        histogram = HistogramData.from(cgImage: preview.image)
        imagePixelSize = preview.pixelSize
        isLoading = false
        showLoadingBadge = false
        isRawApplied = true
        rawFullURL = nil
        fastPreviewActive = false
        lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
        let w = Int(preview.pixelSize.width)
        let h = Int(preview.pixelSize.height)
        statusText = "\(w) × \(h) · RAW 色彩"
        if !viewer.isFit { ensureFullRawForCurrent() }
        startPrefetch()
    }

    /// Quality-first zoom frame for non-Bayer RAW: final 2560px Apple texture shown
    /// immediately, then full RAW settles quietly (no embedded JPEG flash).
    private func applyZoomGPUTexture(_ texture: GPURawTexture, url: URL) {
        currentImage = nil
        currentFitImage = nil
        currentGPUImage = texture
        currentGPUFitImage = nil
        histogram = texture.histogram
        imagePixelSize = texture.pixelSize
        isLoading = false
        showLoadingBadge = false
        isRawApplied = true
        rawFullURL = nil
        fastPreviewActive = false
        lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
        presentedFrameCount += 1
        let w = Int(texture.pixelSize.width)
        let h = Int(texture.pixelSize.height)
        statusText = "\(w) × \(h) · RAW 色彩 · Apple RAW"
        timingLog("apple zoom final \(url.lastPathComponent) \(Int((CFAbsoluteTimeGetCurrent() - selectionStartedAt) * 1000))ms \(w)x\(h)")
        startPrefetch()
        // Phase 3: wait for zoom to settle before issuing Apple full (was 260ms).
        scheduleRawSettle(gen: selectionGeneration, url: url, delayMs: 380)
    }

    /// Final fit frame for non-Bayer RAW, decoded by Apple Core Image RAW in the
    /// background and presented through the same CAMetalLayer path as Bayer RAW.
    private func applyFitGPUTexture(_ texture: GPURawTexture, url: URL, apple: Bool) {
        currentImage = nil
        currentFitImage = nil
        currentGPUImage = nil
        currentGPUFitImage = texture
        histogram = texture.histogram
        imagePixelSize = texture.pixelSize
        isLoading = false
        showLoadingBadge = false
        isRawApplied = true
        rawFullURL = nil
        rawFullTask?.cancel()
        rawFullTask = nil
        fastPreviewActive = false
        lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
        presentedFrameCount += 1
        let w = Int(texture.pixelSize.width)
        let h = Int(texture.pixelSize.height)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - selectionStartedAt) * 1000
        statusText = "\(w) × \(h) · RAW 色彩" + (apple ? " · Apple RAW" : "")
        timingLog("apple final \(url.lastPathComponent) \(Int(elapsedMs))ms \(w)x\(h)")
        if !viewer.isFit { ensureFullRawForCurrent() }
        fullPrefetchTask?.cancel()
        fullPrefetchTask = nil
        startPrefetch()
    }

    private var timingLoggingEnabled: Bool {
        let env = ProcessInfo.processInfo.environment
        return TestHooks.env(.gpuTiming) == "1" || env["FRAMEPICK_TIMING"] == "1"
    }

    private func timingLog(_ message: String) {
        guard timingLoggingEnabled else { return }
        FileHandle.standardError.write("TIMING \(message)\n".data(using: .utf8)!)
    }

    private func applyFullRaw(_ raw: CGImage, url: URL) {
        currentImage = raw
        currentFitImage = nil
        currentGPUImage = nil
        currentGPUFitImage = nil
        histogram = HistogramData.from(cgImage: raw)
        imagePixelSize = CGSize(width: raw.width, height: raw.height)
        isLoading = false
        showLoadingBadge = false
        isRawApplied = true
        rawFullURL = url
        fastPreviewActive = false
        rawFullTask?.cancel()
        rawFullTask = nil
        lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
        statusText = "\(raw.width) × \(raw.height) · \(cpuFallbackLabel(url))"
        startPrefetch()
    }

    /// Full-resolution GPU RAW texture for the settled 100%/zoomed frame — stays on
    /// the GPU and is presented directly by PhotoNSView's CAMetalLayer.
    private func applyFullGPUTexture(_ texture: GPURawTexture, url: URL) {
        currentImage = nil
        currentFitImage = nil
        currentGPUImage = texture
        currentGPUFitImage = nil
        histogram = texture.histogram
        imagePixelSize = texture.pixelSize
        isLoading = false
        showLoadingBadge = false
        isRawApplied = true
        rawFullURL = url
        fastPreviewActive = false
        rawFullTask?.cancel()
        rawFullTask = nil
        lastFramePresentedAt = CFAbsoluteTimeGetCurrent()
        let w = Int(texture.pixelSize.width)
        let h = Int(texture.pixelSize.height)
        statusText = "\(w) × \(h) · RAW 色彩"
        startPrefetch()
        scheduleIdleFullPrefetch()
    }

    /// After a zoom frame settles, optionally warm only the next neighbor's full GPU RAW
    /// texture after a 500ms dwell. Memory-aware (>=16GB RAM), Bayer-only, cancellable;
    /// rapid navigation cancels it, and no deep full-texture prefetch is done.
    private func scheduleIdleFullPrefetch() {
        fullPrefetchTask?.cancel()
        fullPrefetchTask = nil
        guard rawMode, !viewer.isFit, NSApplication.shared.isActive,
              PrefetchWindowPolicy.shouldPrefetch(appActive: true, mainWindowCount: visibleMainWindowCount),
              AppConfigStore.shared.config.preferFinalNonBayer,
              ProcessInfo.processInfo.physicalMemory >= 16 * 1024 * 1024 * 1024,
              GPURawRenderer.shared.isAvailable,
              let current = currentURL,
              GPURawRenderer.shared.supports(current) else { return }
        let direction = prefetchForward ? 1 : -1
        let target = index + direction
        guard files.indices.contains(target) else { return }
        let nextURL = files[target]
        guard GPURawRenderer.shared.supports(nextURL) else { return }
        let gen = selectionGeneration
        let epoch = selectionEpoch
        let ev = Float(exposureEV), usm = usmEnabled, contrast = contrastGrade
        fullPrefetchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self = self else { return }
            guard gen == self.selectionGeneration, !self.viewer.isFit, self.rawMode,
                  self.currentURL?.path == current.path else { return }
            _ = await self.decode.gpuTextureFull(for: nextURL, priority: .utility,
                                                 exposureEV: ev, usmEnabled: usm, contrastGrade: contrast, epoch: epoch)
        }
    }

    /// Full-size RAW render only for manual zoom (100% etc). At fit the display uses
    /// `currentFitImage` (half-size RAW). While this decodes, PhotoCanvasView shows the
    /// half-size RAW upscaled — same colour, just softer until the full render lands.
    private func ensureFullRawForCurrent() {
        guard rawMode, isRawApplied, let url = currentURL else { return }
        if rawFullURL == url { return }
        rawFullTask?.cancel()
        // Gate P2-1f: large full render is on-demand; show a truthful status while it
        // runs (only >50MP, so existing screenshot baselines/status text are unaffected).
        if imagePixelSize.width * imagePixelSize.height > 50_000_000, !viewer.isFit {
            statusText = "\(Int(imagePixelSize.width)) × \(Int(imagePixelSize.height)) · 正在生成 full"
        }
        let gen = selectionGeneration
        let epoch = selectionEpoch
        rawFullTask = Task { [weak self] in
            guard let self = self else { return }
            if let gpu = await self.decode.gpuTextureFull(for: url, priority: .userInitiated,
                                                          exposureEV: Float(self.exposureEV), usmEnabled: self.usmEnabled, contrastGrade: self.contrastGrade, epoch: epoch) {
                guard !Task.isCancelled, gen == self.selectionGeneration,
                      self.currentURL == url, self.rawMode else { return }
                self.applyFullGPUTexture(gpu, url: url)
                return
            }
            if let gpu = await self.decode.gpuRawFull(for: url, priority: .userInitiated) {
                guard !Task.isCancelled, gen == self.selectionGeneration,
                      self.currentURL == url, self.rawMode else { return }
                self.applyFullRaw(gpu.image, url: url)
                return
            }
            let raw = await Task.detached(priority: .utility) {
                DecodeService.decodeRawFull(url)
            }.value
            guard let raw = raw else { return }
            guard !Task.isCancelled, gen == self.selectionGeneration,
                  self.currentURL == url, self.rawMode else { return }
            self.applyFullRaw(raw, url: url)
        }
    }

    // MARK: - Filmstrip thumbnails (lazy)

    func thumbnail(for url: URL, maxPixel: Int = 360) async -> CGImage? {
        await thumbnailService.thumbnail(for: url, maxPixel: maxPixel)
    }

    // MARK: - Finder integration

    func revealCurrentInFinder() {
        guard let url = currentURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func revealFolderInFinder() {
        guard let url = folderURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Development self-test

    func trace(_ message: String) {
        guard TestHooks.env(.trace) == "1" else { return }
        let t = CFAbsoluteTimeGetCurrent().truncatingRemainder(dividingBy: 1000) * 1000
        let line = String(format: "TRACE %.1f %@\n", t, TestHooks.sanitizeTrace(message))
        FileHandle.standardError.write(line.data(using: .utf8)!)
    }


}
