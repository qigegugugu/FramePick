# mac-bird-cull（自用 Mac 鸟片选片器）

## 2026-12-18 M0 解码速度基准

机器：MacBook Air M5 / 16GB / macOS 27.2.1 / Xcode 27.2 / Swift 6.4.2；ARM64。

依赖：`brew install libraw`（0.22.3，Homebrew 官方 formula；回滚 `brew uninstall libraw`）。

### 目录

- `bench/bench_imageio.swift` — ImageIO 第一版（同 source 重复→有缓存假快，保留作记录）
- `bench/bench_imageio2.swift` — ImageIO 正式版（每次新建 source + 强制全像素）
- `bench/bench_libraw.cpp` — LibRaw：thumb、half（AHD/linear）、full（linear/AHD）
- `bench/extract_thumb.cpp` — 从 ARW 取出内嵌 JPEG 到 `bench/previews/`
- `bench/samples.tsv` — 6 个样本（3×A1，3×A7C2）
- `bench/results/*.tsv` — 原始结果
- `bench/run_bench.sh` — 复现脚本

### 复现

```bash
cd bench
swiftc -O bench_imageio2.swift -o bench_imageio2
clang++ -O2 -std=c++17 bench_libraw.cpp -I/opt/homebrew/include -L/opt/homebrew/lib -lraw -Wl,-rpath,/opt/homebrew/lib -o bench_libraw
clang++ -O2 -std=c++17 extract_thumb.cpp -I/opt/homebrew/include -L/opt/homebrew/lib -lraw -Wl,-rpath,/opt/homebrew/lib -o extract_thumb
./run_bench.sh
```

### 结论摘要（中位数）

| 路径 | A1 (50MP, 101MB) | A7C II (33MP, 65MB) |
|---|---|---|
| LibRaw unpack_thumb 取内嵌全尺寸 JPEG | 6.1 ms（8640×5760, 5.1MB） | 1.9 ms（7008×4672, 2.0MB） |
| 内嵌 JPEG → CGImage 绘制 RGBA8 | 89.9 ms | 57.8 ms |
| LibRaw 半尺寸 AHD | 91.0 ms（4330×2892） | 60.7 ms（3514×2344） |
| LibRaw 全尺寸 linear | 454.8 ms | 313.2 ms |
| LibRaw 全尺寸 AHD | 671.0 ms | 372.9 ms |
| ImageIO 系统 RAW 全尺寸（copy） | 703.2 ms（16-bit RGBA 398MB） | 489.5 ms |
| ImageIO 2048 预览 | 240.6 ms | 223.1 ms |

关键决定：RAW 用 LibRaw；先显示内嵌全尺寸 JPEG（约 0.06–0.10s），后台再半尺寸 AHD；全尺寸 AHD 按需。ImageIO 只用于 JPEG 解码。

报告：`05_输出/2026-12-18_索尼ARW_Mac解码速度基准_v1.md`

待补：A7R III（R3）ARW 样本；本机未找到。

## 2026-12-18 MVP 骨架（v0.1）

- 工程：SwiftPM（macOS 14+，arm64），SwiftUI + AppKit `NSView` 自绘 + C 桥接 LibRaw；无 Xcode 工程文件，`scripts/build_app.sh` 构建 `build/YuZe.app`。
- 源码：`Sources/YuZe/*.swift`、`Sources/CLibRaw/*`；App 启动可接文件夹参数或 `YUZE_FOLDER` 环境变量。
- 已实现：文件夹扫描（ARW/JPG/JPEG，自然排序）、LibRaw 内嵌全尺寸 JPEG 解码、预取（下一张→下下张→上一张）、NSCache 内存缓存（~1.1GB）、适应/100% 切换（Z/双击/按钮）、100% 拖拽平移、滚轮（适应切图/100%平移）、捏合切换、窗口隐藏标题栏深色界面。
- 修复记录：100% 模式下 NSView 图层未裁剪会盖住顶部工具栏 → 加 `layer?.masksToBounds = true` + `ctx.clip(to: bounds)` 后恢复正常（见 docs/screenshot-100.png）。
- 自测入口：`YUZE_AUTOTEST=N [YUZE_AUTOTEST_PAUSE=ms] YUZE_FOLDER=<dir> build/YuZe.app/Contents/MacOS/YuZe`；`YUZE_ZOOM=actual` 可在首次加载后进入 100% 便于截图验证。
- 自测数据（内置盘 /tmp 副本）：首张 A1 107 ms（冷启动首次曾 230ms）；连续快切无等待 97–141 ms/张；每张停 500 ms 等预取后切图 UI 总响应 16–59 ms（解码 9–13 ms）。与基准结论一致。
- 截图：`docs/screenshot-fit.png`、`docs/screenshot-100.png`。
- 未完成/下一步：XMP 星级/色标/拒绝 + 过滤、废纸篓删除+撤回、复制/移动留用到目标文件夹（带 XMP）、胶片条/缩略图缓存、Tier1 半尺寸 RAW / Tier2 全尺寸 RAW 开关、EXIF/连拍分组/双图对比、图标打磨。
- 权限注意：首次访问外接 <external> 时 macOS 弹“YuZe 想访问可移除宗卷上的文件”，需用户点允许；测试时未替用户点（系统权限弹窗只由用户回答），故改把 5 个样本复制到内置 `/tmp/yuze_samples` 验证界面。

## 2026-12-18 v0.2：调度升级 + 连续缩放 + RAW 精解 + 胶片条 + 目录菜单

### 新增/改动
- `DecodeService`：NSCache 换为严格 LRU（物理内存/12，夹在 768MB–2GB；最多 6 张）；仍用 in-flight 去重；增加 `decodeRawFull`（LibRaw 全尺寸 AHD → RGBA8 → CGImage）；`cb_decode_raw` C 接口（Camera WB / sRGB / 8-bit；支持 half_size、user_qual）。
- `AppState`：三泳道并行预取（目标顺序 next, next2, next3, prev；lane0 next；lane1 next2；lane2 next3→prev）；每次选图取消旧泳道（latest-wins）；当前图/预取共享 in-flight；250ms 停留后自动 RAW 精解（可开关；切图/关开关即取消；过期结果不应用）；打开文件夹改 async 扫描 files+subfolders；最近目录（UserDefaults 最多 8 个）；父目录；Finder 定位；`YUZE_AUTOTEST_ZOOM`、`YUZE_ZOOM_START=actual`、`YUZE_RAW=0/1` 调试入口；selftest 在 AUTOTEST 下默认关闭 RAW，`YUZE_RAW=1` 可测 RAW。
- `ThumbnailService`：ImageIO embedded thumbnail（maxPixel 360）→ 内存缓存 500 张、in-flight 去重。
- `PhotoCanvasView`：缩放从 fit/100% 二态改为连续 `manualRatio`（设备像素/图像像素，范围 fit…400%），`ViewerController`（ObservableObject）给工具栏提供 zoomIn/out/fit/actual 与 `%` 标签；⌘滚轮 / 捏合以指针为锚点；双击以点击点为锚点切 100%；`0/1/Z/+/-`；平移在手动倍率下可用；保留切图中心与倍率；修复工具栏「适应」重复显示（标签改为百分比）。
- `ContentView`：顶部新增 上级按钮、目录菜单（上级/子文件夹/最近/ Finder）、RAW 开关、缩放控件（− % + 适应 100%）；底部新增胶片条（LazyHStack + ScrollViewReader 自动居中 + 当前蓝框）；状态栏 Finder 按钮与快捷键提示；空状态显示最近目录；v0.2。
- Info.plist 版本 0.2.0(2)。

### 验证
- 编译通过（swift build -c release），ad-hoc 签名的 build/YuZe.app 正常启动；窗口截图 `docs/screenshot-fit.png`（RAW 精解后）与 `docs/screenshot-100.png`（100%）。
- `YUZE_AUTOTEST_ZOOM=1` 输出：zoom-in 26% fit=false actual=false → zoom-actual 100% actual=true → zoom-out 80% → zoom-fit 20% fit=true（当时窗口 fit 20%）。
- RAW：`YUZE_AUTOTEST=0 YUZE_RAW=1` → first 8640×5760 130ms → raw-status 8660×5784 · RAW 精解。
- 外部 <external> 2026.11.29观鸟（161 ARW，RAW 关闭）：
  - 首张 138–155ms（该轮）；内部 /tmp 样片 106–130ms。
  - 3 泳道突发 10 步两轮：中位数 103.5 / 107.5 ms/张，命中缓存 12–52ms，最慢 277ms；平均约 103–111ms。
  - pause=100ms：单步总响应 44–70ms；pause=300ms：15–75ms（含主线程调度）。
- 先前 2 泳道结果：burst 8–242ms（第一跳 200ms 左右，随后多命中缓存）；pause 400ms 27–57ms。
- 修复：C 结构体 int 字段在 Swift 为 Int32，CGImage 初始化前需转 Int。

### 待做
XMP 星级/色标/拒绝 + 过滤；废纸篓删除+撤回；复制/移动留用到目标文件夹；EXIF/连拍分组/双图对比；Metal/mipmap 显示层；半尺寸 RAW 档；缩略图后台降优先级。

## 2026-12-18 v0.3：触控板 / 无闪切图 / RAW 曝光 / 按帧连播

### 问题 → 根因 → 修复
1. **触控板移动方向不对**：`scrollWheel` 的两个轴符号反了；且适应模式下触控板双指滚动会切图（误触）。改为：手动倍率下 `center.x -= Δx/ppp; center.y += Δy/ppp`（照片跟手）；适应模式下 `hasPreciseScrollingDeltas` 的双指滚动直接忽略，只有离散鼠标滚轮切图。
2. **切图出现“读取中”遮罩**：`select()` 同步把 `currentImage=nil` 再异步加载，即使缓存命中也至少闪一帧空白+徽标。改为：选图不清空当前画面，加载完成直接替换（旧图保留到新图就绪）；失败才清空；`statusText` 不清空。底部状态只有在无图时显示 loading。
3. **RAW 精解曝光不对**：LibRaw 默认 `no_auto_bright=0` + gamma(0.45,4.5) + bright=1 → 每张按直方图自动提亮（A1 样本均值 luma 116 vs 预览 100.6；C2 122 vs 109.5），所以切精解时亮度/反差跳变。改为 `no_auto_bright=1`, `bright=2.1`, `gamma=1/2.4,12.92` → A1 平均 100–103、C2 ≈100–104（各自预览 100.6/109.5），固定曝光、逐张一致、不再 auto-bright；仍与机内色调有差异（仅用于真实 RAW 解像查细节）。**默认 rawMode=false**（可通过工具栏开关或 `YUZE_RAW=1`）。
4. **长按方向键不是连续播放**：原来每个 keyDown repeat 都立刻 `select`+清屏+取消上一任务，按得比解码快时 index 已跑到末尾，中间帧都不显示。新增按帧泵：`step(delta,isRepeat:)` 累加 `pendingSteps`（重复事件只保留 1 帧方向，离散轻点逐次累计）；`runNavigationPump` 等 `isLoading=false` → 至少距上一帧 1/30s → 推进 1 张。NSView 传 `event.isARepeat`；滚轮传 false；胶片条点击走 `jumpTo`（清空 pending）。selftest 等待 `pendingSteps==0 && !isLoading`。
   - 长按模拟（每 30ms 发 repeat，持续 2s，外接 <external>）：A1 **23 帧/2063ms=11.1fps**（0→23）；A7C II 文件夹 **33 帧/2055ms=16.1fps**（0→33）。逐帧显示，无遮罩。
   - selftest 10 步（逐张等待的保守口径）：首步 174–255ms；后续多数 36–97ms（中位 ~80ms）。比 v0.2 的 104–108ms 好一些，且每帧真正可见。
5. **显示层优化**（为连播铺路）：CPU `draw(_:)` 每次重绘 50MP → 换成 Core Animation 图层（GPU 合成）；预览改为双尺寸包 `PreviewBundle{full, fit(3072px)}`，适应模式只换 fit 图（assign 50MP CGImage 给 layer 会阻塞主线程约 60ms，fit 图约 18ms）。DecodeService 缓存双尺寸包；预算 physical/10=1.6GB（16GB机）上限 6 个包；makeBundle 并行解 full+fit（共享一次 LibRaw 抽出的内嵌 JPEG Data）；`images(for:priority:)` 替代旧 `image(for:)`。AppState 新增 `currentFitImage`；PhotoCanvasView.setImage 接收 fitImage，几何仍用 full 尺寸，层 contents 在 fit 时用 fit 图、手动倍率时切 full 图。
   - 顺带修了 3 泳道实际上被 `offset % 2 == lane` 限制成 2 泳道的 bug（改为 `% 3`）。
   - 去掉胶片条滚动动画；可用 `YUZE_NO_FILM=1` 调试隐藏胶片条（不是瓶颈）。
   - 保留 `YUZE_TRACE=1` 跟踪（pump/select/DecodeService 计时），默认不输出。

### 验证
- `swift build -c release` 通过；`./scripts/build_app.sh` 生成 v0.3.0 (3)。
- 截图：`docs/screenshot-fit.png`（fit、20%、RAW 关、新 GPU 层）、`screenshot-100.png`（100%）、`screenshot-raw.png`（RAW 精解开启、新曝光，状态 8660×5784 · RAW 精解）。
- 缩放状态：`YUZE_AUTOTEST_ZOOM=1` 仍输出 26%→100%→80%→fit 20%。
- `YUZE_AUTOTEST_HOLD=2000` 两次 A1：21/22 帧≈10.1/10.3 fps（v0.3 中途）；最终 3 泳道一跑：23 帧 11.1 fps；A7C II 33 帧 16.1 fps。
- RAW 精解自动应用状态：`YUZE_AUTOTEST=0 YUZE_RAW=1` → 8660×5784 · RAW 精解；默认不自动（rawMode=false）。
- 触控板/键盘方向无法用脚本真实按键测（CUA 权限未获准），逻辑已按 NSEvent 语义修正，待用户实机确认。

### 待做
XMP 星级/色标/拒绝+过滤；废纸篓删除+撤回；复制/移动留用到目标文件夹；EXIF/连拍分组/双图对比；进一步 RAW/JPEG 色彩对齐或半尺寸 RAW fit 预设。

## 2026-12-18 v0.4：Logo / App 图标 / 空状态

- 设计：深墨蓝→青绿渐变圆角方底（superellipse n=5，824/1024 安全边距，macOS 风格透明边+柔和投影）；中央金色羽毛（沿轴橙金→奶油渐变、弯曲羽轴、细羽枝刻线、两侧羽片裂口）；四周浅冰蓝对焦取景框（四角）；右上小星代表“择出最好的一张”；背景淡镜头环+暖色晨光晕。
- 资产：`scripts/make_icon.py`（Pillow+numpy，2×超采样 2048→1024 LANCZOS）→ `docs/logo.png`、`Resources/AppIcon-1024.png`、`Resources/AppIcon.iconset/`、`Resources/AppIcon.icns`（iconutil，含 16–1024 全部 1x/2x 槽）。
- 集成：`Resources/Info.plist` 增加 `CFBundleIconFile=AppIcon`；`scripts/build_app.sh` 复制 icns 到 `Contents/Resources/AppIcon.icns`；`ContentView` 空状态用 `Image(nsImage: NSApp.applicationIconImage)` 代替旧 SF Symbol `bird`；版本号 0.4.0(4)。系统 `NSWorkspace.shared.icon(forFile:)` 已验证读到含 16–1024 各尺寸的新图标（macOS 27 对 legacy icns 会在系统级加一层玻璃底板，其他第三方应用同样如此；空状态内显示的是原始方图标）。
- 截图：`docs/logo.png`、`docs/screenshot-empty.png`。重生成：`"$(python) scripts/make_icon.py"`（需 Pillow + numpy；用 DSH 自带 python）。
- 备注：若想改风格（衣色、去掉星、换羽毛/鸟剪影等），改 `scripts/make_icon.py` 参数重跑即可。

## 2026-12-18 v0.5：窗口行为 + 打星 + 左侧文件夹目录树

### 修复/新增
1. **窗口顶栏**：`WindowDragArea`（NSViewRepresentable，背景 NSView）——单击空白拖动 `window.performDrag(with:)`；双击 `window.performZoom(nil)`（系统原生最大化/还原）。`WindowDragNSView` 覆盖整条顶栏背景，按钮仍在 SwiftUI 层。
2. **红叉后残留 Dock 点不开**：`YuZeApp` 加 `@NSApplicationDelegateAdaptor(AppDelegate.self)`；`applicationShouldTerminateAfterLastWindowClosed=true` → 关闭最后窗口退出 App；`applicationShouldHandleReopen` → 无可见窗口时恢复。`bootstrap()` 无参数启动自动打开最近目录（`YUZE_EMPTY=1` 跳过）。
   - 测试：`YUZE_EMPTY=1 YUZE_AUTO_CLOSE=1` 运行，1.2s 后对窗口 `performClose(nil)` → 日志 `AUTOCLOSE windows=1 visible=1 ... performClose` → `APPDEL shouldTerminateAfterLastWindowClosed` → 进程退出（`exited`）。确认 NSApp.delegate 是 SwiftUI.AppDelegate 包装我们的 AppDelegate，并调用到方法。
3. **打星 0–5**：`XMPRating.swift`（RatingStore）读写 `<basename>.xmp`。读：element `<xmp:Rating>N</xmp:Rating>` 或 attribute `xmp:Rating="N"`；写：已有边车只改 Rating 文本（其它字段保留），无边车生成最小 Adobe XMP（xmp:Rating + MetadataDate）。新增 AppState.ratings[path] / rating(for:) / setRating(_:for:)，打开文件夹时后台读全部边车（只填缺失，避免覆盖用户刚改的值）。UI：底部左侧 `StarRatingView` 五颗可点星，点当前星清除；胶片条右下角 `★ N` 徽标。快捷键 `0–5` 打星；原来的 `0/1` 缩放快捷键取消（保留 Z、+/-、双击、⌘滚轮、捏合、工具栏）。
   - 测试：新边车 `/tmp/yuze_rating_test/DSC00001.xmp` → rating 4；原样复制 <external> 的 `DSC09984.xmp`（rating 0, 764B）+ ARW 到 `/tmp/yuze_rating_patch` → selftest rating=3 后文件 rating 3 且仍 764B；原盘文件 rating 仍 0（未修改）。UI 读取评分为 4 时底部 4 颗黄星、胶片条 ★4。
4. **左侧目录树**：`FolderRow` + AppState `folderRows/treeRoot/showSidebar/expandedFolderPaths/folderChildrenCache/loadingFolders`。`treeRoot(for:)`：/Volumes/<disk> → 该卷根；home 下 → home；否则当前目录。`prepareFolderTree` 自动展开 root→当前 的链；`listSubfolders` 后台懒加载；`toggleFolder`；`rebuildFolderRows` 递归扁平化。`ContentView` mainLayout 增加侧栏（232pt，可顶栏 sidebar 按钮隐藏/显示）；点名字 `openFolder`，点三角 `toggleFolder`；自动滚动到当前；空文件夹也显示侧栏可以继续换目录。提示文字“点文件夹直接查看；三角展开子目录”。
   - 测试：本地 `/tmp/yuze_tree/2026.11.29观鸟`（含子目录 1、复制 xmp）启动，侧栏正常显示 root/当前/子目录、当前高亮；外接 `/Volumes/<external>/2026.11.29观鸟` 真实启动（终端直启）→ 侧栏显示 <external> 根与所有文件夹，当前高亮，子目录 1 展开；`docs/screenshot-tree.png`。
5. 版本 0.5.0 (5)；截图更新：docs/screenshot-fit.png（侧栏+4★+胶片条 ★4）、screenshot-100.png、screenshot-tree.png。README 重写至 v0.5（快捷键改为 0–5 打星）。

### 未自动化验证（需用户实机确认）
- 顶栏双击 zoom/拖动依赖 AppKit 命中测试（`WindowDragArea` 背景在 SwiftUI 按钮下层）；无自动化真实鼠标点击权限，未脚本验证，代码为原生 `performZoom` / `performDrag`。
- 目录树三角展开/收起/点击切目录、星标按钮点击的 UI 命中同样未脚本点击；数据层与截图（含展开状态）已验证。

### 待做
按星级过滤/色标/拒绝；废纸篓删除+撤回；复制/移动好片（带 XMP）到目标目录给 DxO PureRAW；其他打磨。

## 2026-12-18 v0.6：RAW 原色优先 + 触控板再调整 + 顶栏双击铺满

### RAW 原色优先（默认开）
- `rawMode` 默认 `true`；`scheduleRawDecodeIfNeeded` 改为两阶段：
  - 120ms 停留 → `DecodeService.decodeRawFull(url, halfSize: true)`（LibRaw AHD half）→ 写入 `currentFitImage`（适应窗口显示 RAW 色彩），状态 `宽×高(×2) · RAW 色彩`（A1 8660×5784）。
  - 进入手动倍率时才 `ensureFullRawForCurrent()`：全尺寸 `decodeRawFull(url)` → `currentImage`（100% 用），状态 `8660×5784 · RAW 精解`；`currentFitImage` 保留半尺寸 RAW（两者尺寸/比例精确 2×：4330×2892↔8660×5784；A7 C II 3514×2344↔7028×4688）。
  - 监听 `viewer.$isFit`（Combine）→ `handleZoomModeChange`：!isFit 时触发全尺寸 RAW；`rawFullTask/rawFullURL` 防重复；切图/换文件夹/关闭 RAW 都取消并复位；切图后预览先显示（状态仍为预览 dims→RAW 色彩）。
  - 曝光参数沿用 v0.3 修复：`no_auto_bright=1, bright=2.1, gamma=1/2.4,12.92`，相机白平衡、sRGB、8-bit。
- 验证：`YUZE_AUTOTEST=0 YUZE_RAW=1` → `raw-status 8660 × 5784 · RAW 色彩`（fit，半尺寸 RAW）；再跑 `YUZE_ZOOM_START=actual` → `raw-status 8660 × 5784 · RAW 精解`（全尺寸 RAW）。默认启动截图 `docs/screenshot-fit.png` 显示蓝 RAW 按钮 + 状态 `8660 × 5784 · RAW 色彩`；`screenshot-100.png` 为 100% 全尺寸 RAW。
- 说明：默认查看是内嵌 JPEG 占位后自动升级；若用户关 RAW 开关则只用内嵌 JPEG。速度取舍：fit 用 91ms 半尺寸 RAW（质量 4330 长边足够），100% 用 0.67s 全尺寸 RAW。

### 触控板再调整（用户反馈“还是怪怪的”）
- 恢复/实现：**适应窗口**时触控板双指上下滚动切图，一次手势一张（phase began/ended，阈值 24pt；`momentumPhase` 非空全部忽略；scrollGestureFired 防连发）；非精确鼠标滚轮仍按 notch 切图。
- 手动倍率时两指滚动平移（照片跟手：中心 x -= Δx/ppp，y += Δy/ppp）；非精确滚轮平移乘 32pt/line（原来 1 行≈1px 几乎不动）。
- 保留：⌘+滚轮以指针为中心缩放、捏合连续缩放、Z 适应/100%、双指滑动不再在适应窗口“无反应”。因无法注入真实触控板事件，方向/阈值/一次手势一张需用户实机确认。
 
### 顶栏双击铺满（这次明确生效）
- 上一版背景 NSView 的 `performZoom` 未触发（可能 SwiftUI 命中/NSView 未收事件或 performDrag 吞掉第二击）。v0.6 移除 WindowDragArea；改用 SwiftUI 背景 Color 的 `.onTapGesture(count: 2)` + `.simultaneousGesture(DragGesture(minimumDistance:4))`：双击 → `WindowChrome.toggleZoom()`（直接 `screen.visibleFrame` 铺满 / 恢复保存 frame）；拖动 → `NSEvent.mouseLocation` 全局坐标移动窗口。
- 程序化验证 `SELFTEST window`：before `(195.0,160.0,1280.0,800.0)` → after `(0.0,82.0,1710.0,991.0)` = visible(0,82,1710,991)；再双击 restored `(195.0,160.0,1280.0,800.0)`。真实鼠标点击手势未自动化（权限），逻辑已验证。
- 保留 v0.5 关窗退出（`YUZE_EMPTY=1 YUZE_AUTO_CLOSE=1` 测试通过）与 Dock 再开回最近目录。

### 其他
- 版本 0.6.0 (6)；`docs/screenshot-fit.png` 与 `screenshot-100.png` 更新为 v0.6（RAW 色彩/全尺寸 RAW + 侧栏 + 4★）。
- 备注：`YUZE_AUTOTEST_WINDOW=1` 新增窗口 frame 测试；README 已重写至 v0.6；应用当前已在 `/Volumes/<external>/2026.11.29观鸟` 打开（默认 RAW 开启）。

## 2026-12-19 v0.7：RAW 主导无闪 + 平移方向 + 顶栏 AppKit monitor + LibRaw 崩溃修复

### 用户反馈（v0.6 遗留）
1. 顶栏双击依然不放大窗口。
2. 放大后触控板向右移，照片方向反了。
3. 默认 RAW 模式下快切时先 JPEG 再 RAW，反复替换疯狂闪烁。

### 修改
- **RAW 主路径（不再显示内嵌 JPEG）**：`AppState.select(index:)` 在 `rawMode && ext=="arw"` 时直接 `await decode.rawHalf(for:)`，成功后 `currentImage=nil`、`currentFitImage=rawHalf`、`imagePixelSize=(w*2,h*2)`、`isRawApplied=true`、状态 `W × H · RAW 色彩 · timing`；删除 `rawTask/previewImage/previewFitImage/previewURL` 旧流程。新增 `imagePixelSize`。
  - `startPrefetch()`：RAW 模式邻图预取 `rawHalf`（顺序 next, next2, next3, prev）；RAW 模式默认 **1 条有序泳道**（因为 LibRaw 必须串行），预览模式仍 3 条。可用 `YUZE_LANES` 调试。
  - `ensureFullRawForCurrent()`：仅在 `viewer.isFit == false`（手动倍率）时触发全尺寸 `decodeRawFull`；完成后 `currentImage=raw`、状态 `W × H · RAW 精解`；`currentFitImage` 保留 `rawHalf` 垫底。
  - `setRawMode`：切换后 ARW 用 `select(index:)` 按新路径重载；取消旧 `rawFullTask`。
  - `DecodeService.rawHalf`：独立 LRU（预算 physical/16 夹 512MB–1536MB、最多 14 张、in-flight 去重、detached `decodeRawFull(halfSize:true)`）；`clearCache` 清 preview+rawHalf。
- **PhotoCanvasView 用 `pixelSize` 做几何**：`PhotoCanvasView`/`PhotoNSView.setImage` 增加 `pixelSize`；fit/缩放/平移/点击锚点全部以 `pixelSize`（全分辨率尺寸）计算。`updateImageLayer()` 选图：fit → `fitImage ?? image`；手动 → `image ?? fitImage`（全尺寸未到时 rawHalf 拉伸垫底，同 RAW 色不闪）；`minificationFilter` 仅 r<1 用 trilinear。zoom guards 改 `hasValidSize`，不再依赖 `image != nil`。
- **触控板水平平移**：`scrollWheel` 手动倍率改为 `center.x += event.scrollingDeltaX * lineScale / pointsPerPixel`（原 `-=`）；y 保持 `+=`。自然滚动 ON 下手指右移/上移照片跟手。
- **顶栏交互**：新增 `TopBarMonitor.swift`（`@MainActor`，`NSEvent.addLocalMonitorForEvents` leftMouseDown/Dragged/Up）：顶栏 = contentView 坐标 `x > 84` 且距顶 ≤ 72pt；双击 → `WindowChrome.toggleZoom()` 并吞事件；单击放行；按下+拖动 >4pt → 用 `NSEvent.mouseLocation` 位移改 `window.setFrameOrigin`。`YuZeApp.AppDelegate` 加 `applicationDidFinishLaunching` 安装 monitor（`@MainActor` 标注），`YUZE_TRACE=1` 打印 `TRACE TopBarMonitor installed`。`ContentView` 顶栏去掉了 SwiftUI `.onTapGesture/.simultaneousGesture`，改回 `.background(bar)`。
- **LibRaw 并发崩溃修复（重要发现）**：系统崩溃报告 `YuZe-2026-12-19-153414.ips` / `153424.ips`（v0.6 PID 3695/3755）显示 `EXC_BAD_ACCESS` 在 `libomp __kmpc_critical_with_hint` / `LibRaw::copy_bayer` / `LibRaw::parse_tiff_ifd`，回溯到 `cb_decode_raw` ← `DecodeService.rawHalf`。Homebrew LibRaw 带 OpenMP，多实例并发不安全。修复：`birdcull_raw.c` 加 `pthread_mutex_t g_libraw_mutex`，`cb_extract_preview`/`cb_decode_raw` 改为锁内调用 `extract_preview_locked`/`decode_raw_locked`；所有 LibRaw 入口串行。ImageIO JPEG/缩略图不受影响。
- **退出安全**：`YUZE_AUTOTEST` 的 `exit(...)` 改 `_exit(...)`（避免 libomp 析构崩溃）；`AppDelegate.applicationShouldTerminate` → `AppState.shared?.prepareToQuit()`（取消 mainTask/prefetch/rawFull/pump）→ 0.08s 后 `Darwin._exit(0)` 并返回 `.terminateCancel`。`AppState` 加 `static weak shared`、`prepareToQuit()`。
- `.ips` 崩溃恢复弹窗（“上次打开羽择时意外退出…”）清理由 macOS `~/Library/Application Support/CrashReporter/YuZe_89F9528F-710B-5D59-B884-891FE8A132B0.plist` 触发；删掉该 App 崩溃历史文件；`defaults write local.yuze.culler ApplePersistenceIgnoreState -bool YES` 抑制窗口恢复；之后无弹窗。
- 版本 `Resources/Info.plist` → 0.7.0 (7)；`ContentView` 版本文案 v0.7；新 `TopBarMonitor.swift` 纳入 build。
- 截图更新：`docs/screenshot-fit.png`（本地 `/tmp/yuze_tree/2026.11.29观鸟`，默认 RAW：状态 `8660 × 5784 · RAW 色彩 · 118 ms`、蓝 RAW 按钮、2 张样片）与 `docs/screenshot-100.png`（`YUZE_ZOOM_START=actual` 启动，状态 `8660 × 5784 · RAW 精解`）。旧图备份 `_backup/v0.6/`。

### 验证（2026-12-19，M5 MacBook Air 16GB / 外接 <external>）
- `swift build -c release` + `./scripts/build_app.sh` 通过。
- `YUZE_TRACE=1 YUZE_FOLDER=/tmp/yuze_samples YUZE_AUTOTEST=1 YUZE_RAW=1`：`TRACE TopBarMonitor installed`、first `8660 × 5784 · RAW 色彩`、raw-status 同、`SELFTEST done`。
- RAW on 首图后 `YUZE_ZOOM_START=actual`（A1）：first `8660 × 5784 · RAW 色彩 · 111 ms` → raw-status `8660 × 5784 · RAW 精解`。
- RAW 主路径 A1 外接盘 10 步（mutex + 1 lane）：每步总 260–278ms、解码 218–237ms，状态均 `8660 × 5784 · RAW 色彩`（无任何 JPEG 预览状态/无替换阶段）。A7 C II 文件夹 6 步：每步 91–98ms、解码 57–64ms，状态 `7028 × 4688 · RAW 色彩`。
- RAW 关闭预览回归：`/tmp/yuze_samples YUZE_AUTOTEST=2 YUZE_RAW=0` → first `8640 × 5760 · 103 ms`，step1 `8640 × 5760 · 203 ms`，step2 `38ms 缓存命中`。
- 长按模拟 `YUZE_AUTOTEST_HOLD=2000` RAW=1：A1 11 frames / 2462ms = 4.5 fps；晚霞文件夹 12 frames / 2182ms = 5.5 fps。`OMP_NUM_THREADS=1/2/4` 对 RAW hold 影响不大（4.2–5.2fps），瓶颈是每张读完整 ARW（外接盘）+ 串行 LibRaw。
- 窗口程序化验证（`YUZE_AUTOTEST_WINDOW=1 RAW=0`）：`before=(195,160,1280,800)` → `after=(0,82,1710,991)` = `visible=(0,82,1710,991)` → `restored=(195,160,1280,800)`。
- 关窗退出：`YUZE_EMPTY=1 YUZE_AUTO_CLOSE=1 YUZE_AUTOTEST=0` → `AUTOCLOSE ... performClose`，进程 `exit=0`，无新崩溃报告。修复后多轮 RAW selftest 均无新 `.ips`；`~/Library/Application Support/CrashReporter/` 无 YuZe 记录。

### 未自动化 / 需用户实机确认
- 真实触控板两指平移方向（符号已按自然滚动语义修正为 x/y 同 `+=`）与原始事件速度/阈值。
- 真实鼠标双击顶栏空白处是否铺满/还原、按住顶栏拖动；monitor 安装已由 trace 验证，`toggleZoom` frame 已程序化验证；无 CUA 输入权限注入真实鼠标事件。

### 备注
- RAW 优先 A1 连播约 4–5 fps，比预览模式慢；这是不闪+RAW 原色的代价。要快连播可关「RAW 精解」开关。
- 后续可考虑优化：RAW 模式下只预取下一张（减少外接盘无用读取）；或给 A1 增加更快的低分辨率 RAW 预览档；当前 1 lane 已是最小可用。

## 2026-12-19 v0.8：触控方向对齐 Quick Look + 窗口贴边吸附 + 去掉“读取中” + 顶栏双击真正命中

### 用户第二轮反馈（附 953×985 窄窗截图）
1. 触控方向还是反的，和系统空格 Quick Look 放大滑动逻辑不一致。
2. 窗口贴边不会自动调整排布/缩放内容。
3. 切图一直显示“读取中”，不好看。
4. 双击顶栏依然不能铺满或还原。
5. 截图里窄窗顶栏按钮文字被挤成竖排（“1 0 0 %”“适 应”）。

### 修改
- **触控板纵向符号**：`PhotoCanvasView.scrollWheel` 手动倍率下改为 `center.x += deltaX*lineScale/ppp`、`center.y -= deltaY*lineScale/ppp`。v0.7 纵向仍是 `+=` 所以方向反；自然滚动下 `scrollingDelta` 被系统反转，`scrollingDeltaY` 为负代表手指上移→内容上移。纵向 `-=` 后两轴都与 Quick Look / NSScrollView 的翻转文档坐标一致；横向沿用 v0.7 的 `+=`。
- **切换不再盖“读取中”**：`ContentView` loadingBadge 条件从 `isLoading && currentImage == nil` 改为 `isLoading && currentImage == nil && currentFitImage == nil`。RAW 模式 `currentImage` 恒 nil，旧条件每步都真；新条件在有 `rawHalf` 时不再显示。`select` 本身没有清 `currentFitImage`，所以上一张保持可见直到新图完成。
- **顶栏双击命中修复**：`TopBarMonitor.topBarWindow` 不再用 `contentView.convert/bounds.height`（该窗口的 contentView 不含最顶部原生 title-bar ≈0–28pt，所以 v0.7 只覆盖 y≥28pt，双击最上方空白漏掉）；改用 `window.convertPoint(toScreen: event.locationInWindow)` 对照 `window.frame.maxY`，命中 `maxY - 84 ... maxY` 且 `screenPoint.x - frame.minX > 84`。84pt 覆盖原生 title-bar + SwiftUI 顶栏；x>84 避开红黄绿灯。`topBarHeight` 72→84。
- **贴边吸附**：`WindowChrome` 新增 `snapTarget(for:mouse:edge:)`（纯几何便于自测）与 `snapToEdge(for:mouse:)`：靠左/右边缘 → 左/右半屏；靠顶边 → `screen.visibleFrame` 铺满；四个角 → 对应 1/4；`edge=22pt`。吸附前保存 `savedFrame = current`（若当前已是铺满且已有 savedFrame 则不覆盖）；松手时 `TopBarMonitor` 在 `leftMouseUp` 调 `snapToEdge`，`YUZE_TRACE=1` 打印 `dragEnd ... snapped=`。`toggleZoom` 保持铺满/还原。
- **最小窗口尺寸**：`ContentView` `.frame(minWidth: 960, minHeight: 620)` → `720×460`。原来左半屏宽 855 被 minWidth 960 卡成 960，现已实测 `snapApplied left=true frame=(0,82,855,991)`；四分之一屏高 496 也不再被 620 卡住。
- **窄窗顶栏换行修复**：`topBar` 拆成 `topBarContent(compact:)`，用 `ViewThatFits(in:.horizontal)`：完整模式显示文件名+分隔线；紧凑模式隐藏文件名、缩短 folderMenu(maxWidth 150→88)、间距略缩。`PillButtonStyle` label 加 `.lineLimit(1).fixedSize(horizontal:true,vertical:false)`；`ZoomControls` 加 `compact` 参数，zoomLabel fixedSize/lineLimit；`folderMenu` 改带 `compact` 参数的函数。现在 855pt 半屏宽与 855×496 四分之一屏下顶栏、底栏、胶片条均完整单行（见 `docs/screenshot-fit.png` / `screenshot-snap.png`）。
- 自测新增：`YUZE_AUTOTEST_DOUBLECLICK=1`、`YUZE_AUTOTEST_SNAP=1`（`AppState.maybeRunSelfTest`）；`TopBarMonitor` trace 增加 `doubleClick -> toggleZoom` 与 `dragEnd`。
- 版本 `Resources/Info.plist` → 0.8.0 (8)；`ContentView` 文案 v0.8；`docs/screenshot-fit.png`、`screenshot-100.png` 更新为 v0.8 半屏窗口截图（1710×1982 px），新增 `docs/screenshot-snap.png`（1710×992 px，四分之一屏）；v0.7 文档/截图备份到 `_backup/v0.7/`。

### 验证（2026-12-19，M5 / 1710×991 visibleFrame）
- `swift build -c release` + `./scripts/build_app.sh` 通过；版本 0.8.0(8)。
- **合成事件端到端双击**：`YUZE_TRACE=1 YUZE_AUTOTEST_DOUBLECLICK=1 YUZE_AUTOTEST_SNAP=1 YUZE_RAW=0 YUZE_AUTOTEST=0`（`/tmp/yuze_samples`）：
  - trace `TopBarMonitor installed`、两次 `TopBarMonitor doubleClick -> toggleZoom`；
  - `SELFTEST dblclick before=(750,83,960,990) after=(0,82,1710,991) visible=(0,82,1710,991)`；
  - `SELFTEST dblclick restored=(750,83,960,990)`；
  - 该事件是 `NSEvent.mouseEvent(with:.leftMouseDown, location:(300, height-20), clickCount:2)` 通过 `NSApp.postEvent` 入队，点击点距顶 20pt（正是 v0.7 漏掉的原生 title-bar 区域），local monitor 实际拦截并触发 toggleZoom。
- **吸附**：`snapTarget` 探针 left=(0,82,855,991)、right=(855,82,855,991)、top=(0,82,1710,991)、topLeft=(0,577,855,496)、bottomRight=(855,82,855,495)、center=nil；修 minWidth 前 `snapApplied left frame=(0,82,960,991)`（被卡住），降到 720 后 `snapApplied left=true frame=(0,82,855,991)`。
- **RAW 回归**：`YUZE_FOLDER=/tmp/yuze_samples YUZE_AUTOTEST=3 YUZE_RAW=1` → first `8660×5784 · RAW 色彩 · 119 ms`，step1 149ms、step2 115ms、step3 136ms（DSC04159 7028×4688 · RAW 色彩 · 74 ms）。
- **布局**：保存窗口 frame 设为 855×991 启动（半屏宽）截图 `/tmp/yuze_v08_half.png` → 顶栏单行完整（按钮不换行）；设为 855×496（四分之一屏）截图 `/tmp/yuze_v08_quarter.png` → 顶栏/目录/胶片条/底栏不重叠、不竖排；保存为 docs 截图。
- 无新崩溃报告；`~/Library/Application Support/CrashReporter/` 仍无 YuZe 记录。

### 未自动化 / 需实机确认
- 真实触控板两指平移（本次已把纵向改正为 `-=`，横向沿用 v0.7 `+=`）；真实顶栏双击/拖动松手吸附（合成双击+NSApp 队列已验证 monitor 命中；贴边吸附几何与 setFrame 已验证，但鼠标拖动由 `NSEvent.mouseLocation` 驱动无法脚本注入）。

## 2026-12-19 v0.9：触控按 Quick Look/NSScrollView 实测 + 切图性能大幅优化

### 用户第三轮反馈
1. 触控：手指从右往左，Quick Look 把图片往左拖拽；当前方向还是不对。
2. 切图卡得很明显，对比 FastRawViewer 不像这么卡，看看优化空间。

### 触控板：用 NSScrollView 做了实测（不再靠猜）
- 小工具 `/tmp/scrollprobe2.swift`：离屏 NSWindow + `NSScrollView` + flipped documentView 2000×2000，clip bounds 预置 (500,500)，用 `CGEvent(scrollWheelEvent2Source:units:.pixel,wheel1:dy,wheel2:dx)` 转 `NSEvent` 直接调 `scroll.scrollWheel(with:)`，0.2s 后读 `contentView.bounds.origin`：
  - 给定 dx=+10 → `NSEvent.scrollingDeltaX=+10` → clip origin.x **500→490**（内容右移）。
  - 给定 dy=+10 → `scrollingDeltaY=+10` → clip origin.y **500→490**（内容下移）。
  - 即 flipped NSScrollView 的内容位移 = **负的 scrollingDelta**（两轴），与自然滚动是否反转无关（系统已在 event 里反转好）。
- `PhotoCanvasView.scrollWheel` 手动倍率最终改为：
  `center.x -= event.scrollingDeltaX * lineScale / pointsPerPixel`
  `center.y -= event.scrollingDeltaY * lineScale / pointsPerPixel`
  两个轴都用负号。自然滚动 ON 下，手指右→左 Δx 为负 → `center.x` 增大 → 中心向图片右侧移动；按我们 top-left 中心公式 `originX = midX - center.x*ppp`，center.x 增大 → originX 减小 → 图片左移，与 Quick Look 一致。v0.8 横向 `+=` 反了；v0.8 纵向 `-=` 保留。⌘滚轮/捏合缩放不变。
- 无法自动化真实触控板（CUA 权限拒绝；CGPreflightPostEventAccess=false），但符号已按系统 NSScrollView 实测对齐，仍需用户实机确认。

### 切图性能优化（文件夹晚霞 578 张 A7 C II 7028×4688 / 观鸟 161 张 A1 8660×5784，外接 <external>）
- **诊断**：
  - `YUZE_TRACE=1 YUZE_RAW=1 YUZE_AUTOTEST_HOLD=3000`（晚霞）：5.2 fps；`select rawHalfDone` 每张 120–178ms（单张 warm benchmark 仅 56–63ms）。对比 RAW=0 预览 hold = 16.8–18.3 fps。
  - `dd` 冷读 DSC04438.ARW (68MB)：第一次 0.094s（725MB/s），第二次 0.012s（缓存）。LibRaw warm benchmark C2：unpack 18–21ms + process 27ms + mem 9–13ms ≈56–63ms。冷读完整 ARW 的 I/O 与 CPU 串行是 5fps 的来源。
  - 用 `/tmp/thumbbench.swift` 测 ImageIO 胶片条缩略图：冷文件首进程首次 188–212ms，之后同进程冷文件 13–17ms/warm 7–8ms；不是主要瓶颈；尝试改用 LibRaw 预览（见下）反而争锁。
- **改动 1：I/O-only file read-ahead**
  - `AppState` 新增 `filePrefetchTask`；`startFilePrefetch(around:forward:)` 在每次 `select`（纯 RAW 路径）按方向顺序用 `Darwin.open/read`（4MB buffer）把 `[next,next2,next3,prev]`（反向则为 prev 优先）的 ARW 读入 OS page cache。仅在 `rawMode && !fastPreviewActive` 时运行；不调用 LibRaw（保持 pthread_mutex 串行）。
  - 效果（纯 RAW 路径，rawHalf 预取 1 lane）：晚霞 hold 3000ms 5.2→**8.3–8.9 fps**；A1 hold 2500ms 4.5→**6.3–6.7 fps**；C2 rawHalfDone 120–178ms→**50–81ms**。
- **改动 2：长按连播自适应快速预览 + 停稳升级 RAW**
  - `step(isRepeat:true)` 在 `rawMode` 下置 `fastPreviewActive=true`；`select` 的 `useRaw = rawMode && isARW && !fastPreviewActive`。长按期间选图走既有双尺寸内嵌 JPEG 预览包（`decode.images`，3 lanes，prefetch/budget 不变），状态 `W × H · 快速预览 · timing`；`startPrefetch` 切到预览包 3 泳道，不再烧串行 LibRaw；`filePrefetch` 也暂停。
  - 每张快速预览显示后 `scheduleRawSettle(gen:url:delayMs:320)`：若 320ms 内没有新选择（gen/currentURL/rawMode/fastPreviewActive 都匹配），只给停住的当前张 `decode.rawHalf(userInitiated)`，成功后 `applyRawHalf`：`currentImage=nil; currentFitImage=rawHalf; imagePixelSize=(w*2,h*2); isRawApplied=true; fastPreviewActive=false; status="W×H · RAW 色彩"`；若 viewer 不在 fit 则 `ensureFullRawForCurrent()`；`startPrefetch()` 恢复 rawHalf 邻图预取。停稳后下一步单步重新走纯 RAW 路径。
  - 放大期间（viewer 变 !isFit）若还在 fast preview，`handleZoomModeChange` 立即 `scheduleRawSettle(delayMs:0)`（跳过 320ms），rawHalf 到位后自动 `ensureFullRawForCurrent()` 全尺寸 RAW。
  - `setRawMode`/`openFolder`/`prepareToQuit` 取消 settleTask、重置 fastPreviewActive；`select` 取消旧 settleTask。
  - `YUZE_AUTOTEST_HOLD_WAIT=1`：hold 结束后再等 0.9s 打印 `SELFTEST holdSettled status=... raw=...`。
  - 效果：晚霞 hold 3000ms **14.9 fps**（2000ms 15.4）；观鸟 A1 hold 2500ms **10.3 fps**；holdSettled 分别为 `7028 × 4688 · RAW 色彩 raw=true` / `8660 × 5784 · RAW 色彩 raw=true`。单步纯 RAW 回归（`/tmp/yuze_samples YUZE_AUTOTEST=3 YUZE_RAW=1`）：first RAW色彩 121ms；step1 152ms/80ms、step2 140ms/103ms、step3 104ms/72ms，状态均 RAW色彩。trace 显示 hold 期间全部是 `select decodeDone`（预览包），停下后才出现一次 RAW 升级。
- **改动 3：少做每步无用渲染**
  - `isLoading` 从 `@Published` 改为内部 var（不触发 SwiftUI），新增 `@Published var showLoadingBadge`（openFolder 首帧 true；首次成功/fail/空目录 false）；ContentView 读 `state.showLoadingBadge`。
  - `select` 不再一开始就 `index = newIndex`；改为解码成功时与 `currentImage/currentFitImage/imagePixelSize/statusText` 同一批更新（失败时也同步 index 后 failDecode）。`currentURL == url` guard 去掉，保留 `selectionGeneration` + Task.isCancelled latest-wins。`message=""` 仅当非空时写。
  - `minFrameInterval` 1/30→1/60。实测对 hold 变化很小（纯 RAW C2 8.3→8.4），但保留更轻的帧节奏；preview hold 17.7–18.3。
  - trace 前/后：每步 `pump-select` 后立即 `pump-start`（2ms 内，之前 18ms 渲染空档）；但 rawHalfDone→next pump-select 仍需 ~34ms 的 SwiftUI 图像状态渲染，所以纯 RAW 单步未显著变快。
- **失败尝试（已回退）**：`ThumbnailService.syncThumbnail` 对 ARW 改用 `cb_extract_preview`（LibRaw 内嵌 JPEG）+ ImageIO 缩略图。虽然冷缩略图更快，但与 `cb_decode_raw` 争同一把 LibRaw 互斥锁；A1 hold 由 6.3–6.7 降到 4.8–5.1 fps。已从 ThumbnailService.swift 移除该分支（文件回到 v0.8 状态）。
- 版本 `Resources/Info.plist` → 0.9.0 (9)；ContentView 文案 v0.9；README 重写至 v0.9（v0.8 触控条目加“已更正”）；v0.8 README/NOTES 备份 `_backup/v0.8/`。截图沿用 v0.8（布局不变）。

### 验证汇总（2026-12-19 v0.9 build）
- `swift build -c release`、`./scripts/build_app.sh` 通过；版本 0.9.0(9)。
- hold + settle：C2 2000ms 32 frames/2075ms=15.4fps → `holdSettled status=7028 × 4688 · RAW 色彩 raw=true`；A1 2500ms 10.3fps → `8660 × 5784 · RAW 色彩 raw=true`；C2 3000ms 14.9fps。
- pure RAW single steps（samples）：均 RAW色彩；无回归。
- `YUZE_AUTOTEST_DOUBLECLICK=1 YUZE_AUTOTEST_SNAP=1`：dblclick 从 filled → default 1280×800 → filled（toggle twice 正确）；`snapApplied left=true frame=(0,82,855,991)`。
- `YUZE_EMPTY=1 YUZE_AUTO_CLOSE=1 YUZE_AUTOTEST=0` exit=0；无新 `.ips`；crash history 仍无 YuZe。
- NSScrollView 符号探针 `/tmp/scrollprobe2`：dx=+10→origin.x 490；dy=+10→origin.y 490；最终代码两轴 `-=` 与之一致。

## 2026-12-19 v0.10：长按卡顿真正瓶颈 = 每张预览都解 50MP full JPEG

### 用户第四轮反馈
- 指定截图文件夹 `/Volumes/<external>/2026.12.6观鸟/1`（63 张 A1 ARW，每张 108.7MB，均有 XMP）切图很卡；FastRawViewer 不至于这么卡。

### 复现（v0.9 build）
- `YUZE_FOLDER="/Volumes/<external>/2026.12.6观鸟/1" YUZE_AUTOTEST=0 YUZE_RAW=1 YUZE_AUTOTEST_HOLD=3000 YUZE_AUTOTEST_HOLD_WAIT=1`：first RAW色彩 313ms；hold **34 frames/3149ms=10.8fps**；settle RAW=true。
- 同文件夹 `YUZE_RAW=0`（纯预览）hold **11.0fps**；10 个离散 RAW 步骤每张 118–169ms（约 6.7fps）。
- 说明 v0.9 的自适应快速预览此时只有 11fps，和纯 RAW 路径几乎一样：瓶颈不是 LibRaw，而是 `PreviewBundle` 每张都解码 full 8640×5760 JPEG（~80–90ms, 199MB RGBA）+ fit 3072 JPEG。A1 预览包 3 lanes 并行仍只有 ~11fps。
- 参考 bench/results/preview_decode.tsv：A1 embedded JPEG full ~77–90ms；`raw2048`（直接缩到 2048px）仅 ~49–57ms。之前 v0.9 的 C2 晚霞 hold 14.9fps、A1 10.3 也是这个瓶颈（C2 full JPEG 约 30–40ms → 高一些）；63 张 A1 folder 最明显。

### 修改
- **`DecodeService.swift`**
  - 新增 `FastFitPreview { image: CGImage; pixelSize: CGSize }` 与独立 fit 预览缓存：`fitPreviewBudgetBytes = clamp(physical/40, 128MB, 512MB)`、`fitPreviewCountLimit=24`、`fitPreviewCache/LRU/Bytes/InFlight`；`clearCache()` 清空。
  - `func fitPreview(for url:, priority:) async -> FastFitPreview?`：ARW 走 `decodeFastFit(url,maxPixel:2048)` = `extractPreview(url)`（CBRawPreview 字节 + width/height 作为 `pixelSize`，全尺寸 8640×5760/7008×4672 等）→ `decodeImageDownscaled(data,maxPixel:2048)` 只解到 2048px。JPG 不走此路径。
  - `extractPreviewData` 改为 `extractPreview(url)?.data`；新增 `extractPreview` 返回 `(data, pixelSize)`。`extractPreviewData` 兼容原 `makeBundle` 调用。
- **`AppState.swift`**
  - `select`：`let useFastFit = isARW && !useRaw && viewer.isFit`。为 true 时走新 `fitPreview` 分支：`index=newIndex; currentImage=nil; currentFitImage=fast.image; imagePixelSize=fast.pixelSize; isRawApplied=false; status= 完整宽×高 + (快速预览 if rawMode&&fastPreviewActive) + timing`；`startPrefetch()`；若 fastMode → `scheduleRawSettle(gen,url)`（停 320ms 后 rawHalf 替换为 RAW 色彩）；纯 RAW off 则一直显示该 fit 预览，状态普通 `W×H · timing`，不显示 RAW 色彩。
  - `startPrefetch`：`useRaw && arw → rawHalf`；`else if arw → decode.fitPreview`（3 lanes 并行 ImageIO）；JPG → `decode.images`。快切/RAW 关 fit 不再预取 50MP 全图。
  - `handleZoomModeChange(!isFit)`：RAW on + fastPreviewActive → `scheduleRawSettle(delayMs:0)`（跳过 dwell，rawHalf 到位后全尺寸 RAW）；RAW off → 新 `ensureFullPreviewForCurrent()`：`decode.images(for:url)` 完整包，成功后 `currentImage=bundle.full; currentFitImage=bundle.fit; imagePixelSize=full dims`（RAW off 100% 自动加载全尺寸 JPEG，不再卡无图）；纯 RAW → `ensureFullRawForCurrent()`。
  - 新增 `fullPreviewTask`，在 prepareToQuit/openFolder/select 取消。
  - 注意 `resetToken` 只在 openFolder 增加，手动倍率跨切图保持；所以 RAW off 在 100% 下切图时 `viewer.isFit=false` → `useFastFit=false` → 走 bundle 路径（full+fit），100% 正常。RAW on 100% 下切图仍 useRaw true → rawHalf 显示 + full RAW 后台（不变）。
- 版本 `Resources/Info.plist` → 0.10.0 (10)；ContentView 文案 v0.10；README 更新 v0.10 段落/性能口径；v0.9 README/NOTES 备份 `_backup/v0.9/`；截图沿用（无 UI 变化）。

### 验证（2026-12-19 v0.10 build）
- `swift build -c release` + `./scripts/build_app.sh` 通过；版本 0.10.0(10)。
- 用户指定 folder `/Volumes/<external>/2026.12.6观鸟/1`（63 A1，108.7MB）：
  - RAW=1 hold 3000ms：**62 frames in 2164ms = 28.6fps**（跑到文件夹末尾）；hold 2500ms final：**62 frames/2156ms=28.8fps**；`holdSettled status=8660 × 5784 · RAW 色彩 raw=true`。
  - RAW=0 hold 3000ms：**62 frames/2034ms=30.5fps**（v0.9 11.0）。
  - RAW=0 discrete 5 steps：first 94ms/85ms，step1 total79ms decode63ms，step2–5 18–37ms 缓存命中，状态 `8640 × 5760 · timing`。
  - RAW=1 discrete 10 steps：每张 118–169ms，状态 RAW 色彩（纯 RAW 路径不变）。
- 其它文件夹 RAW=1 hold + settle：
  - 晚霞 C2 hold 3000ms：**86 frames/3014ms=28.5fps** → `7028 × 4688 · RAW 色彩 raw=true`。
  - 观鸟(161) A1 hold 2500ms：**74 frames/2528ms=29.3fps** → `8660 × 5784 · RAW 色彩 raw=true`。
- RAW on single steps samples：step1 total140ms/decode69ms、step2 136/100ms、step3 101/69ms，状态均 RAW 色彩；`YUZE_ZOOM_START=actual YUZE_RAW=1` → raw-status `RAW 精解`。
- RAW off 100%：`YUZE_FOLDER=/tmp/yuze_tree/... YUZE_RAW=0 YUZE_ZOOM_START=actual` 启动 3s 后窗口截图 `/tmp/yuze_v10_raw0_100.png`（3420×1982）确认图像正常显示 100%、状态 `8640 × 5760 · 72 ms`、RAW 按钮关闭，说明 `ensureFullPreviewForCurrent` 生效。
- 无新崩溃报告。

### 备注
- 长按连播现在约 28–30fps（与主线程渲染/minFrameInterval 1/60 上限一致）；快切期间是 2048px fit 预览，停稳 320ms 后只换当前张为 RAW（约 0.4–0.5s 内）。单步仍纯 RAW（A1 约 140ms/张），如果用户希望“快速点按”也用 fast preview，可把触发条件从 `isRepeat` 扩展到短间隔离散按键（selftest 需相应隔离）。
- 缓存内存：fitPreview 最多 24×约11MB(A1 2048×1365)=~264MB + RAW half 1GB + preview bundle 1.6GB 上限；16GB 足够，但同时存在时总额可能接近 3GB；后续可考虑按内存预算收紧。原 PreviewBundle 仍用于 JPG、RAW off 手动倍率、以及 ensureFullPreview；对纯 RAW 单步不再解码 bundle。

## 2026-12-19 v0.11：学习盯帧/FRV，单步也预览优先（18–48ms/张）

### 参考软件分析（本轮）
- **FastRawViewer 2.0.9**（本机 /Applications）：读 PDF 手册 + 用户 `com.libraw-llc.FastRawViewer` 偏好：
  - 手册：GPU RAW 处理（OpenGL/DX11）、GPU 重采样/缩小、Prefetch Depth 最大10、Parallel Prefetches 4→8（自动扩展）、RAW decoded cache 20、JPEG cache 30、ThumbnailDecoderPriority 可在 RAW 解码时推迟缩略图；`Prefs.GPUProcessing2=1`、`GPUParallelUpload=1`、`GpuMemoryUsage=2`、`DownsampleMode=3`、`MaxJPEGMpix=64`、`RawCacheSize2=20`、`JpegCacheSize2=30`、`ThumbnailDecoderPriority=1`、`ThumbnailPrefetchThreads2=8`。
  - 它不是单靠内嵌 JPEG：GPU RAW 去马赛克 + 深度并行预取 + 大缓存 + 缩略图让路 + GPU 纹理预上传全部叠加。
- **盯帧 Yet Another Image Viewer v1.4.0**（Windows WinUI 3 + C++20 + Direct3D11 FP16；源码在 /tmp/yaiv）：
  - README：RAW 优先显示机内预览；无预览先用半分辨率 LibRaw，停留或放大后台切完整解码；后台提前解码邻图。
  - 开发记录：机内预览提取只读 ~0.47–0.61MB/RAW；普通浏览最多 2 个后台解码，连播按方向/连续就绪帧和最近解码耗时自适应加并发（最多提前约0.8s），长按暂停直方图/缩略图；Windows 本机实测长按稳态 ~30.0 张/秒，预读后点按中位数 ~8ms（测窗口标题变化）。
  - **CrossOver 26.1 安装测试**：下载官方 `Yaiv-Setup-1.4.0-x64.exe`（79,846,586 bytes，sha256 5de7d4d3…4331 与发布页一致）→ 新建独立 bottle `yaiv`（win11_64，不动已有 bottles）→ Inno 静默安装成功（含 .NET 10 x64 runtime 10.0.15）→ 启动 `cxstart --bottle yaiv` 失败：`unimplemented function ntdll.dll.NtCreateWaitCompletionPacket`（WinUI3 的 CoreMessagingXP.dll 依赖；Wine Bug 57367），进入 winedbg，无窗口，无法测速度。已清理失败进程，bottle 保留（可用 `cxbottle --bottle yaiv --delete --force` 删除）。跨层/VM 实际 Windows 才能测。

### 修改
- **所有 ARW fit 帧都预览优先**：`select` 中改为 `let useFastFit = isARW && viewer.isFit`；`let useRaw = isARW && rawMode && !useFastFit`（只有手动倍率/放大状态才直接 RAW half/full）。fit 分支 `fitPreview` 显示后：状态 `W×H · 预览 · timing`（长按 `快速预览`），若 `rawMode` 无条件 `scheduleRawSettle(gen,url)`；RAW 关则只保留预览。
- `scheduleRawSettle` 默认 dwell 320→**260ms**，去掉 `fastPreviewActive` 前置条件（单步/点按也会停稳升级 RAW）；`handleZoomModeChange(!isFit)` 条件改为 `rawMode && !isRawApplied && current ARW` → `scheduleRawSettle(delayMs:0)`，放大时马上把预览升级为 RAW half→full；RAW 关 → `ensureFullPreviewForCurrent()` 加载全尺寸 JPEG。
- `startPrefetch`：`useRaw = rawMode && !viewer.isFit`。fit 下 ARW 永远预取 `fitPreview` 3 lanes；只有手动倍率 RAW 才预取 rawHalf 邻居。`startFilePrefetch`（整 ARW page-cache read-ahead）只在 `useRaw` 手动倍率路径调用，fit 预览不再做整 ARW I/O 预读。
- `fastPreviewActive` 只用于 status 标签（长按 `快速预览` vs 单步 `预览`）与 settle 时复位；不再决定是否走预览。
- 版本 `Resources/Info.plist` → 0.11.0 (11)；ContentView v0.11；README v0.11；v0.10 README/NOTES 备份 `_backup/v0.10/`。

### 验证（2026-12-19 v0.11）
- `swift build -c release` + `build_app.sh` 通过；版本 0.11.0(11)。
- 用户 folder `/Volumes/<external>/2026.12.6观鸟/1`（63 A1）：
  - `YUZE_AUTOTEST=10 YUZE_RAW=1`：first `预览 64–97ms`；step1 84–96ms，step2–10 总 **16–48ms**（状态 `8640 × 5760 · 预览 · 缓存命中`）；最后 `raw-status 8660 × 5784 · RAW 色彩`（停稳 settle 成功）。v0.10 单步 118–169ms 纯 RAW → 现在快 3–6×。
  - hold 2500ms：**62 frames/2066ms=30.0fps**；holdSettled `8660 × 5784 · RAW 色彩 raw=true`。v0.11 最终 build 验证 28.7–30.0fps（跑满到文件夹末尾）。
- 其它：晚霞 C2 hold 3000ms **90 frames/3026ms=29.7fps** settle RAW；观鸟161 A1 hold2500ms **77 frames/2519ms=30.6fps** settle RAW；RAW 关 samples 3 steps：first 75ms，step1 66ms/49ms，step2–3 18–20ms 缓存命中；RAW 开 `YUZE_ZOOM_START=actual`：first 预览 65ms → raw-status `8660 × 5784 · RAW 精解`；dblclick before(195,160,1280,800)→after(0,82,1710,991)→restored；snapApplied left=(0,82,855,991)。
- 未自动化：CrossOver 无法运行 WinUI3 盯帧；真实 Windows 机器上 Yaiv 实测仍需用户/其他 Windows 设备；触控板真实手势仍待用户确认（v0.9 后符号不改）。

### 下一步可选
- 若还要逼近盯帧的 ~8ms 点按：拆分 SwiftUI 状态更新（小 Observable / 直接 AppKit 图层更新绕开整树渲染）、把 minFrameInterval 调到 1/120 或对单步取消 pacing、或为机内预览实现只读 JPEG 段的轻量提取器（当前 cb_extract_preview LibRaw open/unpack_thumb + ImageIO fit 解码已约 50ms cold / 缓存命中 0ms）。长按 30fps 已达设定上限。

## 2026-12-19 v0.12：放大后也快切 + 预览→RAW 渐变 + EXIF

### 用户第五轮反馈
1. 放大之后切图速度又降下来了。
2. 还有 jpg 和 raw 的颜色突变看起来很难受；FRV 怎么做到。
3. 需要增加 EXIF 信息读取和显示。

### 分析与修改
- **放大后慢的根因**：v0.11 `useFastFit = isARW && viewer.isFit`，手动倍率（如 82%）不再走 fit 预览，落入旧纯 RAW 路径：每步 `await rawHalf` + `ensureFullRawForCurrent()` 全尺寸 RAW（A1 ≈0.67s）；而且即便用全尺寸 JPEG，A1 50MP RGBA ≈199MB/帧，Core Animation 上传渲染约 60ms/帧（trace：zoomPreviewDone 6–27ms 但 pump-select 间隔 70–85ms）。实测 v0.12 前：A1 放大 hold 9.8fps、C2 16.3fps。
- **`DecodeService.zoomPreview(for:)`**：新 LRU（`physical/32` 夹 256–768MB，最多 24 张），ARW 内嵌 JPEG 缩到 **2560px**（约 17MB RGBA）返回 `FastFitPreview(image,pixelSize)`（pixelSize 来自 CBRawPreview 8640×5760/7008×4672）；用于单步放大预览。首次尝试用**全尺寸 JPEG**（199MB）在放大时虽解码快但渲染慢（A1 9.8fps）；改用 2560px 后 A1 17.8fps；再对长按用 2048px fitPrefetch（≈11MB）后 A1 29.4fps、C2 28.0fps。
- **放大状态选择逻辑**：`select` 新增 `useZoomPreview = isARW && !useFastFit`；`useZoomPreview` 分支先显示 zoomPreview（单步 2560，长按 2048），`currentImage=preview.image; currentFitImage=nil; imagePixelSize=preview.pixelSize; status 预览/快速预览`；`rawMode` 时 `scheduleRawSettle(gen,url,260ms)`。停 260ms 后 `scheduleRawSettle` 按 `viewer.isFit` 分流：fit → 解 rawHalf 并 `applyRawHalf`；手动倍率 → 解**全尺寸 RAW** 并 `applyFullRaw`（`currentImage=raw; currentFitImage=nil; pixelSize=raw dims; isRawApplied=true; rawFullURL=url; status RAW精解`）。不再每步触发全尺寸 RAW 解码/取消。
- **放大时 `handleZoomModeChange(!isFit)`**：若 `rawMode && isRawApplied` → `ensureFullRawForCurrent()`；否则（预览阶段或 RAW off）`ensureZoomPreviewForCurrent()` 立即给 2560px 全画面清晰预览；RAW on 且非长按（`!fastPreviewActive`）时 `scheduleRawSettle(delayMs:0)`；长按期间不启动 0.7s full RAW，改为每步 zoomPreview 后 260ms dwell settle（避免中途抢 LibRaw 锁）。
- `startPrefetch`：`zoomed = !viewer.isFit`；fit → fitPreview；zoomed → 长按中 fitPreview(2048)、否则 zoomPreview(2560)；3 lanes；不再预取 rawHalf 邻图（fit settle 的 rawHalf 仅对当前）。`ensureFullPreviewForCurrent` 替换为 `ensureZoomPreviewForCurrent`（使用 zoomPreview，FullPreview bundle 仍给 JPG/旧路径）。
- **颜色突变 → 0.20s 交叉淡出**：
  - `AppState.selectionID`（@Published）只在 4 个新图显示分支 `+= 1`（fit/zoom/bundle/raw），RAW 升级（applyRawHalf/applyFullRaw/ensureFullRaw/ensureZoomPreview）不增。
  - `PhotoCanvasView` 增加 `selectionID` 参数；`PhotoNSView` 增加 `transitionLayer`（CALayer，在 imageLayer 上层）+ `transitionGeneration` + `lastSelectionID`；`setImage(...,selectionID:...)` 在 selection 未变且 display CGImage 更换（预览→RAW half/full）时 `startCrossfade(old)`：transitionLayer 放旧图、opacity 1→0 的 `CABasicAnimation`（0.20s easeInEaseOut），下方 imageLayer 已是新 RAW；generation 防旧 completion 误隐藏新过渡；不同照片（selectionID 改变）`stopTransition()` 直接换图，不交叉；仅 EXIF/status 更新（同 display）`keepTransition:true` 不打断渐变。
  - 解释：FRV 用 GPU 直接显示 RAW 所以没有 JPEG→RAW 突变；我们的 0.2s 渐变只是缓和，不是色彩校准。若要彻底一致需 GPU RAW 或预览色彩匹配。
- **EXIF**：新 `Sources/YuZe/EXIFService.swift`（`PhotoEXIF`+`EXIFService` actor，ImageIO `CGImageSourceCopyPropertiesAtIndex`，400 条 LRU，in-flight 去重）：
  - 字段：TIFF Make/Model → camera；Exif LensModel（fallback ExifAux LensModel）→ lens；FocalLength/FocalLenIn35mmFilm；FNumber；ExposureTime（1/400s 形式）；ISOSpeedRatings；ExposureBiasValue（EV ±）；DateTimeOriginal（yyyy:MM:dd → yyyy-MM-dd HH:mm:ss）；文件后缀 ARW/JPG。
  - `AppState`：`@Published exif: PhotoEXIF?`、`showExif = true`；`exifService`；`loadExif(for:gen:)` 在 4 个显示分支成功后调用（`exif=nil` 然后 bg 读取，gen/currentURL 校验）；openFolder 清 exif。
  - UI：`ContentView` 图像 ZStack 内左下角 `exifPanel`（半透明黑底圆角，3 行：相机+镜头 / 焦段·光圈·快门·ISO·EV / 日期·格式；等 EXIF 时显示“读取 EXIF…”；`.allowsHitTesting(false)`）；底栏 `EXIF` 按钮切换；默认显示。实测截图显示 `SONY ILCE-1 · FE 200-600mm F5.6-6.3 G OSS` / `588mm · f/6.3 · 1/400s · ISO 1000 · EV 0` / `2026-12-06 15:51:51 · ARW`。
- 版本 `Resources/Info.plist` → 0.12.0 (12)；ContentView v0.12；`docs/screenshot-fit.png` 更新为 v0.12 EXIF 浮层截图；v0.11 README/NOTES/旧 fit 截图备份 `_backup/v0.11/`。

### 验证（v0.12 build）
- `swift build -c release` + `build_app.sh` 通过；0.12.0(12)。
- 放大长按 (`YUZE_ZOOM_START=actual YUZE_AUTOTEST_HOLD=2500/3000 YUZE_AUTOTEST_HOLD_WAIT=1`)：
  - A1 `2026.12.6观鸟/1`: 2560 预览 17.8fps（无自适应时）；自适应 2048 hold 预览 **29.4 fps**（62 帧 2107ms）；加 EXIF/selectionID 后 final 26.3fps（62 帧 2360ms，首帧 EXIF 首次读取等影响）；`holdSettled status=8660 × 5784 · RAW 精解 raw=true`。
  - C2 晚霞: 2560 预览阶段 25.4fps；自适应后 **28.0 fps**（85 帧 3038ms）；停稳 `7028 × 4688 · RAW 精解 raw=true`。
- fit 长按 final：28.7–30.2 fps；fit 单步 6 步：first 83ms、step1 73ms/56ms、step2–6 8–40ms，状态 `预览 · 缓存命中`，raw-status `8660 × 5784 · RAW 色彩`。
- `YUZE_ZOOM_START=actual YUZE_AUTOTEST=3 YUZE_RAW=1`（samples）：first 预览 66ms，step1 60ms/54ms，step2–3 28–30ms 缓存命中；raw-status `7028 × 4688 · RAW 精解`。
- EXIF probe `/tmp/exifprobe`：DSC00200.ARW 首次 134ms、二次 2ms；截图 `/tmp/yuze_v012_fit.png`（2560×1600）确认浮层与底栏 EXIF 按钮；docs/screenshot-fit.png 已更新。
- 无新崩溃报告；`CrossOver yaiv` 仍为 WinUI3 兼容性失败（v0.11 记录），本轮未重跑。

### 备注
- 渐变用 CALayer 过渡层 + selectionID，不改变实际图像；如果用户仍觉得颜色差明显，下一步可做预览→RAW 的简单色彩匹配或 GPU RAW 管线（真正的 FRV 方案）。
- EXIF 用 ImageIO 元数据；首次 Cold ARW 134ms 可缓存；JPG 同样读取。若要用更多字段（ISO/曝光模式/测光/白平衡/镜头序列号/GPS）可后续扩展 panel；目前为紧凑 3 行浮层。

## 2026-12-19 v0.13：Metal GPU RAW 管线 + Lightroom 风格 EXIF

### 用户第六轮反馈
1. 为什么不用 Mac GPU 直接处理和显示 RAW？好好利用 Mac 硬件。
2. EXIF 显示改成学习 Lightroom 的方式。

### 探索/原型
- 先测 Apple Core Image `CIRAWFilter`：`ctx.createCGImage` 是 lazy；强制读像素 A1 full data=493ms、2048 缩略渲染 362–1031ms（C2 2048 约 207ms）——Apple RAW 引擎偏慢，且 `CIContext.render(to:)` 原型未出像素（未继续），不足以支撑 30fps culling。
- 读 LibRaw 完整 RAW 分解（bench）：A1 full 770ms = unpack 32ms + dcraw_process 666ms + mem 71ms；C2 full 388ms = unpack 21ms + process 316ms + mem 49ms。**CPU 去马赛克是瓶颈，unpack 并不慢**。因此自研 Metal Bayer 去马赛克。
- C 桥接 `cb_unpack_raw(path)`/`cb_free_bayer()`：LibRaw 只 open+unpack，返回 `CBRawBayer { handle, data(ushort*), rawW,rawH,width,height,left,top,filters,preMul[3],rgbCam[9],black=512,white=16383,error }`。A1 实际 `raw=8672×5784, visible=8660×5784, filters=0xb4b4b4b4`（RGGB）；C2 `raw=7040×4688, visible=7028×4688, filters=0xb4b4b4b4`；预乘相机白平衡 `pre_mul` A1 [2.496792,0.934885,1.263077]、C2 [2.4478,0.9319,1.2934]；`rgb_cam` 相机 RGB→线性 sRGB 矩阵；`raw_pitch=0` 连续。`cb_unpack_raw` 在 g_libraw_mutex 内完成 unpack 后解锁；Swift 上传 GPU 纹理后 `cb_free_bayer`（再次拿锁 libraw_close）。
- **Metal 原型** `/tmp/gpurawexp.swift`：A1 raw dump（/tmp/raw_A1.bin，96MB ushort）→ `r16Uint` 纹理 → compute kernel 双线性 RGGB demosaic → WB → rgb_cam → gain → sRGB → rgba8Unorm → getBytes。half 4330×2892（50MB）GPU kernel + readback **34.2ms**。与 CPU rawHalf（/tmp/cpuref 用与 app 相同 params half AHD）对比：gain=2.30 时 CPU mean [100.5,117.3,80.5] vs GPU [99.5,118.7,83.2]，全图 RMSE **5.4–5.7/255**；对比图 `/tmp/gpu_cpu_compare.jpg`（左 CPU AHD、右 GPU 双线性）视觉一致，GPU 稍软。gain 扫描 1.05→2.8 得出 2.3 最接近（bright=2.1 内部尺度/校准）。

### 修改
- **`Sources/YuZe/GPURawRenderer.swift`（新）**：`GPURawOutput { image, pixelSize }`；`GPURawRenderer.shared.render(url,maxPixel:)`：
  - 调 `cb_unpack_raw`；创建 `r16Uint` `MTLTexture`（shared，rawW×rawH），`replace` 上传 Bayer；随后 `cb_free_bayer` 释放 handle；创建 `rgba8Unorm` 输出纹理（若 maxPixel 则 outW/outH 等比缩到该最长边；`stepX=imgW/outW,stepY=imgH/outH`，kernel 用 `round(gid*step)+left/top` 采样，full 时 step=1）。
  - Metal kernel：CFA 解析（RGGB/G 处理）、双线性 R/G/B、减 black、`invRange=1/(white-black)`、`pre_mul`、`rgb_cam` 3×3、`gain=2.30`、sRGB transfer（12.92 / 1.055x^(1/2.4)-0.055，阈值 0.0031308）；写 `rgba8Unorm`。
  - `getBytes` 回读 → `CGDataProvider` + `CGImage(.noneSkipLast, sRGB)`。
- **`DecodeService.swift`**：新增 `gpuRawCache/LRU/Bytes/InFlight`（预算 physical/8 夹 1–2GB，最多 48 项）与 `gpuRaw(for:maxPixel:priority:)`（in-flight 去重 + LRU，trace `gpuRaw <mp|full> ...ms`），公开 `gpuRawFit(2048)`、`gpuRawZoom(2560)`、`gpuRawFull(nil)`；`clearCache` 清理。
- **`AppState.swift`**：
  - 曾把 `useGpuRaw` 用在每个 fit/zoom 选择帧（`select` 中 GPU branch），实测 A1 fit hold **8.2fps**、zoom hold **6.0fps**：瓶颈是每帧从外接 SSD 读完整 100MB ARW（725MB/s 理论上限 ~7fps）加 LibRaw unpack 串行；故最终保留 GPU RAW 只用于**停稳 fit 与 100% full**，快速翻图仍走小内嵌预览（见下）。`useGpuRaw=false`（branch 保留历史），`prefetchGpuRaw=false`（raw 预取仍只用 fitPreview/zoomPreview）。
  - `scheduleRawSettle`：fit 分支先试 `decode.gpuRawFit` → 成功用 `applyGPUPreview(gpu,url:)`（`currentImage=nil; currentFitImage=gpu.image; imagePixelSize=gpu.pixelSize; isRawApplied=true; status RAW色彩; startPrefetch`）；失败回退 CPU rawHalf。zoom 分支先试 `decode.gpuRawFull` → `applyFullRaw`，失败回退 CPU full。
  - `ensureFullRawForCurrent`（进入 100%）：先 `gpuRawFull` → `applyFullRaw`，失败 CPU full。`applyFullRaw` 现在设 `currentFitImage=nil`、`rawFullURL=url`、`RAW 精解`、`startPrefetch`。
  - 实测 GPU settle：fit A1 `gpuRaw 2048 DSC00587 195ms`；zoom full `gpuRaw full DSC00587 240ms`（对比 CPU full 暖缓存 ~670ms）。
  - 快速 culling 数据（带 GPU settle）：`观鸟/1` fit hold 2500ms **26.7fps**（62 帧/2323ms）→ settle `8660×5784 RAW 色彩 raw=true`；zoom hold 2500ms **26.7fps** → settle `8660×5784 RAW 精解 raw=true`；`YUZE_ZOOM_START=actual` samples → RAW精解。trace 下比 v0.12 的 30fps 稍低（停稳 GPU render 后台占用/竞争），仍大幅高于原 9.8fps。
  - 说明：快速翻图每帧仍是内嵌 2048/2560 预览，停稳后才换成 Metal GPU RAW（颜色与 full 同一 GPU 管线；0.20s crossfade 保留）。FRV 的 30fps 也不是每帧读完整 RAW（磁盘带宽不允许），是深预取/缓存 + 内嵌 JPEG/缩略预览；Mac GPU 用在 RAW 去马赛克/显影与全尺寸渲染上，这正是 v0.13 的架构。
- **EXIF 改成 Lightroom 风格**：`ContentView.exifPanel` 从底部三行圆点文本改为**图像左上角**元数据卡（maxWidth 620，半透明深色圆角）：
  - 顶部：文件名等宽字体 + 右对齐 `8660 × 5784 · ARW`；细分隔线。
  - `Grid`：`相机 | 镜头`；`焦距 | 光圈 | 快门`；`ISO | 曝光补偿 | 拍摄时间`；`exifCell(label,value)` label 10pt opacity .40、value 11pt opacity .86，单行截断。
  - 截图 `/tmp/yuze_v013_fit.png` → `docs/screenshot-fit.png`（2560×1600）；显示 `DSC00080.ARW / 8660 × 5784 · ARW / 相机 SONY ILCE-1 / 镜头 FE 200-600mm F5.6-6.3 G OSS / 焦距 588mm / 光圈 f/6.3 / 快门 1/400s / ISO 1000 / 曝光补偿 EV 0 / 拍摄时间 2026-12-06 15:51:51`。
- 版本 `Resources/Info.plist` → 0.13.0 (13)；ContentView v0.13；v0.12 README/NOTES/旧截图备份 `_backup/v0.12/`。

### 验证（v0.13）
- `swift build -c release` + `./scripts/build_app.sh` 通过；0.13.0(13)。
- 原型：GPU half 34ms、RMSE 5.4–5.7；CIRAWFilter full 493ms 被弃用。
- 集成：fit hold 26.7fps/zoom hold 26.7fps（`观鸟/1` 63 张 A1），GPU settle 195/240ms，最终 build 截图带 EXIF 卡与 RAW 色彩；`YUZE_ZOOM_START=actual` RAW 精解；单步（截图中）工作正常。无新崩溃报告。

### 下一步
- 若要继续榨干 GPU：把 Metal RAW 渲染直接输出到 `CAMetalLayer`（避免 `getBytes` CPU readback）、再做 GPU 缩放/平移；预解包线程池/多 Metal queue；把内嵌预览也做色彩匹配到 GPU RAW（或直接 GPU RAW 在内存缓存命中时用于翻图，磁盘命中率低时回退预览）；EXIF 更多字段/可配置。

## 2026-12-19 v0.14：默认改用「深预取/缓存 + 内嵌预览」，实测调优预取深度

### 用户反馈（第七轮）
- “深预取/缓存 + 内嵌预览，那你都知道是这个了，体验明显更好为啥不用？”
  → 立即把默认改为内嵌预览管线（不再自动换 RAW），放大预览/缓存，并按实测调优预取深度/并发。

### 修改
- **默认预览模式**：`AppState.rawMode` 默认 `true`→`false`。正常启动默认走：
  - fit：`fitPreview` 2048px 内嵌 JPEG；手动倍率：`zoomPreview` 2560px（长按 hold 用 2048 fitPreview）；
  - v0.12 的 `scheduleRawSettle` 仅在 `rawMode` 时才排，因此默认**不再自动换 GPU RAW** → 没有 JPEG→RAW 跳色/渐变；状态栏显示普通 `8640 × 5760 · timing`；
  - 顶栏「RAW 精解」默认暗色（off）；点击开启后按 v0.13 流程：预览先出、停稳 260ms 后 GPU RAW（fit 2048 / 100% full）；`YUZE_RAW=1` 仍强制 RAW。
- **缓存放大**（`DecodeService`）：
  - `fitPreviewCountLimit` 24→64；`fitPreviewBudgetBytes = physical/16`（16GB→1GB），A1 2048×约1368 RGBA ≈11MB/张 → 64 张≈704MB。
  - `zoomPreviewCountLimit` 24→48；`zoomPreviewBudgetBytes = physical/16`（1GB），A1 2560×约1708 ≈17MB/张 → 48张≈816MB。
  - GPU RAW LRU 不变（physical/8 最多48项）。
- **方向性预取**：新增 `prefetchForward`（`select` 中按 newIndex vs oldIndex 设置）；`startPrefetch` offsets = forward ? `[1,2,3,-1]` : `[-1,-2,-3,1]`；仍 3 lanes（`YUZE_LANES` 可调）。
- **实测“10 ahead + 5 lanes”更慢，已回退**：
  - 深预取 10 + 2 后方、5 lanes：默认预览 fit hold **25.2fps**、zoom hold **20.7fps**；`YUZE_LANES=2/3/4` 测：fit 25.7/24.0/24.4，zoom 17.8/22.9/22.4；都不如原 3 ahead+1 behind/3 lanes 的 30fps。原因：内嵌预览解码仍 CPU ImageIO（A1 2048 ≈50ms/张），额外 lanes/深队列抢当前帧 CPU/内存带宽；FRV 深预取能获益是因为 GPU decode/upload。最终保留 3 ahead+1 behind、3 lanes + 大缓存。
  - 回退后实测：默认 fit hold 2500ms **30.0 fps**（62帧/2065ms，到文件夹末尾）；zoom hold 2500ms **25.3 fps**（62帧/2454ms）；RAW=1 fit hold **30.4 fps** → `holdSettled 8660×5784 RAW色彩 raw=true`；C2 默认（未回退时测 22.7，回退后预计恢复 ~28–30，未复测）。
- **EXIF 延后加载（性能）**：v0.13 的 hold 只有 24.7fps，定位到 `loadExif` 每帧 `exif=nil` + 发布 + ImageIO 元数据导致额外 SwiftUI 渲染。v0.14 `loadExif` 改为 `exifTask`：`Task.sleep(100ms)` 起，快速连播中下次 `select` 取消旧任务；停稳 100ms 后才读 EXIF 并一次发布；打开文件夹/退出取消；不再每帧清空 exif（切图时短暂保留上一张 EXIF，停稳更新）。实测默认 fit hold 恢复 30.0fps（原来 24.7）。
- 版本 `Resources/Info.plist` → 0.14.0 (14)；ContentView v0.14；`docs/screenshot-fit.png` 更新为 v0.14 默认预览模式（顶栏 RAW 按钮暗色、状态 `8640 × 5760 · 85 ms`、EXIF 卡显示尺寸 8640×5760）。v0.13 README/NOTES/旧截图备份 `_backup/v0.13/`。

### 验证（v0.14 final）
- `swift build -c release` + `build_app.sh` 通过；版本 0.14.0(14)。
- 默认（RAW 不传=off）`2026.12.6观鸟/1`：
  - fit hold 2500ms → 62 frames/2065ms = **30.0fps**；first `8640×5760 内嵌预览 89ms`。
  - zoom hold 2500ms → 62 frames/2454ms = **25.3fps**（2560 预览）。
  - discrete 6 steps before EXIF deferral：first 93ms、step1 89ms/60ms、step2-6 8–45ms 缓存命中；EXIF 延迟后不阻塞。
- RAW=1 fit hold 2500ms → 62 frames/2042ms = **30.4fps**；holdSettled `8660×5784 RAW色彩 raw=true`（GPU 2048）。
- 截图 `/tmp/yuze_v014_fit.png`（2560×1600）确认：RAW 按钮 off、状态 8640×5760 85ms、LeftTop EXIF 卡显示 `DSC00080.ARW / 8640×5760 · ARW / ...`。

### 备注
- 现在默认体验 = FRV 式快预览（内嵌 JPEG、深预取+大缓存），GPU RAW 仅作为显式 RAW 精解开关下的停稳/全尺寸渲染；要 30fps 同时保持 RAW-first 在外部 SSD 上不现实（每帧读整 ARW 约 7fps 上限），实测数据已证。若以后想要更快，可以：GPU 解码内嵌预览（ImageIO JPEG decode 用 Metal/VideoToolbox）或把 fit 预览再降到 1536px；但会牺牲清晰度。

## 2026-12-19 v0.15：纠正 v0.14 默认纯预览；EXIF 锚定到图片实际左上角

### 用户第八轮反馈（附 5 张对比截图：EXIF 卡、羽择 100%、FRV 100%、Quick Look、羽择 RAW 精解）
1. EXIF 比例/位置不协调：只是位置像 LR，但卡片扩展到了黑色不显示区域；LR 是跟着图片左上角的。
2. 默认不点 RAW 精解就只是看 JPG，不是 FRV 的效果，方案不对。FRV 效果和 Quick Look 基本一致；放大 100% 的情况好像也不一样。

### 判断与修改
- **默认恢复 RAW 精解**：v0.14 `rawMode=false` 默认只显示内嵌 JPEG；用户明确指出不对。`AppState.rawMode` 默认恢复 `true`（注释同步）；正常启动即 RAW 精解生效：
  - 停稳 fit：GPU Metal RAW 2048，状态 `RAW 色彩`；
  - 停稳 100%：GPU full RAW，状态 `RAW 精解`；
  - 快切期间仍用 2048/2560 内嵌预览（保证速度），停稳 260ms 后 GPU RAW + 0.20s crossfade；`YUZE_RAW=0` 才看纯预览；`YUZE_AUTOTEST` 无显式 YUZE_RAW 仍默认 false（测试预览路径），`YUZE_RAW=1` 测 RAW。
  - 100% 手动倍率：`handleZoomModeChange` → `ensureFullRawForCurrent` 优先 `gpuRawFull`（全尺寸 RAW，约 240ms）替换，修复 v0.14 默认下 100% 停在 2560 预览发软的问题。
- **GPU RAW 每帧实测（解释为何预览帧不能全 RAW）**：
  - 把 `useGpuRaw` 环境门控 `YUZE_GPU_PREVIEW=1` 后可强制每帧 GPU RAW。冷缓存：fit hold 8.2fps / zoom hold 6.0fps；把 63 个 A1 ARW 用 `cat ... > /dev/null` 全部暖进 OS page cache 后：首次 hold 5.9fps、第二次 hold **11.2fps**（first 78ms）。瓶颈：LibRaw unpack 32ms（g_pthread 串行）+ 100MB Bayer 纹理上传 + GPU 渲染/回读（原型 half 34ms）；即使 warm 也只有 ~11fps，无法 30fps。
  - FRV 的 30fps RAW 效果依赖 GPU 完整显示路径 + 深预取（大概率还有自身内存/显存缓存）；我们当前架构 CPU 上传/回读与 LibRaw 锁限制；因此采用“快切预览 + 停稳 GPU RAW”折中，默认不点按钮即可看到 RAW，但快切瞬间仍是内嵌 JPEG（有 0.20s 渐变）。
- **EXIF 跟随图片实际矩形**：
  - `ViewerController` 新增 `@Published var fitImageRect: CGRect = .zero`（SwiftUI top-left 坐标）。
  - `PhotoNSView` 新增 `onFitImageRectChanged: ((CGRect)->Void)?` 和 `lastReportedFitRect`；`updateImageLayer` 在 `manualRatio == nil` 时计算 `topRect = CGRect(x: dest.minX, y: bounds.height - dest.maxY, width: dest.width, height: dest.height)`，变化 >0.5pt 才回调（不触发 pan/动画每帧 SwiftUI 渲染）；`ViewerController.attach` 绑定回调，更新 `fitImageRect`。
  - `ContentView.exifOverlay` 取代旧的顶部 padding 贴边：`fit = viewer.isFit; rect = viewer.fitImageRect; hasRect = fit && rect.width>1 && rect.height>1; anchorX = hasRect ? max(rect.minX,0)+12 : 12; anchorY = hasRect ? max(rect.minY,0)+12 : 12; available = hasRect ? max(240, rect.width-24) : 620; cardWidth = min(620, available)`；`exifPanel.frame(maxWidth: cardWidth, alignment:.leading).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).offset(x:anchorX,y:anchorY)`。fit 卡片落在实际图片内（含左右黑边的图片不再扩展到黑区）；手动倍率图片铺满视口，锚定视口左上 12pt。
  - 信息卡外观保持 v0.13 Lightroom label/value 网格（文件名+尺寸 header、细分隔线、相机/镜头/焦距/光圈/快门/ISO/EV/时间）。
- v0.14 的缓存/预取优化保留（fit LRU64 / zoom LRU48 / 1GB，3 ahead+1 behind/3 lanes，EXIF 延后 100ms）。`useGpuRaw`/`prefetchGpuRaw` 只由 `YUZE_GPU_PREVIEW=1` 启用（实验门控，默认不启用）。
- 版本 `Resources/Info.plist` → 0.15.0 (15)；ContentView v0.15；README v0.15；v0.14 README/NOTES 备份 `_backup/v0.14/`。桌面解锁后重截 `/tmp/yuze_v015_fit.png`（2560×1600）→ `docs/screenshot-fit.png`：RAW 按钮蓝、状态 8660×5784 RAW 色彩、EXIF 卡左缘在图片实际左缘内（不再压黑边），宽度随图片矩形收紧。

### 验证（v0.15 build，desktop locked 但 selftest 正常）
- `swift build -c release` + `build_app.sh` 通过；0.15.0(15)。
- `YUZE_RAW=1`（默认流程）`观鸟/1`：fit hold 2500ms **30.9 fps**（62 帧/2007ms）→ `holdSettled 8660×5784 · RAW 色彩 raw=true`；zoom hold 2500ms **30.6 fps**（62 帧/2024ms）→ `holdSettled RAW 精解 raw=true`；单步无步进 raw-status 停稳 `RAW 色彩`；`YUZE_ZOOM_START=actual` samples → `RAW 精解`。
- `YUZE_RAW=0` 默认预览路径仍正常（30fps fit）；`YUZE_GPU_PREVIEW=1` 暖缓存 hold 11.2fps 作为实验记录。
- 无新 `.ips`；EXIF 锚定无崩溃；解锁后截图验证卡片位于图片内左上角（fit 模式图片有左右黑边时 EXIF 起始点 = 图片左缘+12、宽度 ≤ 图片宽度-24）。

### 待实机确认
- EXIF 卡片在 fit/100% 下的锚定与宽度（fit 已截图确认落在图片实际矩形内，100% 视口左上逻辑同源待实机确认）。
- 默认 RAW：快切瞬间内嵌预览与停稳 GPU RAW 的 0.2s 过渡是否可接受；若要求连快切瞬间都不得出现 JPEG 颜色，需进一步做视频解码/GPU 全 RAW 显示或可接受降帧（约 11fps warm）。

## 2026-12-19 v0.16：修复 GPU RAW 色彩偏差（相机 WB + adjust_maximum）

### 用户反馈（第九轮）
- “你的解raw是不是有问题，色彩差距很大”

### 诊断（同一 A1/C2 文件对比 GPU 原型 vs CPU LibRaw half AHD，同参数 bright=2.1/no_auto_bright/use_camera_wb=1）
- 实测 rawdumper：A1 两张 cam_mul 不同（DSC00080 [2818,1024,1368]、DSC00087 [2764,1024,1411]），但 `pre_mul` 完全相同 [2.496792,0.934885,1.263077]；C2 cam_mul [2509,1024,1667]，pre_mul [2.4478,0.9319,1.2934]。CPU `dcraw_process` 后 pre_mul = cam_mul/G（A1_80 [2.752,1,1.3359]、A1_87 [2.6992,1,1.3779]、C2 [2.4502,1,1.6279]）。→ GPU 误用 open_file 后的默认 pre_mul，没用相机 WB cam_mul，导致不同照片偏色（C2 明显偏暖、A1_87 偏绿暗）。
- `maxprobe`：process 后 color.maximum：A1_80=15871、**A1_87=12310**、C2=15871；black process 后=0，pre_mul 如上。查 LibRaw 源码 `src/utils/utils_libraw.cpp adjust_maximum()`：`real_max=C.data_maximum; if(real_max>0 && real_max<C.maximum && real_max>C.maximum*adjust_maximum_thr) C.maximum=real_max;` 默认阈值 0.75。`dcraw_process.cpp` 先 subtract black 再 adjust_maximum。→ GPU 固定用 16383-512 导致 DSC00087 比 CPU 暗约 1.29×；不同照片亮度不等。
- 原型数据（修改前）：A1_80 GPU mean [101.5,125.7,84.0] vs CPU [103,124.3,81.2] RMSE5.57；A1_87 GPU [99.3,124.1,83.2] vs CPU [115.1,134.6,91.4] RMSE13.66；C2 GPU [101.7,106.5,107.6] vs CPU [90.8,102,115.5] RMSE14.18。
- 用 cam_mul/G + gain2.15：A1_80 GPU [104.7,125.7,83.2] vs CPU [103,124.3,81.2] RMSE5.5；C2 GPU [96.3,103.8,117.2] vs CPU [90.8,102,115.5] RMSE12.15；A1_87 GPU [100.2,123.7,84.4]（旧 invRange）→ 用 effectiveMax=12310 后 linear×1.289，sRGB 约与 CPU115 对齐。

### 修改
- `Sources/CLibRaw/birdcull_raw.c` `unpack_raw_locked`：
  - `preMul` 改用 `cam_mul/G`（`out.preMul[0]=cam_mul[0]/cam_mul[1]; out.preMul[1]=1; out.preMul[2]=cam_mul[2]/cam_mul[1]`），cam_mul 无效才回退 pre_mul/G。
  - 新增 rawMax 扫描（rawWidth*rawHeight ushorts）；`maxAfterBlack=maximum-black; realMax=rawMax-black; effective=maxAfterBlack; if(realMax>0 && realMax<maxAfterBlack && realMax>maxAfterBlack*0.75) effective=realMax; out.white=effective+black;`（renderer `invRange=1/(white-black)=1/effective`）。
- `Sources/YuZe/GPURawRenderer.swift`：gain 2.30→**2.15**（新 preMul G=1；旧 preMul G=0.9349 隐含在 2.30 中）；注释更新为相机 WB + per-file effective max。
- `Resources/Info.plist` → 0.16.0 (16)；ContentView v0.16；README v0.16；v0.15 README/NOTES/旧截图备份 `_backup/v0.15/`；`docs/screenshot-fit.png` 更新为 v0.16 截图 `/tmp/yuze_v016_fit.png`（2560×1600）。
- 注意：GPU 仍为双线性去马赛克（CPU AHD 细节略不同），颜色/曝光已按 LibRaw 相机 WB + adjust_maximum 对齐；未做相机 JPEG 色彩风格/曲线校准（FRV/QuickLook 也有自己的 profile）。

### 验证
- `swift build -c release` + `build_app.sh` 通过；版本 0.16.0(16)；启动观鸟/1 截图正常（EXIF 卡仍锚定图片左上角，状态 RAW 色彩）。
- 原型校验见上（CPU vs GPU 同文件均值/RMSE）；LibRaw `maxprobe` 与源码公式一致。
- 待实机：用之前觉得偏色的照片（晚霞 C2、A1 其他光线照片）确认视觉色彩是否已回到 CPU RAW/FRV 附近。

## 2026-12-19 v0.16.1：窗口缩放时 EXIF 卡实时跟随图片左上角

### 用户反馈（第十轮）
- 附截图（窗口缩到约 900pt 宽）：EXIF 卡没贴在图片左上角。问“缩放的时候 exif 不固定在照片左上角呢”。

### 根因
- `PhotoNSView.layout()` 在窗口 resize 时确实调用了 `updateImageLayer()` 并重算 `fitImageRect`；但 `ContentView` 只 `@EnvironmentObject var state: AppState`，没有观察 `ViewerController`。`fitImageRect` 是 `ViewerController` 的 @Published，更新后没有 SwiftUI 订阅者触发重排；截图里图片已缩放，EXIF 卡仍用旧窗口时的 rect 偏移。
- 另外之前只在 `manualRatio == nil`（fit）时上报 rect，手动放大且仍有一轴黑边时会锚到视口而不是可见图片；一并修复。

### 修改
- `YuZeApp`: `ContentView().environmentObject(state).environmentObject(state.viewer)`。
- `ContentView`: 新增 `@EnvironmentObject var viewer: ViewerController`；`exifOverlay` 不再用 `state.viewer`，改用 `viewer.fitImageRect`；`anchorX = hasRect ? rect.minX + 12 : 12`（rect 的 minX/minY 已 clamp 到 0），`cardWidth = min(620, max(240, rect.width - 24))`。
- `PhotoCanvasView.updateImageLayer`: 去掉 `if manualRatio == nil`，始终计算 `topRect = CGRect(x: max(dest.minX,0), y: max(bounds.height-dest.maxY,0), width: dest.width, height: dest.height)`，变化 >0.5pt 时回调 `onFitImageRectChanged`。fit 时即实际显示图片矩形；手动放大超出视口时 minX/minY 钳到 0，平移时不会每帧触发 SwiftUI 更新；中间倍率仍有一轴黑边时也能贴可见图片左上角。
- 调试钩子 `YUZE_RESIZE_WINDOW=900x620`（bootstrap 后 1.8s 对可见窗口 `setFrame`，睡 0.5s 打印 `RESIZE window=... fitRect=... zoom=...`）；仅用于自动验证，默认不启用。
- 版本 0.16.1 (17)；ContentView v0.16.1；README v0.16.1；v0.16 文档/截图备份 `_backup/v0.16/`。

### 验证
- `swift build -c release` + `build_app.sh` 通过；0.16.1(17)。
- headless（桌面锁屏）：`YUZE_RESIZE_WINDOW=900x620 YUZE_FOLDER=观鸟/1 ./build/YuZe.app/Contents/MacOS/YuZe` → `RESIZE window=(900.0, 620.0) fitRect=(28.064, 0.0, 610.871, 408.0) zoom=14%`。新窗口宽 900 → 图片宽 610.87，图片左缘 28.064pt；卡片 anchorX = 40.064pt（相对 canvas），卡片 maxWidth = 586.87pt，位于图片内。这与之前 stale rect（旧图 minX≈80pt）明显不同。
- 屏幕解锁后可重截 resized 截图确认视觉；常规 1280×800 截图仍用 v0.16 构图（锚定逻辑相同）。

## 2026-12-19 v0.16.2：确认 RAW 色彩已对齐 LibRaw；相机观感模式提供全尺寸内嵌 JPEG

### 用户反馈（第十一轮，截图 DSC00161.ARW：左羽择 vs 右 QuickLook）
- “还是不对呢”。截图可见左侧较平/淡、右侧 QuickLook 更艳/对比更强更锐。

### 诊断证据（DSC00161.ARW 实测）
- 当前 GPU 管线（cam_mul 相机 WB、effectiveMax=15871、gain2.15）vs LibRaw CPU half AHD：CPU mean [92.0,102.4,85.1]，GPU [93.3,104.3,86.5]，全图 RMSE **4.6/255**（同 4330×2892 原型比较图 `/tmp/compare_161.jpg` 几乎一致）。说明 GPU“解 RAW”的数学/色彩已对齐 LibRaw CPU RAW。
- 提取 DSC00161.ARW 内嵌相机 JPEG（LibRaw `unpack_thumb`）：8640×5760 baseline 6.7MB，`/tmp/161_thumb.jpg` 观感与 QuickLook 右侧一致：更艳、更暖、背景绿更深。统计：mean CPU RAW [92,102.4,85.1]、std [47.2,35.9,35.5]、sat 0.238；内嵌 JPEG mean [85.9,98.6,81.4]、std [52.2,39.7,41.2]、sat 0.287。QuickLook 显示的是相机内嵌 JPEG（相机处理/色调/饱和度/锐化），不是线性 RAW；FRV 的默认 RAW 也明显比 QuickLook 暗/平（用户之前 FRV 截图即如此）。
- 结论：不是 GPU RAW 还错，而是比较对象不同（RAW 显影 vs 相机 JPEG）。要在同一张照片上得到 QuickLook 的观感，只能显示内嵌相机 JPEG（或做相机 profile/tone curve 近似，不能与 QuickLook 像素一致）。

### 修改（保留 RAW 默认，新增可即时切换的相机观感）
- RAW 精解 **OFF**（相机观感/QuickLook 模式）不再停在 2048/2560 预览：
  - `AppState.scheduleEmbeddedSettle(gen:url:delayMs:)`：停稳 260ms（100% 切换后 80ms）后 `decode.images(for:)` 解码完整内嵌相机 JPEG（8640×5760，A1），设 `currentFitImage=bundle.full`、`imagePixelSize=full dims`、`isRawApplied=false`、status `8640 × 5760 · 相机 JPEG`、trace `embeddedSettle`；fit/100% 都清晰。
  - `select` fit/zoom 预览分支的 `else`（!rawMode）调用 `scheduleEmbeddedSettle`；`handleZoomModeChange` 在 !rawMode 时也调度（80ms）。
  - RAW 精解 **ON**（默认）保持 v0.16 的 GPU RAW（fit 停稳 `RAW 色彩`，100% `RAW 精解`）；真实 RAW 色彩较平，但正确对齐 LibRaw CPU RAW。
- 版本 0.16.2 (18)；v0.16.1 README/NOTES 备份 `_backup/v0.16.1/`。

### 验证
- OFF 模式 headless（/tmp/yuze_161，DSC00161）：`decode DSC00161.ARW` 约 100ms → `embeddedSettle DSC00161.ARW 8640x5760` → `holdSettled status=8640 × 5760 · 相机 JPEG raw=false`。
- ON 模式：`gpuRaw 2048 DSC00161.ARW 72ms` → `raw-status 8660 × 5784 · RAW 色彩`。
- 屏幕解锁后可用 RAW 按钮一键比较两种观感：ON = 真 RAW（LibRaw 对齐），OFF = QuickLook 相机 JPEG。

### 待用户选择
- 默认继续 RAW（当前）还是改为相机 JPEG 观感？或给 GPU RAW 增加相机风格调色（对比度/饱和度/S 曲线/锐化，近似 QuickLook 但非真正 RAW 色彩）。

## 2026-12-19 v0.17.0：GPU RAW 加 FRV 风格默认色调链（S 曲线 + 隐藏曝光 + 轻锐化）

### 用户反馈
- “加，我就是想有frv的体验，全面贴近frv”

### FRV 手册调研（/tmp/frv_manual.txt）
- p.114：默认 FASTRAWViewer 对 RAW 显示施加 S 形 tone curve（提高中间调对比）+ Adobe hidden exposure correction（提亮中间调）；默认设置下 RAW display 与内嵌 JPEG 在对比度/整体亮度上相关联；可关闭或 Linear 模式变 flat。
- p.124：Adobe hidden exposure correction 默认开启；使 RAW 亮度接近 JPEG preview；默认 contrast curve = Variable Contrast（`Prefs.ToneCurveType=4`、`defaultsContrast=5`、`defaultsContrastEnable=1`）。
- p.111/p.192：屏幕锐化 USM（RAW only/JPEG 可分别设置；`SharpenRawOnly=0`、默认预设）。
- FRV prefs 关键值：`GPUProcessing2=1`、`GPUHalfBayer=0`、`GPUParallelUpload=1`、`PrefetchDepth2=10`、`RawCacheSize2=20`、`JpegCacheSize2=30`、`MaxJPEGMpix=64`、`ToneCurveType=4`、`defaultsContrast=5`、`defaultsContrastEnable=1`、`DefaultFileView=1`。状态栏 R/I：白色字母表示当前显示；J 切换 RAW/intJPEG。
- 结论：FRV 默认观感像 JPEG，不等于它显示 JPEG；它是对 RAW 加了默认 S 曲线/隐藏曝光/锐化。QuickLook 是相机全尺寸内嵌 JPEG（DSC00161: 8640×5760，6.7MB）。

### 修改
- `GPURawRenderer.swift`:
  - 新增 `sharpenPipeline`（metal fn `unsharp`），`isAvailable` 要求两者可用；init 捕获 compile error 输出 `GPURawRenderer Metal compile error: ...`。
  - rawDemosaic 新增参数 buffer14-17：`toneGain=0.99`、`contrastK=0.90`、`tonePivot=0.42`、`saturation=1.08`；sRGB 后：`tone=min(s*0.99,1); tone=clamp(tone+0.90*tone*(1-tone)*(tone-0.42)); luma=dot(tone,(0.2126,0.7152,0.0722)); tone=clamp(mix(luma,tone,1.08))`。变量名用 `tone` 避免与 kernel 里 `uint c` 重定义（第一次编译错误：redefinition of 'c' with a different type）。
  - 第二 compute pass `unsharp`：`blur=(4*center+2*(N+S+E+W)+(NW+NE+SW+SE))/16`，`out=clamp(c+0.35*(c-blur))`；中间纹理 `outTex` → `sharpTex` → getBytes 回读；仅 GPU 显示缓存，不影响 RAW 原数据。
  - 校准：Python 在 `/tmp/ref_half_161.rgba` 上模拟 tone+USM：raw lumstd37.9/sat0.237 → tone lumstd~41.4/sat0.296，JPEG thumb 42.0/0.286；mean raw [92.2,102.7,85.2] → tone [~88,98.7,80.4] vs JPEG [85.9,98.8,81.5]。参数选 gain0.99/k0.90/pivot0.42/sat1.08。
- `DecodeService.gpuRawFit` maxPixel 2048 → **4320**（A1 4320×2886，约半尺寸）；只用于停稳 fit，提升清晰度；不用于快切（快切仍 fitPreview 2048/zoomPreview2560）。
- 版本 `Resources/Info.plist` → 0.17.0 (19)；ContentView v0.17；README v0.17；v0.16.2 文档备份 `_backup/v0.16.2/`；截图 `/tmp/yuze_v017_161.png`（2560×1600）→ `docs/screenshot-fit.png`。截图为强制 `YUZE_RESIZE_WINDOW=1280x800` 的窗口，EXIF 卡位于图片实际左上角（x=20.43+12=32.43pt），非黑边。
  - 另发现保存的窗口 frame 被用户手动改成窄高 855×991pt 时，我们旧 defaults key 改写没有生效；测试截图改用现有 `YUZE_RESIZE_WINDOW=1280x800` 钩子强制尺寸。不影响应用功能。

### 验证（v0.17.0）
- `swift build -c release` + `build_app.sh` 通过；版本 0.17.0(19)。
- Metal 编译通过（无 GPURawRenderer error）；`YUZE_TRACE=1 YUZE_FOLDER=/tmp/yuze_161 YUZE_AUTOTEST=0 YUZE_RAW=1` → `gpuRaw 4320 DSC00161.ARW 142ms` → `raw-status 8660 × 5784 · RAW 色彩`。
- `YUZE_ZOOM_START=actual ...` → `gpuRaw full DSC00161.ARW 264ms` → `raw-status 8660 × 5784 · RAW 精解`。
- 截图视觉：与原广州/RAW 平灰相比，现在树枝暖亮、背景绿更浓、对比/饱和接近 FRV/QuickLook；EXIF 卡在图片内左上；状态 RAW 色彩（RAW 精解按钮蓝）。
- RAW OFF 全尺寸 JPEG 模式保留（DSC00161：`embeddedSettle ... 8640x5760` → `相机 JPEG raw=false`）。

### 仍与 FRV 有差距（后续可做）
- FRV 默认可每帧 GPU RAW + 预取 10 + RAM 缓存 20 RAW/30 JPEG；我们快切仍用内嵌预览，停稳才 GPU RAW（外接盘冷读/串行 unpack 限制）。
- FRV 默认对比/隐藏曝光按相机/曝光更细致；我们目前是统一固定参数（0.99/0.90/0.42/1.08 + USM0.35），不是逐张匹配 FRV 的 XMP/相机 profile。
- FRV 还有自动曝光校正、阴影/高光检查、锐化预设2、颜色管理、双窗口、RAW 缓存/XMP 等。下一步可做：FRV 式自动曝光/逐张相机 profile、Sharp toggle、GPU 全 RAW 显示层（CAMetalLayer）和更深 RAW LRU 预取。

## 2026-12-19 v0.18.0：FRV 式 GPU RAW 常态——并行 unpack + GPU RAW 主路径 + 8-ahead GPU prefetch

### 用户反馈（第十二轮）
- “raw精解是常态，frv到底是不是这样，frv我也是同样读外部固态，但是别人也挺顺的，问题出在哪里”

### 诊断：FRV 是 RAW 常态吗？差在哪？
- FRV 手册与 prefs：`GPUProcessing2=1`、`GPUHalfBayer=0`、`GPUParallelUpload=1`、`PrefetchDepth2=10`、`RawCacheSize2=20`、`JpegCacheSize2=30`、`ToneCurveType=4`、`defaultsContrastEnable=1`；状态栏 `R I` 白色字母是当前表示，默认 RAW 显示带 S 曲线+Adobe hidden exposure+sharpening（与内嵌 JPEG 亮度/对比相关）。所以 FRV 默认确实是 **RAW 常态**，只是外观像 JPEG。
- 我们的真实瓶颈（warm page cache、单张 GPU RAW 4320 fit，`YUZE_GPU_TIMING=1`）：
  `unpack+scan=53–57ms upload=8–11ms demosaic=6–20ms sharpen=3–14ms readback=19–21ms cg=0ms total=95–110ms`
  全尺寸：`unpack+scan=53–54ms upload=10–11ms demosaic=20–70ms sharpen=10–30ms readback=87–89ms total=185–252ms`。
  说明：GPU 计算本身并不慢；`unpack+scan`（LibRaw open/unpack + 全像素 rawMax 扫描）约 53ms、`readback`（GPU→CPU getBytes）fit 20ms/full 89ms；再经 CGImage→CALayer/CA 上传，无法 direct display。
- 之前 v0.13–v0.17 的架构：所有 LibRaw（含 unpack）共用一把 `g_libraw_mutex` → 串行 53ms；RAW 模式快切仍用内嵌预览（GPU RAW 只停稳后执行）；GPU RAW prefetch 默认关闭；gpuRawFit 4320px 输出 50MB；导致“不是 RAW 常态、hold 慢”。
- FRV 顺的原因：RAW 默认 + GPU 直接显示（无回读）+ 深预取 10 + RAM 缓存 20 RAW/30 JPEG + GPU upload parallel；同样外部 SSD 冷读仍有带宽上限，但 FRV 的深层预取/缓存把等待藏起来。

### 本次改动
1. **去掉 unpack-only 的全局串行锁**（`birdcull_raw.c`）：`cb_unpack_raw` / `cb_free_bayer` 不再拿 `g_libraw_mutex`（独立 LibRaw handle；只有 unpack/扫描，不进入 OpenMP `dcraw_process`）。独立 C 压测 `/tmp/parunpack`：单线程 21.27 files/s，2 线程 42.75，4 线程 **58.95 files/s**，4 线程跑 24 次无崩溃；CPU dcraw_process/preview 提取仍保留 g_libraw_mutex。
2. **GPU RAW 变成 ARW 默认主路径**：`AppState.select` 的 `useGpuRaw` 去掉 `YUZE_GPU_PREVIEW` 环境门控，默认 `isARW && rawMode && GPURenderer.isAvailable`；`prefetchGpuRaw` 同样默认开启。fit/zoom 快切均走 GPU RAW（fit gpuRawFit / zoom gpuRawZoom / hold 用 gpuRawFit），不再先用内嵌 JPEG；zoom 停稳再升 full GPU RAW（`RAW 精解`）。
3. **GPU RAW fit 分辨率为显示级 2048px**（`gpuRawFit maxPixel` 4320→2048，A1 2048×1366，11MB readback vs 50MB）：1280×800 窗口 fit 图片约 2012×1344 Retina 像素，2048 足够清晰；`YUZE_GPU_FIT_PIXEL` 可调。实测内盘 20 张：2048 **28.9fps** vs 4320 19.9fps。
4. **GPU RAW 预取加深到 8 ahead + 1 behind、3 lanes**（`startPrefetch` 的 prefetchGpuRaw 分支；embedded 模式仍保留 3+1 最优）；GPU RAW LRU 仍 physical/8 最多 48 项（fit 2048 11MB × 48 ≈528MB，能存多数邻图）。AppState prefetch task 取消不会取消 DecodeService 的 detached GPU task（in-flight 去重继续并缓存）。
5. 保留：v0.17 的 FRV 风格 tone chain（S 曲线/hidden exposure/saturation/USM）、并行 unpack 安全测试、RAW OFF 全尺寸相机 JPEG、EXIF 锚定图片左上（v0.16.1）。`YUZE_HOLD_DELAY_MS` 为压测前等待 prefetch 的调试钩子。

### 实测（v0.18.0）
- `swift build` + `build_app.sh` 通过；0.18.0(20)。
- **内盘 /tmp/yuze_fast6（20 张 A1 复制，已 warm）**：GPU RAW 主路径 fit hold 2000ms → **19 帧/672ms = 28.3 fps**，`holdSettled RAW 色彩 缓存命中 raw=true`（4320 分辨率下仅 19.9fps；2048 显示级使 RAW 常态接近 30fps）。
- **外接 <external> 观鸟/1（63 张 A1）**：GPU RAW 主路径 fit hold 2500ms 冷启动 **19帧/2620ms=7.2fps**；先等 1500ms 让 prefetch 预热后 **41帧/2569ms=16.0fps**；zoom hold 冷 7.7fps；4 lanes 在外部盘更差（11.1fps），保持 3 lanes。说明外部 SSD 冷读/并行带宽仍限制 hold 极速；单张首帧 106–240ms；正常慢速翻阅靠 8-ahead prefetch/缓存可接近 FRV 手感，持续 30fps hold 在冷外盘受 I/O 物理上限。
- Metal 无编译错误；多轮并行 unpack 无崩溃；`YUZE_GPU_TIMING=1 YUZE_ZOOM_START=actual` 全尺寸 185–264ms `RAW 精解`。
- 仍需下一步：**CAMetalLayer 直接显示 GPU RAW**（消除 fit readback 20ms/full 89ms + CGImage/CA 上传）、GPU RAW texture 缓存/预取（不每次 CGImage 化）；进一步减少 C 桥接 `unpack+scan` 53ms（rawMax scan 可优化/并行；open_file 元数据）；更大 RAM 缓存（FRV RawCache20）。当前先把 RAW 常态做到 28fps 内盘/16fps 外盘 warm；外盘 cold 7fps 是剩余差距。

### 版本 / 文档
- 版本 0.18.0(20)；ContentView v0.18；README v0.18.0；v0.17 文档/截图备份 `_backup/v0.17/`；screenshot-fit 沿用 v0.17 的 GPU RAW 色调截图（视觉同源）。

## 2026-12-19 v0.19.0：CAMetalLayer 直显 GPU RAW texture（去掉 getBytes→CGImage→CA 上传）

### 用户目标
- “做，能做尽量做，最终目标是取代frv”：把 GPU RAW 从“GPU 渲染→CPU 回读→CGImage”改为 CAMetalLayer 直接显示。

### 修改
- **`GPURawRenderer.swift`**
  - 新增 `GPURawTexture { texture: MTLTexture, width, height, pixelSize(full dims), byteSize }`。
  - 原 `render` 重构为 `renderTexture(url,maxPixel:) -> GPURawTexture?`：unpack→上传 r16Uint→rawDemosaic（相机 WB/effectiveMax/gain + FRV tone）→unsharp 第二 pass → **返回 finalTex，不 getBytes、不建 CGImage**。`YUZE_GPU_TIMING=1` 打印 `GPU_TIMING_TEX`.
  - 保留 `render` 兼容包装：调用 renderTexture 后 getBytes+CGImage（仅 fallback/测试；`GPU_TIMING_READBACK`）。
- **`MetalPhotoPresenter.swift`（新）**：独立 Metal device/queue/render pipeline（bgra8Unorm）；vertex 全屏三角 + fragment 按 drawable 像素坐标把源 texture 映射到 `destOrigin/destSize`（viewport 大小 drawable，fit/zoom/pan 都只渲染视口 ~2K×1.3K，不生成 50MP drawable）；框外填背景色；线性采样 sRGB。`present(texture,dest,viewBounds,scale,layer)`。
- **`DecodeService.swift`**：新增 `gpuTexCache/LRU/Bytes/InFlight`（与 gpuRaw 同预算 physical/8、最多48项）；`gpuRawTexture(for:maxPixel:priority:)` 在 `Task.detached` 调 `GPURawRenderer.shared.renderTexture`；`gpuTextureFit`（2048，可 `YUZE_GPU_FIT_PIXEL`）、`gpuTextureZoom`（2560）、`gpuTextureFull`（nil=full）。
- **`AppState.swift`**：新增 `@Published currentGPUImage/currentGPUFitImage: GPURawTexture?`；GPU 主分支 `select` 改为 `gpuTextureFit/gpuTextureZoom` 并设置 GPU 字段（不再 CGImage）；`prefetch` GPU 分支改用 `gpuTextureFit/Zoom`；`scheduleRawSettle` zoom 分支/`ensureFullRawForCurrent` 优先 `gpuTextureFull` → `applyFullGPUTexture`（`currentGPUImage=texture`、status RAW精解）；所有 CGImage 路径（preview/rawHalf/GPUPreview/fullRaw/embedded settle/ensureZoomPreview/openFolder/failDecode）都清零 GPU 字段；`showLoadingBadge` 条件包含 GPU 字段。
- **`PhotoCanvasView.swift`**：`PhotoCanvasView`/`PhotoNSView.setImage` 增加 `gpuImage/gpuFitImage` 参数；PhotoNSView 持有 `metalLayer = CAMetalLayer()` + `metalPresenter = MetalPhotoPresenter()`（只 add 到 layer 顶层；bgra8Unorm/framebufferOnly/最大3 drawable/sRGB colorspace）；`updateImageLayer` 选择 `gpuDisplay = (manualRatio != nil) ? (gpuImage ?? gpuFitImage) : (gpuFitImage ?? gpuImage)`；GPU 存在且 presenter 可用时：metalLayer.frame=bounds、drawableSize=bounds*backingScale、present(texture,dest,viewBounds,scale)、隐藏 imageLayer/取消 crossfade、返回；否则隐藏 metalLayer 走原 CGImage/CA 路径。`publishZoomState` 与 `setRatio` 的 has-image guard 加入 gpuImage/gpuFitImage（修过：`YUZE_ZOOM_START=actual` 无反应是因为 setRatio 仍只认 CGImage，现已修复）。EXIF 仍由 SwiftUI 覆盖层按 viewer.fitImageRect 锚定。
- `ContentView` 传 `state.currentGPUImage/currentGPUFitImage`。
- 版本 `0.19.0 (21)`；ContentView v0.19；README v0.19；v0.18 文档备份 `_backup/v0.18/`；截图 `/tmp/yuze_direct_fit.png`（2560×1600 direct fit）→ `docs/screenshot-fit.png`；另 `/tmp/yuze_direct_100.png` 100% 截图验证。

### 验证
- `swift build`、`build_app.sh` 通过；0.19.0(21)。
- **单帧 GPU timing（DSC00161，直接 texture）**：fit 2048×1368 `unpack+scan=57ms upload=9ms demosaic=6ms sharpen=1ms readback=0 cg=0 total=75ms`（v0.18 同阶段需 95–110ms）；full 8660×5784 `unpack+scan=42ms upload=10ms demosaic=45ms sharpen=38ms total=136ms`（v0.18 185–264ms，readback 89ms 消失）；`gpuTex full 136ms` → selftest `raw-status RAW 精解`。
- **截图**：`/tmp/yuze_direct_fit.png` fit 正常无镜像、EXIF 卡仍位于图片内左上角、状态 `8660 × 5784 RAW 色彩 81ms`；`/tmp/yuze_direct_100.png` 100% 全尺寸 texture 显示正常（中心裁切、鸟清晰）、EXIF 在视口左上、状态 `RAW 精解`。
- `YUZE_AUTOTEST_ZOOM=1`：zoom-in 29% → zoom-actual 100% actual=true → zoom-out 80% → zoom-fit 23%；raw-status RAW精解；无崩溃。
- RAW OFF camera JPEG fallback 验证：`SELFTEST first ... 8640×5760 72ms` → `holdSettled 8640 × 5760 · 相机 JPEG raw=false`。
- **性能（当前 v0.19 直接 Metal）**：内盘 /tmp/yuze_fast6 20 张 warm GPU RAW 主路径 fit hold 2000ms → **25.2fps**（v0.18 CGImage 回读路径 28.3fps；CAMetalLayer present 与 compute 共用 GPU，frametime 仍受 GPU/unpack 限制；单帧 latency 75ms 比 95–110ms 明显更低）；外部 <external> 观鸟/1 fit hold 冷 **7.2fps**、先 1.5s prefetch **15.6fps**；外部 zoom hold 7.4fps。外部冷仍受 SSD 带宽和 unpack/open 33–57ms 限制；下一步继续优化：unpack/upload 与显示/计算并行、GPU 端 prefetch pipeline、降 fit GPU 计算量（demosaic+USM 换更快算法/合并 pass）、更大 RAM texture cache（FRV RawCache20）、避免 SwiftUI 主线程每次状态更新等。
- 结论：已打通真正 GPU direct display（viewport-sized CAMetalLayer，无 CPU 回读/CGImage/CA 上传），是取代 FRV 的正确渲染底座；持续 30fps 仍受 GPU 计算+LibRaw unpack+外接盘带宽三者共同限制，继续下一步优化。

## 2026-12-19 v0.19.1：GPU RAW 并发闸门 + CAMetalLayer 重复 present 去重

### 背景（继续优化）
- v0.19 直显后单帧 GPU fit 75ms / full 136–153ms；继续压 hold/预取稳定性。
- 发现 AppState 在每次 select 时取消并重建 prefetch task，但 DecodeService 里 `Task.detached` 的 GPU texture 解码不会随调用者取消；长时间 hold 时每一次 select 都可能为 8 个未来目标启动新 detached 解码，导致同时几十个 unpack（每个持有 100MB LibRaw raw buffer）并发，外接盘/CPU/内存互相踩。
- 另 `@Published` 多个状态更新会让 SwiftUI 在一次帧里多次 updateNSView；每次 updateImageLayer 都调用 `nextDrawable()` + present，重复 present 抢占 GPU。

### 修改
- `DecodeService.swift`：
  - `gpuTexConcurrency`（默认 **3**，`YUZE_GPU_WORKERS` 1..6 可调）；`gpuTexActive` + `gpuTexHighWaiters` / `gpuTexLowWaiters` + `CheckedContinuation` 实现异步信号量（不阻塞 actor）。
  - `gpuRawTexture(for:)` 改为：先查 cache/in-flight；否则建 detached task，task 内 `await acquireGpuSlot(high: priority >= .userInitiated)` → 再查 cache → `GPURawRenderer.shared.renderTexture` → `finishGpuTex`（`releaseGpuSlot` + store + trace）；高优（主路径 userInitiated）优先于低优（utility prefetch）。限制同时 unpack+GPU 的任务数，避免几十个 100MB raw 在内存里。
- `PhotoCanvasView.swift`：`updateImageLayer` 的 GPU CAMetalLayer 分支增加 present 去重：
  - `lastPresentedTexture`（weak 防对象地址复用）、`lastPresentedDest`、`lastPresentedBounds`、`lastPresentedScale`；只有 texture 变化、dest、bounds、scale 或 drawableSize 改变或 metalLayer 被隐藏时才 `nextDrawable/present`；退回 CGImage 或 guard 失败时清 `lastPresentedTexture`。避免一次帧被 SwiftUI 多次 update 重复 present；不改变画面更新逻辑。
- 版本 `0.19.1 (22)`；ContentView v0.19.1；v0.19.0 文档/截图备份 `_backup/v0.19.0/`；`docs/screenshot-fit.png` 更新为 `/tmp/yuze_v0191_fit.png`（直显 fit，status RAW色彩 78ms）。

### 验证
- `swift build -c release` + `build_app.sh` 通过；0.19.1(22)。
- zoom selftest：zoom-in 29% → zoom-actual 100% actual=true → zoom-out 80% → zoom-fit 23%；raw-status `8660×5784 RAW 精解`；full texture `GPU_TIMING_TEX ... 8660x5784 unpack+scan=52ms upload=10ms demosaic=37ms sharpen=52ms readback=0 cg=0 total=153ms`。
- fit 截图 `/tmp/yuze_v0191_fit.png`：显示正常、无重复/陈旧画面（present 去重未导致漏画）、EXIF 在图片内、状态 `RAW 色彩 · 78 ms`。
- hold 测试（受系统页缓存/负载影响波动）：
  - fast20 内盘复制文件 warm 状态曾测到 **29.4fps**（lanes=3，2000ms/19 帧 646ms）；加 gate/dedupe 后同一目录 11–24fps（多次运行 page cache 被别的测试驱逐、后台负载导致 unpack+scan 65–240ms 而非 warm 33–57ms）；external 观鸟/1 warmup 1500ms：gate3 16.3fps（单次）；cold 7.6fps；zoom hold cold 7.5fps。
  - 说明：直显单帧延迟（fit ~75ms、full ~136–153ms）稳定；hold 数值目前受外部/内部盘页缓存、其他进程和并发 100MB unpack 影响较大，gate 让内存和并发有上界。下一步继续做真正可验证的吞吐优化（unpack/upload 流水线、GPU 端缓存更多、预取策略/取景分辨率、减少每帧 SwiftUI 状态发布）。

## 2026-12-19 v0.20.0：Bayer 原始 texture 复用 + 5-tap cross USM + 96 项 GPU texture LRU

### 目标（继续优化，v0.19.1 之后）
- 100% 放大/停稳会再次从磁盘 unpack 同一张 RAW；fit 渲染完丢掉 Bayer 100MB texture 太浪费。
- full 的 3×3 USM 读 9 邻域，50MP 耗时 ~52ms；换 5-tap cross 降内存带宽。
- GPU texture LRU 上限 48 张：A1 63 张 fit 2048 texture（≈11MB/张）缓存不了整文件夹。

### 修改
- `GPURawRenderer.swift`：
  - 新增 `private final class BayerCacheEntry`（MTLTexture `r16Uint` + rawW/rawH/imgW/imgH/left/top/filters/black/white/preMul/rgbCam）和线程安全 `bayerLock` + `bayerCache` + `bayerOrder` 2-entry LRU。
  - `renderTexture(_:maxPixel:cacheBayer:)`：若 `cachedBayer(url.path)` 命中，直接使用已上传的 Bayer texture/元数据（unpack/upload 都 0ms）；未命中才 `cb_unpack_raw` + `createTexture/replace`；仅 `cacheBayer=true` 时 `storeBayer`（2 项）。prefetch 走 `cacheBayer=false` 不污染/驱逐当前 raw。
  - `DecodeService.gpuRawTexture` 传 `cacheBayer: isMainPriority`（priority >= userInitiated）；所以主路径 fit → 100%/zoom 复用同一 Bayer texture。
  - `unsharp` kernel 从 3×3 9 reads Gaussian 改为 5-tap cross：`blur=(4*center + N+S+E+W)/8`，`out=c+0.35*(c-blur)`；更少内存访问（全尺寸 sharpen 52ms→31–38ms）。
  - `DecodeService.gpuRawCountLimit` 48→**96**：fit 2048×1368×4≈11MB，96 项≈1GB，在 2GB GPU RAW 预算内可容纳整个 63 张 A1 文件夹的 fit texture；回看已浏览过的照片直接 cache hit。
- 版本 `0.20.0 (23)`；ContentView v0.20；v0.19.1 文档/截图备份 `_backup/v0.19.1/`；docs/screenshot-fit.png 暂沿用 v0.19.1 fit（外观一致）。

### 验证（v0.20.0）
- `swift build` + `build_app.sh` 通过；0.20.0(23)。
- `YUZE_GPU_TIMING=1 YUZE_ZOOM_START=actual YUZE_FOLDER=/tmp/yuze_161 YUZE_AUTOTEST=0 YUZE_RAW=1`：
  - fit 主路径 `GPU_TIMING_TEX 2048x1368 unpack+scan=70–106ms upload=0–9ms demosaic=16–19ms sharpen=1–2ms total=91–127ms`（`cacheBayer=true` 存下 Bayer）。
  - full 复用 Bayer：`GPU_TIMING_TEX 8660x5784 unpack+scan=0ms upload=0ms demosaic=51–95ms sharpen=31–38ms total=82–134ms`（之前同条件下 136–153ms；冷负载高时 demosaic 变慢）；selftest `raw-status 8660×5784 · RAW 精解`。
- 100% 截图 `/tmp/yuze_v020_100.png`：全尺寸直显清晰、颜色/锐度正常、EXIF 遮罩位置正常。
- zoom selftest（v0.19.1 build 上）正常 29→100→80→fit；v0.20 结构仅加缓存，无 UI 改动。
- 下一步：继续优化 unpack 并行/流水线、缓存当前缩放 full texture、GPU 端预取/更多 LRU，以及外部 SSD prefetch 的稳定性。

## 2026-12-19 v0.21.0：去掉 RAW 精解按钮；触控板捏合围绕当前中心；EXIF 卡片压缩

### 用户反馈（切图体验已经很像了）
1. “精解可以去掉不用”。
2. “双指放大…好像是根据鼠标位置进行放大的”——希望围绕已经选好的中心放大。
3. “exif 的占比有点大，字不大，空白太多”。

### 修改
- **移除顶栏「RAW 精解」按钮**（ContentView.topBar）：GPU RAW 现在是常态默认（rawMode 默认 true，不再有 UI 开关）；`setRawMode` 保留仅作内部/环境测试（`YUZE_RAW=0` 才走相机 JPEG fallback）。所有状态文案统一成 `… · RAW 色彩`（原来全尺寸 `RAW 精解` 字样改为 `RAW 色彩`）；`applyFullRaw`/`applyFullGPUTexture` 状态更新。顶栏现在只剩 文件名/计数/缩放控件，更干净。
- **触控板双指捏合（magnify）**：`PhotoNSView.magnify(with:)` 从 `setRatio(currentRatio*factor, anchor: point)` 改为 `setRatio(..., anchor: nil)`；`setRatio(anchor:nil)` 保留当前 `center`（已在手动缩放时选定）并在 fit 时取图片中心；⌘+滚轮仍保留鼠标锚点缩放（`scrollWheel` 未改）。
- **紧凑 EXIF 卡片**（ContentView.exifPanel / exifOverlay / compactExifRow）：
  - 去掉 3 列 Grid + 头部 Spacer 扩宽；改为单列 4 行：`相机`、`镜头`、`参数`（`exif.settingsLine` 合并 焦段·光圈·快门·ISO·EV）、`时间`。
  - header 改为文件名 + `8660×5784 · ARW` 紧邻（无 Spacer）；字号 label 9.5、value 11、filename 11 mono；`compactExifRow` label 固定宽 27pt，行距 3。
  - 卡片最大宽度 **620 → 320pt**（还受图片宽度−24 限制）；padding 水平 10 / 垂直 7（原 12/9）；圆角 7；背景 0.48；曝光一行减少空白和高度。
  - 锚定逻辑不变（fit 跟随图片实际左上角，手动缩放视口左上，v0.16.1/viewer 观察）。
- 版本 `0.21.0 (24)`；ContentView v0.21；README v0.21；v0.20.0 文档/截图备份 `_backup/v0.20.0/`；截图 `/tmp/yuze_v021_fit.png`（2560×1600，1280×800 窗口，DSC00161）→ `docs/screenshot-fit.png`。

### 验证
- `swift build -c release` + `build_app.sh` 通过；0.21.0(24)。
- 截图：顶栏无 RAW 精解按钮；EXIF 卡片约 320pt 宽，四行紧凑，无大空白、无重叠（crop 检查 `/tmp/exif_compact_crop.png`）；仍位于图片左上角内。
- zoom selftest：29% → 100% actual=true → 80% → fit 23%；raw-status 统一 `RAW 色彩`；`YUZE_ZOOM_START=actual` first 97ms → `8660×5784 RAW 色彩`（全尺寸 GPU 仍然工作）。
- magnify 中心逻辑无法用无触控板/无辅助权限的自动化直接注入验证；代码路径已改 anchor:nil 并保持 ⌘滚轮指针锚定，待实机双指确认。

## 2026-12-19 v0.22.0：星级筛选 + GPU RGB 直方图

### 用户需求
- 增加星级筛选功能、直方图；并询问 FRV 底部按钮含义、哪些值得做、FRV Preferences 面板设置有没有必要。

### 修改
- **星级筛选（非破坏）**
  - `AppState`: `@Published var ratingFilter: Int = 0`、`allFiles: [URL]`、`allFileCount`；openFolder 重置 filter/allFiles；scan 后 allFiles=scan.files、files=filtered。
  - `setRatingFilter(_:)` + `rebuildFilteredFiles(prefer:)`：0=全部，1...5=只显示 `ratings[path] >= N`；取消 main/prefetch/settle/rawFull 任务并 increment selectionGeneration；优先保留当前照片（仍满足时），否则取原顺序中最近的符合项；若 filter 后为空则清空显示并提示 `没有 ≥N★ 的照片`；清空所有任务但不删文件/不改 XMP。
  - `setRating`: 保存 XMP 后若 filter>0 且当前照片掉出筛选范围/新评分改变可见性 → rebuild；`loadRatings` 完成后若 filter>0 自动 rebuild（解决 XMP 异步加载期间 filter 为空）。
  - UI：底栏 stars 后新增菜单（全部照片 / ≥★…≥★★★★★），激活时橙黄色显示 `≥N★`；旁边显示 `筛选 x/总数`；不删任何文件。
  - 自测 hook `YUZE_AUTOTEST_FILTER=N [YUZE_AUTOTEST_FILTER_RESET=1]`。
- **RGB 直方图**
  - 新 `Sources/YuZe/Histogram.swift`：`HistogramData`（3×256 bins）+ `HistogramData.from(cgImage:)`（CPU 192px 降采样直方图，用于 CGImage/JPEG fallback）+ `HistogramCard` SwiftUI Canvas（RGB 面积+描边，sqrt/98.5% 归一化，64 buckets）。
  - GPU RAW 直方图直接在 GPU 上统计：`GPURawRenderer` 新增 Metal compute kernel `histogram`（对 finalTex 取样，约 120k 样本；atomic_uint[768]，每次 dispatch 读回仅 3KB，不读回整张图）；新增 histogramPipeline；`GPURawTexture.histogram: HistogramData?`（renderTexture 末尾 `makeHistogram`）。`render` 兼容包装同样携带。
  - `AppState` 新增 `@Published histogram: HistogramData?`、`showHistogram=true`；各路径同步：GPU branch `gpu.histogram`、applyFullGPUTexture `texture.histogram`、CG/JPEG 路径 `HistogramData.from(cgImage:)`（preview 快速帧置 nil，停稳/全尺寸时更新）。openFolder/failDecode/空筛选清 nil。
  - UI：图像右上角内紧凑直方图卡（176×84，半透明黑，RGB 三色曲线；fit 时跟随图片实际右上角，手动缩放时贴视口右上角，GeometryReader 计算 right inset/top inset）；底栏新增「直方图」开关（默认显示）。
- 版本 `0.22.0 (25)`；ContentView v0.22；v0.21.0 文档/截图备份 `_backup/v0.21.0/`；截图 `/tmp/yuze_v022_fit.png`（2560×1600，直方图在图片右上、EXIF 左上、底部星级筛选「全部」与「直方图」）→ `docs/screenshot-fit.png`。

### 验证
- `swift build -c release` + `build_app.sh` 通过；0.22.0(25)。
- 星级筛选 fixture `/tmp/yuze_tree/2026.11.29观鸟`（1 张 4★、1 张未评级）：`YUZE_AUTOTEST_FILTER=4` → `filter requested=4 files=1/2 index=1 current=DSC00001.ARW`；reset → `files=2/2 current=DSC00001.ARW`；`FILTER=5` → `files=0/2 current=nil status="" message=没有 ≥5★ 的照片`。
- 截图验证 RGB 直方图曲线非空（红/绿/蓝峰形可见）；底栏星级筛选和直方图开关显示正常；GPU Metal 无 compile error（histogram kernel 正常）。

### FRV 底部栏对照（供回答用户）
- `DSC00161.ARW · 8628x5752`：当前文件与显示缓冲尺寸；`R I`：RAW / Internal JPEG 表示，白字为当前（v0.21 起我们 RAW 常态无开关）；`− zoom +`：缩放；`USM`：屏幕锐化开关（我们 GPU USM 默认开）；`E D`：focus peaking 两种（高对比边缘/细节）指示；`S H L`：Shadow boost / Highlight inspection / Linear display；`− 0.00 EV +`：曝光预览校正；`As Shot`：白平衡预设；`4816K/49`：内存/缓存占用统计（FRV 状态栏；非必需）；`↓ 0 ↑`：对比度档位（Variable Contrast -5..+5，0 默认）；旋转 `0°`；右侧布局/多窗口/全屏/面板/设置按钮。
- FRV Preferences 截图（Panels）：面板字号/配色、Tab 隐藏面板/底栏、面板外透明禁用、切图时淡化直方图/统计/EXIF、启动恢复隐藏状态、Filmstrip 字号/居中——大部分是外观/面板工作区个性化，对羽择当前精简界面没必要照搬；值得以后做的是 `Tab` 隐藏所有 HUD 临时净看、切图时淡化/隐藏 HUD、记住 HUD 显示开关。
- 推荐优先级：已有（直方图、星级筛选、缩放、锐化）；下一步值得做：① 高光/暗部溢出提示 H/S（拍鸟曝光很实用）；② 曝光预览 EV 调整；③ 对比度档位；④ USM 开关与 Focus peaking；⑤ 白平衡预设/旋转/多窗口/主题面板设置暂不需要。

## 2026-12-19 v0.23.0：EV 曝光预览 + 高光/暗部溢出提示 + USM 开关

### 用户
- “开干”（按上一轮优先级：H/S 溢出、EV 曝光预览、USM 开关；对比度档位/Focus peaking 留待后续）

### 修改
- **EV 曝光预览（不改写照片）**
  - `AppState`: `@Published exposureEV: Double=0`、`adjustExposure(_:)`（±0.33 步进，-3…+3，四舍五入 0.01）、`resetExposure()`；`reloadGPUAdjustments()` 只对 RAW GPU 当前照片重新 `select` 以新参数渲染。
  - `GPURawRenderer.renderTexture(..., exposureEV: Float=0, usmEnabled: Bool=true)`：新加 kernel buffer18 `exposureGain=powf(2, exposureEV)`，在线性 RGB 乘 `gain * exposureGain` 后再做 sRGB/tone/histogram。
  - `DecodeService.gpuRawTexture/gpuTextureFit/Zoom/Full` 加 `exposureEV/usmEnabled` 参数，GPU texture LRU key 包含 `Int(exposureEV*100)|usm`，不同调整不会误用旧缓存；BayerCache 仍只按 URL 复用。
  - AppState 的 GPU 主分支、prefetch、scheduleRawSettle full、ensureFullRawForCurrent 都传当前 `exposureEV/usmEnabled`（prefetch 捕获常量）。
  - UI 底栏 `− EV +0.00 +`：−/+ 调整 0.33 EV，点击读数恢复 0；非 0 时读数变亮。
- **USM 开关**
  - `AppState.usmEnabled` 默认 true + `toggleUSM()`；关闭时 `renderTexture` 跳过第二个 Metal unsharp pass（更快）；同样进入 texture cache key 与重新 select。
  - 底栏 `USM` 按钮；开启白/关闭暗。
- **高光/暗部溢出提示**
  - `AppState`: `highlightClipping/shadowClipping` 默认 false；`clipMode = (highlight?1:0)|(shadow?2:0)`；底栏按钮 `高光`（激活橙红）/`暗部`（激活蓝）。
  - `MetalPhotoPresenter.PresentUniforms` 加 `clipMode: Float`；present fragment：采样后若 `max(r,g,b) >= 0.985` 且 highlight 开 → 红色 `(1,0.18,0.12)`；若 `max <= 0.025` 且 shadow 开 → 蓝色 `(0.16,0.52,1)`；只改显示，不改 GPU texture/直方图。
  - `PhotoCanvasView` 新 `clipMode` 输入传给 PhotoNSView/setImage；`lastPresentedClip` 参与 present 去重，切换提示会立即重画。
- 调试启动钩子：`YUZE_START_EV=1.3`、`YUZE_CLIP=high|low|both`（bootstrap）。
- 版本 `0.23.0 (26)`；ContentView v0.23；v0.22.0 文档/截图备份 `_backup/v0.22.0/`；`docs/screenshot-fit.png` 更新为 `/tmp/yuze_v023_fit.png`（底栏新控件、直方图、紧凑 EXIF）。

### 验证
- `swift build -c release` + `build_app.sh` 通过；0.23.0(26)。
- 正常截图 `/tmp/yuze_v023_fit.png`：底栏 `− EV +0.00 + | USM | 高光 | 暗部 | EXIF | 直方图 | …` 在 1280×800 下完整显示；直方图/EXIF 正常。
- 溢出集成截图：`YUZE_START_EV=1.3 YUZE_CLIP=both YUZE_RESIZE_WINDOW=1280x800 YUZE_FOLDER=/tmp/yuze_161` → `/tmp/yuze_v023_clip.png` 显示明显红色高光块、少量蓝色暗部像素、底栏 `EV +1.30` 和高光/暗部激活色；直方图随 EV 变化；无 Metal 编译错误。
- 未做（后续）：对比度档位（Variable Contrast -5…+5）、Focus peaking E/D、白平衡预设/旋转/多窗口。

## 2026-12-19 v0.24.0：对比度档位（Variable Contrast -5…+5）+ Focus peaking（E/D）

### 修改
- **对比度档位**
  - `AppState`: `@Published contrastGrade: Int=0`、`adjustContrast(_:)` clamp -5…+5、`resetContrast()`；`reloadGPUAdjustments()` 重新 select 当前 RAW；`YUZE_START_CONTRAST` 调试钩子。
  - `GPURawRenderer.renderTexture(contrastGrade:)`：`contrastK = clamp(0.90 + grade*0.08, 0.30, 1.50)`。初版系数 0.16 在 +3 时暗部压黑/噪点过大，实拍截图后改为 0.08 更接近 FRV +3 的可接受观感。
  - `DecodeService` gpuTexture 系列加 `contrastGrade` 参数，GPU texture cache key 包含 grade（连同 EV/USM）；AppState 主分支/预取/settle/full 都传。
  - UI 底栏 EV 后新增 `− 对比 +0 +`（±1 档，点中间读数归零）；右端提示精简为 `←→ 连播 · Z 适应/100% · 0–5★ · −+ 缩放`，1280×800 下全控件可见。
- **Focus peaking（对焦峰值）**
  - `AppState.focusPeakingMode`（0 off / 1 高对比边缘 E / 2 细微细节 D / 3 both）+ `cycleFocusPeaking()`；底栏 `峰值` 按钮颜色：关灰、E 绿、D 红、both 黄；`YUZE_FOCUS` 调试钩子。
  - `MetalPhotoPresenter`：PresentUniforms 增加 `focusMode`；fragment 在采样后取上下左右 4 邻居亮度：
    - E 高对比边缘（绿 `0.12,1.0,0.32`）：`grad=|lr-ll|+|ld-lu| > 0.22 && l > 0.06`；
    - D 细细节（红 `1.0,0.22,0.18`）：`detail=|4l-ll-lr-lu-ld| > 0.12 && grad > 0.04 && l > 0.08`；
    - both 优先 E 显示；只改显示不改 GPU texture/直方图。
  - 初版阈值 0.11/0.055 在 100%+对比+3 时满屏绿红（噪声全被标出）；实拍后提高到 0.22/0.12 并加入 l/detail 限制，100% 正常对比下只描出枝条/鸟羽真实边缘，较接近 FRV。
  - `PhotoCanvasView` 增加 `focusMode` 输入与 `lastPresentedFocus` present 去重；ContentView 传 `state.focusPeakingMode`。
- 版本 `0.24.0 (27)`；ContentView v0.24；v0.23.0 文档/截图备份 `_backup/v0.23.0/`；docs/screenshot-fit.png 更新为 `/tmp/yuze_v024_fit.png`（含对比、峰值按钮）。

### 验证
- `swift build -c release` + `build_app.sh` 通过；0.24.0(27)。
- 正常截图 `/tmp/yuze_v024_fit.png`：底栏 `EV +0.00 | 对比 +0 | USM | 峰值 | 高光 | 暗部 | EXIF | 直方图 …` 完整显示；直方图、EXIF、星级筛选正常。
- Focus + contrast 调试截图：`YUZE_FOCUS=3 YUZE_ZOOM_START=actual`（100%）→ `/tmp/yuze_v024_focus.png`：绿色边缘/少量红色细节只出现在枝条/鸟轮廓/羽毛，背景干净；`对比 +0`；峰值按钮黄。另测试 `YUZE_START_CONTRAST=3 YUZE_FOCUS=3` 初版画面过激，调整阈值/系数后重截验证。
- 未做：白平衡预设、旋转、多窗口、Preferences 类外观设置。

## 2026-12-19 v0.25.0：连拍对比（2–4 张）+ 复制/移动照片（带 XMP）

### 修改
- **连拍对比**
  - `AppState`: `compareEnabled/compareAnchorIndex`、`toggleCompare()`、`shiftCompare(_:)`、`pickCompare(_:)`、`closeCompare()`；`compareImage(for:)` ARW 用 `decode.gpuRawFit`（GPU RAW 直方图/色调一致），JPG 用 `decode.images(...).full`；openFolder/rebuildFiltered 关闭 compare。
  - 新 `Sources/YuZe/CompareView.swift` `CompareOverlay`：从 `compareAnchorIndex` 起取最多 4 张，2 列网格（1 张 1 列、2 张 1 行、3–4 张 2×2），自适应 cell 高度；每格显示图像（异步 `.task(id:)` 加载、@State 缓存）、文件名、当前星级；顶部 `连拍对比 · N 张`、首尾文件名、`◀ 上一组 / 下一组 ▶ / 关闭`；点击任意格 → `pickCompare` 设为当前照片并返回单图。黑色遮罩覆盖画布；对比显示时隐藏 EXIF/直方图。
  - 顶栏新增 `对比` 按钮（`rectangle.split.2x2`，激活蓝色；文件 <2 时禁用）；调试 `YUZE_START_COMPARE=1`。
- **复制/移动照片**
  - `AppState.transferCurrentPhoto(to:move:)`：异步 detached FileManager；目标重名自动 `-1, -2…`；同时处理同名 XMP sidecar（用 `RatingStore.xmpURL(for:)`，移动到新名时跟随新文件名）；结果通过 `transferNotice` toast 显示 3.2s。
  - 移动成功：从 allFiles 移除并删除 ratings 项，按当前 ratingFilter 重建 files，关闭对比，选择下一个/同 index（越界取末尾）；若文件为空则清空显示并提示；不触碰原文件内容。
  - 复制成功：列表/当前图保持不变，原文件保留。
  - UI：顶栏 `照片` 菜单 → `复制当前照片到…` / `移动当前照片到…`；`NSOpenPanel` 选文件夹，可新建目录；移动时 `NSAlert` 警告确认（目标同目录时转为复制重命名，不删除）；无当前图禁用。
  - 调试 `YUZE_AUTOTEST_TRANSFER=/path [YUZE_AUTOTEST_TRANSFER_MOVE=1]`。
- 版本 `0.25.0 (28)`；ContentView v0.25；v0.24.0 文档/截图备份 `_backup/v0.24.0/`；新增 `docs/screenshot-compare.png`（/tmp/yuze_v025_compare.png，2560×1600）。

### 验证
- `swift build -c release` + `build_app.sh` 通过；0.25.0(28)。
- `SELFTEST` copy（/tmp/yuze_transfer_src 含 DSC00080.ARW + 4★ XMP, DSC00087.ARW）：`notice=已复制…`，dest 同时出现 DSC00080.ARW + DSC00080.xmp，src 中原文件保留。
- `SELFTEST` move：`files=1/1 current=DSC00087.ARW notice=已移动…`，dest 出现 ARW+XMP，src 中 ARW/XMP 消失、余 DSC00087.ARW；匹配预期。
- Compare 截图 `/tmp/yuze_v025_compare.png`：fixture 2 张并排显示，文件名/星级（★★★★☆ / ☆☆☆☆☆）、上一组/下一组/关闭、顶栏照片菜单+对比按钮均正常；无 Metal 错误。

## 2026-12-19 v0.25.1：底部照片栏（胶片条）显示/隐藏按钮

- 用户问底部图片栏怎么开关。此前胶片条在 `files.count>1` 时固定显示（只有 env `YUZE_NO_FILM=1` 才隐藏），无 UI 开关。
- 新增 `AppState.showFilmstrip = true`；`ContentView` 主布局条件改为 `state.showFilmstrip && files.count>1 && env != 1`。
- 顶栏最左侧（侧栏按钮旁）新增第二个 pill 图标按钮 `rectangle.bottomthird.inset.filled`，active=显示胶片条；点击带 0.15s easeOut 动画 toggle，tooltip「显示 / 隐藏底部照片栏（胶片条）」。
- 隐藏时画布自动变高（NSView layout → EXIF 重新锚定），再点恢复；版本 `0.25.1 (29)`；v0.25.0 文档备份 `_backup/v0.25.0/`。

## 2026-12-19 v0.26.0：对比自选照片（⌘单选/⇧连续）+ 对比同步缩放平移

- 用户反馈：对比应可自选图片（Shift 连续选 / Command 单选多张），并且应支持同步缩放。
- `AppState`: `compareSelection: [URL]`、`lastFilmstripIndex`；`filmstripSelect(index:modifiers:)`：
  - 普通点击 = 清空为仅当前；
  - ⌘ = toggle 该 URL（可任意多张）；
  - ⇧ = 从上次点击项到当前项连续区间；点击同时把该张设为当前图（`jumpTo`）。
  - `toggleCompare()`：若 compareSelection≥2 按文件夹顺序使用自选集合（每页最多4张，`compareAnchorIndex` 作为页起点）；否则退回当前起自动4张。
  - `step()` 方向键导航清除多选；openFolder/rebuildFiltered 清空；pick/close 清空。`shiftCompare` 在自选模式下以 4 张为一页滑动（确保尾页尽量满 4 张）。
- UI：
  - FilmstripThumbnail 新增 `isSelected`：橙色描边 1.5pt + 左上角橙色勾徽标；当前照片仍蓝色描边/优先；选中项不透明度1；tooltip 提示 `⇧连续选 ⌘单选多张`。
  - ContentView filmstrip onTap 改调 `filmstripSelect(index:modifiers: NSEvent.modifierFlags)`；顶栏「对比」按钮在有 ≥2 选中时显示 `对比 N`。
  - CompareOverlay：自选模式标题 `自选对比 · N 张`，自动模式仍 `连拍对比 · N 张`；顶部缩放控件 `− 200% + 适应`；所有网格共享 @State `zoom/pan/baseZoom/basePan`：
    - `MagnificationGesture`（双指捏合）同步改变所有格 zoom（1…8×）；`DragGesture` 同步 pan（按 zoom 和 cell 大小 clamp）；缩放/平移时所有格同比例，真正同步；
    - `onChange(listKey)` 重置 fit；调整窗口/页切换自动 fit。
    - 原 Button 格改为图像区 `.onTapGesture` 选择照片（保留点击切换单图），避免与拖拽手势冲突。
  - 调试：`YUZE_START_COMPARE_INDICES=16,17,18,19`、`YUZE_COMPARE_ZOOM=2`（初始化对比缩放，用于截图验证）；`YUZE_START_COMPARE=1` 仍自动模式。
- 版本 `0.26.0 (30)`；ContentView v0.26；v0.25.1 文档/截图备份 `_backup/v0.25.1/`；`docs/screenshot-compare.png` 更新为 `/tmp/yuze_v026_comparezoom.png`（自选 DSC00200/203/209/214 4张，200% 同步缩放）。

### 验证
- `swift build` + `build_app.sh` 通过；0.26.0(30)。
- 截图 `/tmp/yuze_v026_comparezoom.png`：标题 `自选对比 · 4 张 DSC00200.ARW — DSC00214.ARW`，顶栏 `对比 4`，顶部 `200%`，四格全部放大到鸟/枝条同尺度，说明同一 zoom 状态驱动全部格；EXIF/直方图隐藏；底栏/胶片条正常。自动截图上一版 `/tmp/yuze_v025_compare.png` 仍可用。
- 实际 Shift/⌘ 点击与双指捏合/拖动手势无法自动化注入，逻辑按共享状态与 modifiers 实现，待实机手感确认。

## 2026-12-19 v0.27.0：对比展示全部自选（5+ 张不再截断为4）；对比退出更明确；按星级全选复制/移动

### 用户反馈
1. 选了 5 张对比只显示 4 张。
2. 对比中点击顶栏「照片」会弹出移动/复制菜单，无法退出对比。
3. 打好星后不知道如何全选有星的照片移动/复制到新文件夹。

### 修改
- **对比显示全部自选**：`CompareOverlay.urls` 在 `compareSelection.count>=2` 时返回全部选中（不再切片 4 张）；自动模式仍取当前起 4 张。
  - 网格动态：1 张 1 列、2 张 2 列、3–4 张 2 列、5+ 张 3 列；行数 ceil(N/cols)，cell 最小高度 150，超出进垂直 ScrollView；所有格仍共享同一 zoom/pan 同步。
  - 自选模式隐藏上一组/下一组（不再分页）；`shiftCompare` 在自选模式 no-op。顶部标题 `自选对比 · N 张`。
- **退出对比更明确**：
  - 对比激活时顶栏「对比」按钮变为 **`退出对比`**（xmark 图标，蓝色 active），点击 toggleCompare 关闭并清空多选。
  - 对比中「照片」菜单禁用并变暗，tooltip 提示先退出对比；避免在对比中弹出复制/移动菜单造成无法退出困惑。
  - 新增 **Esc 退出对比**：PhotoCanvasView/PhotoNSView 增加 onEscape 回调；keyDown 首先检查 keyCode 53，compareEnabled 时 closeCompare 并消费事件；非对比不消费 Esc。
  - CompareOverlay 头部「关闭」保留。
- **批量复制/移动（含星级筛选结果与已选照片）**
  - AppState `transferPhotos(_ urls:[URL], to: folder:URL, move:Bool)`：逐个文件 + sidecar（重名自动 -1,-2…），错误计数；`transferCurrentPhoto` 变 wrapper。移动成功移除所有已移动 src（allFiles/ratings/compareSelection），关闭对比，按 ratingFilter 重建 files，保留当前 URL（如还在）否则取最近 index；批量 notice `已复制/移动 N 张照片 → 文件夹`（失败数追加）。
  - 顶栏「照片」菜单新增：
    * Section `已选 N 张`（compareSelection≥2）：`复制已选 N 张到…`、`移动已选 N 张到…`（需要先在非对比状态下多选）。
    * Section `≥N★ 筛选结果（M 张）`（ratingFilter>0 且 files 非空）：`复制 ≥N★ 的 M 张到…`、`移动 ≥N★ 的 M 张到…`，目标为当前筛选后的全部 files。先点底栏星级筛选菜单选 ≥1★…≥5★，再点「照片」菜单即可全选该星级以上的照片批量复制/移动；移动确认框会提示 N 张及目标文件夹。
    * 保留单张复制/移动当前照片。
  - `choosePhotoDestination(move:urls:label:)` 泛化；NSOpenPanel 选目标；移动 NSAlert 确认。
  - 自测 `YUZE_AUTOTEST_TRANSFER_ALL=1`：/tmp/yuze_batch_src 3 张 ARW（2 个 5★ XMP）→ `/tmp/yuze_batch_dst` 3 张 ARW + 2 XMP，notice `已复制 3 张照片 → yuze_batch_dst`，`files=3/3 current=DSC00080.ARW`。
- 版本 `0.27.0 (31)`；ContentView v0.27；v0.26.0 文档/截图备份 `_backup/v0.26.0/`；`docs/screenshot-compare.png` 更新为 `/tmp/yuze_v027_compare5.png`（5 张自选全部显示，3 列 2 行；顶栏 `退出对比`，照片菜单禁用变暗）。

### 验证
- `swift build -c release` + `build_app.sh` 通过；0.27.0(31)。
- 批量 COPY selftest：`SELFTEST transfer move=false files=3/3 current=DSC00080.ARW notice=已复制 3 张照片 → yuze_batch_dst`；dst 包含 3 ARW + DSC00080.xmp + DSC00087.xmp。
- 截图 `/tmp/yuze_v027_compare5.png`：标题 `自选对比 · 5 张 DSC00200.ARW — DSC00218.ARW`，5 格全显示（3+2，3 列）；顶栏 `退出对比` active，照片按钮变暗；无上一组/下一组；底栏正常。
- Shift/Command 多选、星级筛选菜单、NSOpenPanel/NSAlert 对话框交互需实机确认；底层批量与按钮 action 已接通。

## 2026-12-19 v0.27.1：底部胶片条右键菜单（复制/移动）

- 用户要求 FRV 式照片栏右键移动/复制。`ContentView.filmstrip` 每个 `FilmstripThumbnail` 加 `.contextMenu`：
  - 若右键的缩略图在 ⇧/⌘ 多选集合（compareSelection≥2）中 → 菜单显示 `复制已选 N 张到…` / `移动已选 N 张到…`，操作整组（按文件夹顺序）；右键单个未选中项只操作该 URL；
  - 单项菜单：`复制 文件名 到…` / `移动 文件名 到…`；分隔线 + `在 Finder 中显示`。
  - 复用 `choosePhotoDestination(move:urls:label:)`（NSOpenPanel 选文件夹、移动 NSAlert 确认、重名自动 -1/-2、XMP sidecar 跟随、toast、列表更新）。
- `AppState.actionTargets(for:)` 解析右键目标（选中集合包含该项且≥2 → 整组，否则单项）；即便在对比模式下胶片条右键也可对多选组批量操作。
- 版本 `0.27.1 (32)`；v0.27.0 文档备份 `_backup/v0.27.0/`；编译通过。

## 2026-12-19 v0.27.2：⌘A 全选胶片条照片

- 用户反馈不支持 Command+A 全选。
- `AppState.selectAllForActions()`：`compareSelection = files`（遵循当前星级筛选/文件夹可见列表）、`lastFilmstripIndex = 0`；不改变当前主图 index，不自动进入对比。
- `YuZeApp` `.commands`: `CommandGroup(replacing: .selectAll)` → Button("全选照片") `.keyboardShortcut("a", modifiers: .command)`，files 空时禁用；位于 Edit 菜单的 Select All。
- 底栏提示更新为 `←→ 连播 · Z 适应/100% · 0–5★ · ⌘A 全选`。
- 自测 `YUZE_AUTOTEST_SELECT_ALL=1`：/tmp/yuze_fast6（20 张）→ `selectAll selected=20 files=20 current=1`。
- 版本 `0.27.2 (33)`；v0.27.1 文档备份 `_backup/v0.27.1/`。

## 2026-12-19 v0.27.3：对比数量安全上限（9 张）

- 用户担心 ⌘A 全选后误点对比崩溃；增加 `AppState.maxCompareCount = 9`。
- `CompareOverlay.urls` 自选集合截断为前 9 张（3×3 网格）；`compareSelection` 本身保持全部（⌘A 全选仍完整用于右键/顶栏批量复制、移动）。自动模式仍最多 4 张不变。
- `toggleCompare()`：若选中数 >9，进入对比时通过 toast 提示 `对比最多显示 9 张（已选 N 张，显示前 9 张）；复制/移动仍作用于全部已选`；不截断批量操作目标。
- CompareOverlay 标题：超限时显示 `自选对比 · 9/共 12 张（上限 9）`；顶栏对比按钮数字为显示上限（`对比 9`），tooltip 说明上限及批量操作仍针对全部。
- 验证：`YUZE_START_COMPARE_INDICES=0..11`（12 张）→ 截图 `/tmp/yuze_v0273_cap.png`：标题 `自选对比 · 9/共 12 张（上限 9）`，3×3 共 9 格全部加载；进程正常无崩溃；底部 12 个选中项勾标记仍在（批量复制/移动保留 12 张）；`docs/screenshot-compare.png` 更新。
- 版本 `0.27.3 (34)`；v0.27.2 文档备份 `_backup/v0.27.2/`。

## 2026-12-19 v0.28.0：多品牌 RAW 支持（Canon/Nikon/Fujifilm/OM System/DNG…）

- 新 `RAWFormats.swift`：`rawExtensions` = arw/arq/srf/sr2/srw、cr2/cr3/crw/ciff、nef/nrw、dng、orf、rw2/rwl/raw、raf、pef、3fr、erf、iiq、mos、mrw、mef、dcr、kdc、x3f、rwz；imageExtensions = jpg/jpeg/png/heic/heif；`isRAW(url)`。扫描文件夹用 allExtensions；AppState/DecodeService 中所有 `== "arw"` 替换为 `RAWFormats.isRAW(url)`。
- **GPU RAW 支持任意经典 2×2 Bayer CFA**：
  - C `bayer_filters_ok(filters)`：拒绝 filters==0/9，检查 2×2 中 1R/1B/2G；`cb_unpack_raw` 要求 colors==3 且 Bayer；新增 `cb_raw_supports_gpu(path)`（元数据探测，加锁）。
  - `GPURawRenderer.supports(url)` 缓存每路径结果；AppState `useGpuRaw` 与 prefetch 按 supports 分流。Canon CR2/CR3、Nikon NEF、Bayer DNG、OM System ORF、Panasonic RW2 等经典 Bayer 文件走同一 GPU RAW 管线（相机 WB/有效最大值由 LibRaw 返回）。
  - 非 Bayer（Fuji X-Trans filters=9 / Foveon / filters=0 的线性 DNG）自动不走 GPU：走 preview-first/CPU LibRaw fallback（不强行错误解马赛克）。
- DecodeService：`decodeFastFit` 对任意 RAW 先 LibRaw embedded JPEG；非 JPEG thumb/太小(<512px) 或无预览时用 macOS ImageIO RAW 缩略图（`decodeImageFileFitPreview` 保留完整像素尺寸用于缩放几何）；`makeBundle` 对任意 RAW 走 embedded preview；`fitPreview/gpuRaw` 等扩到所有 RAW。
- Empty state 文案改为 `Sony · Canon · Nikon · Fujifilm · OM System · DNG… · GPU RAW · 极速切图`；文件夹空提示 RAW/JPG/HEIC。
- 版本 `0.28.0 (35)`；v0.27.3 文档备份 `_backup/v0.27.3/`。

### 实测
- OM System ORF `/Volumes/<external>/A1奥之心对比/P4290018.ORF`（5220×3912, filters=0xb4b4b4b4, black=0, max=4095, cam_mul 可用）：`supports=true` → GPU RAW `gpuTex 2048 ... 274ms` → `SELFTEST first 5220 × 3912 · RAW 色彩`；RAW=0 时 embedded preview 3200×2400 → `相机 JPEG`。
- 线性 DNG `/Volumes/<external>/<user-folder>/DSC07260-Pano.dng`（10399×6743, filters=0x0 → 非 Bayer）：不复用 GPU，ImageIO 缩略图 fallback → `SELFTEST first 10399 × 6743 · 预览`（ImageIO RAW 解码很慢约6s，罕见线性全景 DNG；普通 Bayer DNG 走 GPU）。
- Sony ARW 原路径回归通过（未改色彩管线）。
- 限制：未在实机测试 Canon/Nikon/Fuji 文件（本机只有 Sony/OM/DNG 样片）；X-Trans/Foveon 仅有 CPU/预览 fallback，性能/色彩未验证；HEIC/PNG 扫描已加入但 EXIF/解码依赖 ImageIO。

## 2026-12-19 v0.29.0：非 Bayer 的 Apple Core Image RAW fallback（CIRAWFilter）

- 用户同意按建议接入 Apple RAW 后端：新 `AppleRawRenderer.swift`。
  - `supports(url)`：`CIRAWFilter(imageURL:) != nil`，按 URL 缓存。
  - `renderTexture(url,maxPixel,exposureEV,usmEnabled,contrastGrade)`：CIRAWFilter → outputImage；按 maxPixel 缩放；CIExposureAdjust(EV) → CIColorControls(saturation 1.08, contrast 1+grade*0.05) → CIUnsharpMask(radius1,intensity0.35, USM on) → CIContext.render(toBitmap RGBA8 sRGB) → rgba8Unorm MTLTexture → `GPURawRenderer.histogram(for:)` → 同一个 `GPURawTexture`（全尺寸 pixelSize 保留用于 zoom/pan/EXIF）。
  - 输出 texture 走现有 CAMetalLayer 直接显示/剪切提示/focus peaking/直方图；EV/USM/对比粗略近似应用；缓存 key 复用（EV/对比/USM 参数）。
- `DecodeService.gpuRawTexture`：Bayer `GPURawRenderer.shared.supports(url)` → Metal Bayer；否则 `AppleRawRenderer.shared.renderTexture`。
- `AppState`：`hasGpuBackend = GPURawRenderer.supports(url) || AppleRawRenderer.supports(url)`；`useGpuRaw`/prefetch 都支持 Apple 后端；两者都不支持时才退回 preview-first/CPU fallback（Foveon 等）。
- 实测线性全景 DNG `/tmp/yuze_dng/DSC07260-Pano.dng`（10399×6743, filters=0）：Apple CIRAWFilter 成功 → `gpuTex 2048 ... 5783ms` → `SELFTEST first 10399 × 6743 · RAW 色彩`；截图 `/tmp/yuze_apple_dng.png` 方向/色彩正常、曝光/直方图/EXIF 正常显示、状态 `10399 × 6743 · RAW 色彩 · 5671ms`。说明：此类超大线性 DNG Apple 引擎本身很慢（~5–6s），首帧可接受但仍需以后用 preview-first + 后台升级优化。
- ORF Bayer 回归：`gpuTex 2048 ... 268ms → 5220 × 3912 · RAW 色彩`，原 GPU Bayer 路径不变。
- 限制：未拿到 X-Trans RAF 实机样片；Apple 引擎对具体相机/格式支持取决于 macOS；若 CIRAWFilter 不支持则退回现有 ImageIO/LibRaw fallback。
- 版本 `0.29.0 (36)`；v0.28.0 文档备份 `_backup/v0.28.0/`。

## 2026-12-19 v0.29.1：修复大 ORF 文件夹卡顿 + 文件夹箭头“消失”

- 用户反馈：大文件夹（lianpai1，37 张 OM System ORF）容易卡死，目录树文件夹左侧小尖头消失。
- 根因：
  1. `ThumbnailService.syncThumbnail` 先用 ImageIO embedded thumbnail (FromImageAlways:false)，ORF 上拿不到时 fallback `FromImageAlways:true` → 对每张 RAW 做完整 RAW 解码；胶片条一屏几十个 `.task` 同时触发，等于并发出几十个 50MP RAW decode（ImageIO RAW 引擎）+ 与主图 GPU RAW/LibRaw 抢 CPU/内存 → 主线程卡死。多品牌扩展后 ORF 等格式触发更明显。
  2. FolderRowView 对 `hasChildren=false` 的叶子箭头 opacity 0.14，子目录列表异步加载为空后箭头几乎看不见（看起来“消失”）。
- 修复：
  - `ThumbnailService` 新并发闸门（`active/waiters/maxConcurrent=3`），最多 3 个缩略图任务并行。
  - `syncThumbnail` 对所有 `RAWFormats.isRAW` 先用 `DecodeService.extractPreviewData(url)`（LibRaw 内嵌 JPEG）+ `decodeImageDownscaled`，快速且不整张 RAW decode；若无 JPEG 预览则只试 ImageIO **内嵌缩略图** (`FromImageAlways:false`)，失败返回 nil 占位，绝不再做 `FromImageAlways:true` 全 RAW 解码。JPG/PNG/HEIC 原逻辑保留。
  - FolderRowView 叶子文件夹箭头 opacity 0.14→0.30，仍可见（禁用状态）。
- 验证：真实大文件夹 `/Volumes/<external>/<user-folder>/lianpai1`（37 张 ORF）：`YUZE_RAW=1 YUZE_AUTOTEST=2` 成功运行总耗时约 3s（含启动）：first P2071451.ORF 5220×3912 RAW 色彩 344ms；step1 250ms；step2 缓存命中 51ms；raw-status RAW 色彩；无卡死。ORF Bayer GPU 路径不变。
- 版本 `0.29.1 (37)`；v0.29.0 文档备份 `_backup/v0.29.0/`。

## 2026-12-19 v0.29.2：连续点目录树文件夹时侧栏卡顿修复

- 用户反馈：连续点几个文件夹（lianpai1→lianpai2…），右侧图片已切换，左侧目录树会卡。
- 原因与修复：
  1. ThumbnailService 旧文件夹的 37 张左右缩略图任务已排队在并发闸门后；SwiftUI Filmstrip 视图销毁不会取消 actor 中等待/运行的 thumbnail 任务，新文件夹的缩略图任务排在旧 backlog 后面，同时持续占用 CPU/RAW 提取锁。新增 `ThumbnailService.generation` + `beginFolder()`（`openFolder` 里调用），旧 generation 的排队任务拿到槽位后立即 release 并返回 nil，不再解码；最多只有 3 个已经在跑的旧任务做完（内嵌 JPEG 缩略图很快）。
  2. `folderSidebar` 的 `.onChange(of: state.folderURL)` 原来 `withAnimation(.easeOut(0.12)) { proxy.scrollTo(...) }`；连续点文件夹会叠加 LazyVStack 滚动动画+树行重建（`prepareFolderTree`/`rebuildFolderRows`），让侧栏显得卡。改为立即 `proxy.scrollTo(current.path, anchor:.center)`，无动画。
- 验证：v0.29.2 build 通过；`/Volumes/<external>/<user-folder>/lianpai1`（37 ORF）`YUZE_AUTOTEST=2`：first 335ms → step1 282ms → step2 93ms（缓存命中）；无崩溃。版本 `0.29.2 (38)`；v0.29.1 文档备份 `_backup/v0.29.1/`。

## 2026-12-19 v0.29.3：目录树叶子文件夹箭头卡在下箭头且无法收起

- 用户反馈：打开文件夹、切换其他文件夹后，左侧箭头不恢复，点击也收不回去。
- 根因：`openFolder → prepareFolderTree` 把当前文件夹链全部加入 `expandedFolderPaths`，然后异步 `loadFolderChildren`。若文件夹没有子目录（cachedChildren=[]），`rebuildFolderRows` 计算 `hasChildren=false` 但 `expanded = expandedFolderPaths.contains(key)` 仍为 true；FolderRowView `.disabled(!row.hasChildren)` 使箭头按钮禁用，于是**显示向下箭头但没有子项、点击无法收起**；叶子文件夹箭头（opacity 0.30）看起来就是“不会恢复”。
- 修复：
  1. `rebuildFolderRows`: `expanded = hasChildren && expandedFolderPaths.contains(key)`（已知叶子永远不显示 expanded/down；图标也不再是 folder.fill）。
  2. `loadFolderChildren` 完成若 children.isEmpty → `expandedFolderPaths.remove(key)` 再 rebuild。
  3. `prepareFolderTree`: 逐 path 判断，若 folderChildrenCache 已是空数组则不加入 expanded；否则加入待加载。
  4. `toggleFolder`: 对已缓存为空的叶子直接 return，不插入 expanded。
  5. `FolderRowView` chevron disabled 条件改 `!row.hasChildren && !row.isExpanded`（仍允许收起任何 expanded 项）。
- 版本 `0.29.3 (39)`；v0.29.2 文档备份 `_backup/v0.29.2/`；build 通过。

## 2026-12-19 v0.30.0：竖拍 RAW 自动旋转（EXIF/LibRaw flip 方向）

- 用户截图 `DSC03948.ARW`（<user-folder>，纵拍）显示为横的：GPU RAW 路径之前完全没用相机方向；C `rawprobe` 实测该文件 `sizes.flip=5`（90° CCW），横拍 A1 DSC00080/ORF flip=0。
- C `CBRawBayer` 增加 `int flip`，`cb_unpack_raw` 返回 `raw->sizes.flip`；`BayerCacheEntry` 保存 flip。
- `GPURawRenderer` 新增 `orientPipeline` + Metal kernel `orient`（mode 1=90° CCW、2=180°、3=90° CW）：
  - renderTexture 在 USM 之后，根据 flip 3/5/6 输出到旋转后的新 rgba8Unorm texture；
  - flip 5/6 交换最终输出宽高与 `pixelSize`（显示几何、缩放/平移、EXIF 坐标均为竖向 4688×7028）；
  - histogram 在旋转后 texture 上计算（直方图统计与方向无关）；缓存 texture 即已旋转版本；fit/zoom/full 全部方向正确；BayerCache 按 URL 存原始 Bayer，flip 是元数据。
- 竖拍窄图 UI：`histogramOverlay` 当 fit 图片宽 <560pt 时直方图改到图片内右下角，避免与左上 EXIF 卡片重叠。
- 验证：`/tmp/yuze_portrait/DSC03948.ARW`（符号链接 DSC03948）→ GPU RAW 状态 `4688 × 7028 · RAW 色彩`，截图 `/tmp/yuze_v030_portrait.png` 天空上、楼群下方向正确、直方图/EXIF 分开显示。横拍 ARW/ORF flip=0 不受影响。
- 版本 `0.30.0 (40)`；v0.29.3 文档备份 `_backup/v0.29.3/`。

## 2026-12-20 v0.31.1：改名 FramePick / 帧择 + 新 Logo（叠框 + 星标）

- 用户：羽择太偏鸟，想改名称和 logo，本身是看图软件。通过 ask_user_question 选择 **帧择 / FramePick**。
- 重命名：
  - `Sources/YuZe` → `Sources/FramePick`；`YuZeApp.swift` → `FramePickApp.swift`（struct FramePickApp）；Package.swift 产品/可执行/目标/路径改为 FramePick（注意第一次替换漏了 targets:["YuZe"]，已修为 ["FramePick"]）。
  - `scripts/build_app.sh` → `build/FramePick.app`，copy `$BIN_DIR/FramePick` → `Contents/MacOS/FramePick`。
  - Info.plist：CFBundleDisplayName=帧择、CFBundleName=帧择、CFBundleExecutable=FramePick、CFBundleShortVersionString=0.31.1、CFBundleVersion=42、Copyright=自用工具 · 帧择；**CFBundleIdentifier 保留 local.yuze.culler**（继承旧 TCC/最近文件夹），新增 `NSRemovableVolumesUsageDescription`。
  - 排查：最初把 bundle id 改成 local.framepick.viewer 后，打开外接盘文件夹卡在「正在读取文件夹…」超过 7s；本地 /tmp 文件夹正常 → 新 bundle id 没外接盘 TCC 权限。恢复旧 bundle id + 添加 NSRemovableVolumesUsageDescription 后外接盘 <user-folder> 正常加载 19 张，最近文件夹/树保留。
  - Swift 字符串：日志 "FramePick: XMP..."；XMP error domain "FramePick.XMP"；空状态 Text("帧择")、副标题 "为摄影人做的快速选图工具"；空状态说明支持多品牌 RAW。
- 新 Logo：重写 `scripts/make_icon.py`，用 DSH bundled python 生成 AppIcon-1024.png / AppIcon.icns / docs/logo.png。图形：午夜蓝紫 squircle + 3 张倾斜叠放照片框（后两张深蓝/青边）+ 前面板青→电蓝渐变粗框深玻璃 + 中央发光琥珀五角星 + 右下白圆蓝勾；无羽毛/鸟。设计输出 1024 PNG/icns。
- 验证：`swift build -c release` + `build_app.sh` 通过；`build/FramePick.app` v0.31.1(42)，display 帧择/executable FramePick/bundleid local.yuze.culler；`open build/FramePick.app --args "/Volumes/<external>/<user-folder>"` 成功加载 19 张，截图 `/tmp/yuze_v0311_ext.png` 正常（RAW色彩 7028×4688，EXIF/直方图/胶片条）；本地 /tmp/yuze_fast6 截图 `/tmp/yuze_v031_local.png` 正常显示新空状态前无异常。旧 build/YuZe.app 已删除；app 当前运行于 <user-folder>。

## 2026-12-20 v0.31.2：FramePick 新 Logo 定稿——候选 A「黑曜叠片」提亮版

- 用户对初版（蓝框+大金星+勾）评价“好丑/太low”；生成 A/B/C 三候选，用户选 A 但要求“更明亮一些”。
- 重写 `scripts/make_icon.py` 为提亮版 Obsidian Stack：
  - 背景由近黑改为明亮蓝灰渐变（(42,54,78)→(15,21,32)）+ 左上蓝白光晕 (135,176,232 alpha78) + 右下暖光；
  - 后两张叠片由暗灰改为蓝灰/石板蓝渐变、更明显白描边；前框由灰米色改为亮象牙白渐变 (255,251,240)→(190,191,186)，更亮；
  - 内玻璃由近黑改为深蓝玻璃 (46,63,90)→(20,28,43) + 暖橙地平线光晕 + 左上斜向高光；琥珀选择环点提亮 (255,190,90)、加暖光晕；
  - 保留三张扇形叠放照片框+琥珀选择环点的克制构图，无星/无鸟/无羽毛。
- 运行生成：`Resources/AppIcon-1024.png`、`Resources/AppIcon.icns`（含 iconset 各尺寸）、`docs/logo.png` 覆盖；1024 预览见 docs/logo.png。
- 版本 `0.31.2 (43)`；ContentView v0.31.2；v0.31.1 备份 `_backup/v0.31.1/`；build 通过。`build/FramePick.app` 已重建并重新打开在 `/Volumes/<external>/<user-folder>`（旧 bundle id local.yuze.culler 保持，外接盘权限正常）。

## 2026-12-20 v0.31.3：竖拍照片在底部胶片条中竖立显示

- 用户截图：主图竖拍已自动旋转，但底部胶片条缩略图仍是横向裁切，应也竖起来。
- `FilmstripThumbnail`：
  - 根据实际加载的缩略图 CGImage 判断方向：`image.height > image.width * 1.05` → `isPortrait`；
  - 竖拍 cell 尺寸 `58×88`（宽高比≈0.66），横拍保持 `92×64`；`frame(width: thumbWidth, height: thumbHeight)`；Image `.resizable().aspectRatio(contentMode:.fill)` 自动按竖图填充、不横向裁切；勾选徽标/星标/选中边框沿用。
  - 胶片条整体高度 `84 → 104`，以容纳竖拍 88pt 高缩略图（上下 padding 8）。
- 与 v0.30 GPU RAW 旋转（`sizes.flip`）配套：缩略图由 LibRaw 内嵌 JPEG + ImageIO `kCGImageSourceCreateThumbnailWithTransform:true` 生成已按 EXIF 旋转的 CGImage，因此方向一致。
- 验证截图 `/tmp/yuze_v0313_filmstrip.png`：<user-folder> 文件夹，前 3 张横拍宽 cell，后续竖拍变窄高 cell（58×88）竖立排列；主图竖拍方向正常。
- 版本 `0.31.3 (44)`；v0.31.2 备份 `_backup/v0.31.2/`。

## 2026-12-20 v0.31.4：修复竖拍胶片条仍未竖起——缩略图也按 LibRaw flip 旋转

- 用户反馈“没有变化”。检查发现 v0.31.3 只按 CGImage 宽高判断，但 `ThumbnailService` 从 LibRaw 取的内嵌 JPEG 实际上**不带 EXIF 方向**（LibRaw thumbnail 里 orientation 丢了），ImageIO `kCGImageSourceCreateThumbnailWithTransform` 不会旋转它，得到的水兵？实际是未旋转的横向 CGImage（内容横躺），所以 `isPortrait` 永远 false，画格保持 92×64，看起来没变。
- 修复：
  - C `cb_raw_flip(path)`：加锁 LibRaw open_file 返回 `sizes.flip`（0/3/5/6）。
  - `DecodeService.rawFlip(for:)`：NSLock 缓存每路径 flip；`DecodeService.rotateCGImage(_:flip:)` 用 Core Image `CIImage.oriented(.down/.left/.right)` 旋转（3→180°，5→90°CCW，6→90°CW），返回旋转后的 CGImage。
  - `ThumbnailService.syncThumbnail` RAW 分支：LibRaw 内嵌预览解码后 `rotateCGImage(image, flip: rawFlip(for: url))`；旋转后的竖拍 CGImage 宽<高 → FilmstripThumbnail `isPortrait=true` → 58×88 竖向画格；横拍仍 92×64。
  - `DecodeService.decodeFastFit`：LibRaw 预览也按 flip 旋转并把 `pixelSize` 宽高交换（用于 RAW=0 / 预览 fallback）；`makeBundle` 的 full/fit 也旋转，修复 RAW 关闭时竖拍预览横躺。
  - 主图 GPU RAW 路径 v0.30 已按 flip 旋转，无需改。
- 验证：`/tmp/yuze_v0314_filmstrip.png`（<user-folder>，FramePick v0.31.4）：前 3 张横拍宽画格；后续竖拍变为窄高竖向（天空上/楼群下），不再横躺裁切；主图竖拍正常。版本 `0.31.4 (45)`；v0.31.3 备份 `_backup/v0.31.3/`。

## 2026-12-20 v0.32.0：应用内文件管理面板 + 应用内文件夹选择器

- 用户不想用系统文件管理器/Finder，要“文件管理界面”；选择：应用内补全文件操作（全量但安全：新建文件夹、重命名、复制、移动、删除到废纸篓，删除确认、批量计数、XMP 一起处理），入口顶部「文件管理」按钮。
- 新 `FileManagement.swift`：
  - `FolderPickerRequest` + `FolderPickerView`（700×520 sheet）：位置快捷（主目录/桌面/下载/文稿 + `/Volumes` 下卷）、路径、上一级、新建文件夹（本地 prompt overlay）、子文件夹列表、底部选择当前文件夹。opening=true 时为“打开文件夹”模式（顶栏「文件夹」按钮和空状态按钮使用），否则复制/移动目标模式。`ContentView.choosePhotoDestination` 不再使用 NSOpenPanel，改为 `folderPickerRequest` sheet，选择后调用 `finishPickedDestination`（移动仍 NSAlert 确认）；`FileManagerView` 的复制/移动到也使用该 picker（应用内移动确认 overlay）。
  - `FileManagerView`（860×620 sheet，由顶部 `文件管理` 按钮打开）：标题+当前路径；按钮 新建文件夹/重命名/复制到…/移动到…/废纸篓、全选/取消全选、已选计数；列表含子文件夹和所有当前文件夹内受支持图片，带勾选、图标、星级、类型；底部提示/状态。
  - 名称为空或含 `/ :` 拒绝；重命名/移动重名拒绝覆盖；废纸篓二次确认并提示可从系统废纸篓恢复、XMP 一起移入；移动二次确认。
  - 通过 `state.fileOperationSerial`（@Published）在每次操作/传输结束后触发面板 `reload()`。
- `AppState`：
  - 新增 `fileOperationSerial`；`validManagedName`；`createManagedFolder(named:in:) async -> String?`（detached 建目录，invalidateTreeChildren 让侧栏树刷新）；`renameManagedItem(_:to:) async -> String?`（文件+XMP 改名、更新 allFiles/files/ratings/compareSelection，当前文件则 refreshCurrentFolder(preserve:)；目录改名更新 folderChildrenCache/expandedFolderPaths/subfolders/若包含当前目录则 openFolder 新路径）；`trashManagedItems(_:) async -> (removed,failed)`（trashItem 照片+XMP 或子文件夹、更新状态/当前选择，空则清空，invalidateTreeChildren，toast）。
  - `invalidateTreeChildren`、`refreshCurrentFolder(preserve:)` helper。
  - `transferPhotos` 支持目录：检测 isDirectory、目录重名后缀 `name-1`、跳过 sidecar；成功移动/复制目录后刷新当前文件夹/子树；结束 `fileOperationSerial += 1`。
- 测试：`/tmp/yuze_fm` 2 ARW（DSC00087.xmp 4★）→ `SELFTEST filemanager create=ok rename=ok existed=true xmp=true listed=true trashRemoved=1 trashFailed=0 gone=true files=1/1 notice=已移入废纸篓 1 项`（第一次 selftest 因 /tmp→/private/tmp 路径规范化导致 files=2/2，改用 target 解析路径后 1/1）。截图 `/tmp/yuze_v032_filemanager.png`（面板列表/工具栏/侧栏同步新建文件夹）与 `/tmp/yuze_v032_folderpicker.png`（应用内文件夹选择器）。
- 版本 `0.32.0 (46)`；v0.31.4 备份 `_backup/v0.31.4/`。

## 2026-12-20 v0.32.1：胶片条纵/横缩略图同高，纵幅缩窄不再显高

- 用户：纵幅与横幅放一起太奇怪，保证横幅前提下缩小纵幅。
- `FilmstripThumbnail`：横拍保持 92×64；竖拍由 58×88 改为 **43×64**（与横幅同高、宽≈2:3，视觉更小且不突出）；胶片条整体高度 104 → **84**（恢复紧凑单行）。
- 仍保留 `isPortrait` 自动判断（RAW 缩略图按 LibRaw flip 旋转后的 CGImage 宽高）。
- 验证：`/tmp/yuze_v0321_filmstrip.png`：前 3 张横拍 92×64，后续竖拍全部为窄短的 43×64，与横幅同高；状态栏与主图正常。版本 `0.32.1 (47)`；v0.32.0 备份 `_backup/v0.32.0/`。

## 2026-12-20 v0.33.0：相机对焦点回显（Sony FocusLocation / OM AFFocusArea）

- 用户想增加焦点显示；用 ask_user_question 多选，用户选“相机对焦点回显”（未选放大镜/峰值增强）。
- 新 `FocusService.swift`（actor，缓存最多 300 条）：
  - 通过 Process 调用本机 exiftool（候选路径 /opt/homebrew/bin、/usr/local/bin、/usr/bin），参数 `-j -G1 -s -FocusLocation -FocusFrameSize -FocusMode -AFAreaMode -AFFocusArea -AFPointSelected -Model <path>`，约 65ms；失败/无 exiftool 返回 nil。
  - 解析 Sony FocusLocation 四元组 `W H x y`（W/H=传感器图像尺寸，x/y=对焦中心），FocusFrameSize `WxH` 为对焦框尺寸（如 DSC00159: 8640 5760 4293 2280，框135×132）；无框时默认 3.5%。
  - OM System fallback：AFFocusArea `x y w h` 在 640×480 AF 网格上换算中心/宽高；其他品牌无数据不显示。
  - 按 LibRaw `sizes.flip` 旋转坐标：flip 5(90°CCW): u'=v, v'=1-u，宽高交换；flip 6(90°CW): u'=1-v, v'=u，宽高交换；flip3 180°；另处理越界截断。
- `AppState`：`@Published focusPoint: FocusPoint?`、`showFocusPoint=true`；`focusService`；openFolder/select/空列表清空 focusPoint；`loadExif` 在 EXIF 加载后计算 flip（RAW 走 DecodeService.rawFlip）并 await focusService.focus(for:flip:)，再校验 gen/currentURL 后赋值。切换照片立即清空旧框；缓存/取消沿用 exifTask。
- 几何：`ViewerController.fullImageRect`（SwiftUI 左上坐标，含手动缩放/平移后的完整显示矩形，不 clamp）；`PhotoNSView.onFullImageRectChanged` 在布局 dest 变化时报告（top-left y = bounds.height - dest.maxY）；用于对焦框跟随 fit/zoom/pan。
- UI `ContentView`：画布叠加 `focusPointOverlay`（琥珀色圆角框 stroke 1.6pt + 黑描边3pt + 中心十字 + 黑点；最小18pt；`.clipped()`，不拦截鼠标）；底栏在直方图右侧新增 `焦点` 开关（开启琥珀色，help 显示 AFAreaMode/FocusMode 或“没有可用 AF 元数据”）；对比模式隐藏。
- 验证：`/tmp/yuze_focus/DSC00159.ARW`（2026.12.6观鸟/1，Animal Eye Tracking，AF-C；exiftool FocusLocation 8640 5760 4293 2280，FocusFrameSize 135x132）：截图 `/tmp/yuze_focus.png` 琥珀对焦框准确落在鸟眼部/头部，底栏 `焦点` 亮起，图片/EXIF/直方图正常。版本 `0.33.0 (48)`；v0.32.1 备份 `_backup/v0.32.1/`。
- 注意：依赖 exiftool 命令（用户机已装有 /opt/homebrew/bin/exiftool）；没有 exiftool/元数据时不显示焦点框，不影响主功能；只验证 Sony 和代码级 OM 坐标换算，OM 未实机截图验证。

## 2026-12-20 v0.34.0：对焦点回显扩到多品牌（Canon/Nikon/Fuji/Panasonic/OM）

- 用户问其他品牌是否支持并说“可以做吗?”；扩展 `FocusService` 解析器，仍用 exiftool 异步读取（缓存 300）。
- exiftool 额外读取标签：AFAreaXPositions/YPositions/Widths/Heights、AFPointsInFocus/Selected、PrimaryAFPoint（Canon）；AFAreaXPosition/YPosition/Width/Height、AFImageWidth/Height、AFCoordinatesAvailable（Nikon）；FocusPixel、RawImageFullWidth/Height、ExifImageWidth/Height、ImageWidth/Height（Fuji）；AFPointPosition（Panasonic）；AFFocusArea/AFPointSelected/AFAreas（Olympus）；Model。
- 解析：
  - Sony FocusLocation W H x y + FocusFrameSize（保留）；默认框 3.5% 按宽高比修正。
  - Canon：AFPointsInFocus 数字索引（多个取并集框）；无则 PrimaryAFPoint；X/Y 中心原点、EOS Y 向上 → u=0.5+cx/W, v=0.5-cy/H；框用 widths/heights（无则默认 3.5%）；PowerShot 非 EOS 用 Y 向下。
  - Nikon：AFAreaX/YPosition 为 AFImage 坐标中心 → u=x/W, v=y/H；AFAreaWidth/Height 为框；坐标不可用/全 0 自动跳过。
  - Fuji：FocusPixel 两个绝对像素 → 用 RawImageFullWidth/Height（回退 ExifImage/Image 尺寸）归一化；默认小框。
  - Panasonic：AFPointPosition 两个 0..1 rational 直接归一化；默认小框。
  - Olympus：AFFocusArea 四元组 x y w h 在 640×480 网格换算中心/大小；无则 AFPointSelected 百分比；均为 fallback。
  - 全部统一经 transform(raw, flip) 按 LibRaw flip 3/5/6 旋转并截断 0..1。
- 编译通过；实机验证：
  - Sony DSC00159.ARW（Animal Eye Tracking AF-C）眼控框正常（之前截图 `/tmp/yuze_focus.png`）。
  - OM System P4290018.ORF：exiftool AFFocusArea 323 218 62 19 → center (55.3%,47.4%) 框约 9.7%×4%；截图 `/tmp/yuze_focus_orf.png`（v0.34）显示琥珀框在画面中心略下、建筑/山景处，底栏 `焦点` 亮起，正常。
  - Canon/Nikon/Fuji/Panasonic：本机无样片，只代码级适配，未实机校准；不确定点已记 README（Canon AFInfo2 坐标约定/多框，Nikon 自动区域可能仅 AFPointsUsed 无 X/Y，Fuji 仅部分机型有 FocusPixel）。
- 版本 `0.34.0 (49)`；v0.33.0 备份 `_backup/v0.33.0/`。

## 2026-12-20 v0.34.1：下载网图多品牌 RAW 样片并实测校准对焦点

- 用户：“没有诶，你去网上下点资源弄弄吧”。
- 数据源 raw.pixls.us（CC0）：主页面 JSON 全量超时，改抓 `/data/<品牌>/<相机>/` 目录；raw.pixls.us 单连接限速约 10-20KB/s，用 Python 并发 Range（2MB chunks，8 线程）脚本 `/tmp/fetch_rawsamples.py` 下载（Canon 15.9s/33MB、Nikon 25.6s/35MB、Fuji 22.7s/45MB、Panasonic 之前已下完 15MB）。
- 样片（保存在 `/tmp/yuze_brand_samples/`）：
  - `Canon/IMG_6310.CR3`，Canon EOS R10，6000×4000，AI Servo AF，AF Point Expansion (4 point)。exiftool: AFAreaXPositions `-470 0…`, AFAreaYPositions `30 0…`, AFAreaWidths/Heights `225`, AFImage 6000×4000，AFPointsInFocus `0` → u=.422, v=.493, 框 3.75%×5.6%。截图 `/tmp/yuze_sample_canon.png` 框在幼牛头部/耳边，合理。CR3 主图 GPU RAW 149ms 正常显示。
  - `Nikon/CZP_0299.NEF`，NIKON Z 6_2，6064×4040，AF-S Single。exiftool: AFAreaXPosition 3024, Y 2012, Width 285, Height 308, AFImage 6048×4024 → 中心 (50%,50%)，框 4.7%×7.65%。截图 `/tmp/yuze_sample_nikon.png` 框居中，正常；主图 GPU RAW 283ms。
  - `Fuji/DSCF0119.RAF`，FUJIFILM X-T50，7728×5152，FocusPixel `1898 2086`，AFAreaMode Zone，RawImageFullWidth 7872×5196，ExifImageWidth 4416×2944，ImageWidth 4416×2944。**首次解析用 RawImageFullWidth 错误，框出现在 (24%,40%)**；查 exiftool/discussion 确认 FocusPixel 是嵌入相机 JPEG 的像素坐标（PixelX/YDimension），改代码优先 ExifImageWidth/Height → PixelX/YDimension → ImageWidth/Height，移除 RawImageFull 优先。修正后 u=0.430, v=0.709；截图 `/tmp/yuze_sample_fuji2.png` 框在画面中下部树丛/水边，合理。RAF X-Trans 走 AppleRawRenderer，首帧约 2.7–3.2s。
  - `Panasonic/Lumix_DMC-LX100_1.RW2`，DMC-LX100，4128×3104，Pinpoint focus，AFPointPosition `0.49 0.51` → 直接归一化，框居中；截图 `/tmp/yuze_sample_panasonic.png` 框在中央树枝，合理；GPU RAW 76ms。
- OM ORF P4290018 已在 v0.34.0 验证 55.3%/47.4% 框；Sony DSC00159 已验证动物眼控框。
- 额外：exiftool 参数加 `-PixelXDimension -PixelYDimension`；Fuji 不再优先 RawImageFullWidth。所有四个下载样片均横向 Orientation=Horizontal，竖拍旋转仍由同一 transform(raw, flip) 处理但未单独用非 Sony 竖拍样片验证。
- 版本 `0.34.1 (50)`；v0.34.0 备份 `_backup/v0.34.0/`。app 重新打开在 `/Volumes/<external>/<user-folder>`。

## 2026-12-20 文档：FramePick 使用说明（Markdown）

- 用户要求给软件做一份 md 说明。新增 `docs/FramePick-使用说明.md`（约 400 行，含 logo、目录、15 个章节）：启动/界面、缩放与方向、多品牌 RAW 解码路径、打星与星级筛选、多选/右键/照片菜单/复制移动/XMP、连拍对比与 9 张上限、应用内文件管理（新建/重命名/复制/移动/废纸篓）、应用内文件夹选择器、焦点回显（品牌实测表与限制）、峰值/溢出/直方图/EXIF/EV/USM、快捷键表、四个典型工作流、数据安全、常见问题、版本与重建。
- README 顶部加使用说明链接；文档内 logo 用相对路径 `logo.png`。版本 v0.34.1 (50)。

## 2026-12-20 文档：FramePick 软件开发情况说明（Markdown）

- 用户澄清要的是“软件开发情况说明”而非使用说明；新增 `docs/FramePick-开发情况说明.md`（约 300 行，12 节）：项目概述、交付物/工程结构、技术栈/依赖、模块职责与源码行数、主数据流/并发模型、功能实现矩阵、验证与测试现状（含样片/性能/selftest 环境变量/未验证项）、重要工程决策（Bundle ID/TCC/Logo/对比上限等）、已知限制与技术债 P0/P1/P2、后续路线、构建流程与 v0.24→v0.34.1 版本里程碑、结论。
- README 顶部同时链接使用说明与本开发说明；原 `docs/FramePick-使用说明.md` 保留作为配套用户手册。
- 统计：Sources/FramePick/*.swift 共约 7.2k 行；全工程统计约 7.8k 行（含 C/脚本）。版本 v0.34.1 (50)。

## 2026-12-20 v0.35.0：选片工作流可信/快速/顺滑/可迁移一轮（P0+P1 核心，P2 部分）

### P0-1 非 Bayer 预览先行
- `DecodeService.decodeFastFit`：tiny embedded preview（如线性 DNG 256px）不再等 ImageIO 全 RAW fit；立即返回占位并用 `imageFilePixelSize` 容器尺寸补齐 pixelSize；常规 embedded JPEG 仍优先。
- `AppState.select`：`useGpuRaw` 只限 Bayer（`GPURawRenderer.supports`）；Apple CIRAWFilter 文件走 preview-first（`fitPreview`/`zoomPreview` 先显示），`scheduleRawSettle` 的 fit 分支对非 Bayer 调 `decode.gpuTextureFit(epoch:)`，完成后 `applyFitGPUTexture`（status `RAW 色彩 · Apple RAW`）替换；非 Bayer 不再阻塞首帧，也不再预取 Apple 邻居（只预取内嵌预览）。
- `DecodeEpoch`（NSLock）在 select 递增；`gpuRawTexture/gpuTextureFit/Zoom/Full` 新增可选 epoch，在拿到并发槽后检查 epoch 不匹配即释放并跳过；inFlight 键带 epoch；Bayer 路径不变。
- `AppleRawRenderer` 保留 CIContext.render(toBitmap) → MTLTexture 回退；独立脚本尝试 `CIRenderDestination(mtlTexture:commandBuffer:)` + startTask 报 `CIContextStartTask Code=2 destination is nil`；`CIContext.render(img,to:mtlTexture,commandBuffer:,bounds:,colorSpace:)` rgba8/bgra8/rgba16Float 全 0 像素 → 直渲未成功，回退保留并写入文档。
- `YUZE_GPU_TIMING=1`/`FRAMEPICK_TIMING=1` 打印 `TIMING placeholder/apple settle start/appleRender/apple final/bayer` 日志；`YUZE_FOCUS_TIMING` 打印 focusEngine。
- 实测（M5 本机）：RAF DSCF0119 placeholder 80ms → appleRender 1485ms → final 1932ms（另一轮 107ms/1121ms；历史 2.7–3.2s）；DNG DSC07260 placeholder 140ms → appleRender 5679ms → final 6148ms（历史 5.7–6.1s）；Sony DSC00159 bayer 207ms（GPU 183ms）；OM ORF 334ms。缓存命中路径未单独微基准；Bayer 51–93ms 旧记录不变。

### P0-2 对焦点内置/健壮性
- 复制 Homebrew exiftool 13.55 的 libexec/bin/exiftool + lib/perl5 → `Resources/ExifTool/`（20MB）；`scripts/build_app.sh` 复制到 app Resources（FramePick.app 约 26MB）。
- `FocusService.resolveInvocation` 顺序：内置（`/usr/bin/perl` + PERL5LIB，label=bundled）→ /opt/homebrew/bin/exiftool → /usr/local/bin/exiftool → /usr/bin/exiftool；`YUZE_FOCUS_NO_SYSTEM=1`/`FRAMEPICK_FOCUS_NO_SYSTEM=1` 跳过系统路径；`Process.environment` 注入 PERL5LIB。
- actor 并发闸门最多 2 个 exiftool 子进程（active/waiters）；`Task.isCancelled` 时释放/跳过排队；缓存仍 path#flip 300 条。
- Fuji FaceElementPositions/FacePositions：读取新增 exiftool 标签；若 FocusPixel 落在面部/眼部矩形内（容差2），取最小包含矩形面积作为 AF 框宽高，中心仍用 FocusPixel；仅代码实现（X-T50 样本无面部框）。
- 保留 Sony/OM/Canon/Nikon/Fuji/Panasonic 归一化+flip；RawFocus/transform 改为 internal 供测试。Nikon AFPointsUsed 网格映射未实现（无可验证样本；自动区域/3D 无 X/Y 时仍不显示，明确记录）。
- 实测内置引擎（YUZE_FOCUS_NO_SYSTEM=1 禁用系统路径）六品牌 SELFTEST focus 全部通过：Sony .497,.396 Animal Eye Tracking；OM .500,.500 AF Area；Canon .422,.492 AF Point Expansion；Nikon .500,.500 Single；Fuji .430,.709 Zone；Panasonic .490,.510 Pinpoint。

### P0-3 拆分 + XCTest
- 新纯逻辑模块：`FileOps.swift`（FileOpsError/FileOpPair/TransferOutcome/RenameOutcome/TrashOutcome/FileUndoRecord/FileOps createFolder/performTransfer/renameItem/trashItems/undo）、`FolderScanner.swift`、`SelectionFilter.swift`（PhotoFlag/PhotoColor? ColorLabel在XMP; FlagFilter/ColorFilter/SelectionRules）、`CompareLayout.swift`、`BurstGrouper.swift`。
- AppState：scanFolder/listSubfolders/treeRoot 委托 FolderScanner；validManagedName 委托 FileOps.validName；transferPhotos 改调 FileOps（可取消 detached + progress + 保留原 notices 文案“N 张照片”）；create/rename/trash 改调 FileOps。
- ContentView 顶栏/文件夹菜单/照片菜单/目标选择流程抽到 `ContentView+TopBar.swift`（extension，保持行为；showFileManager/showXMPSync/folderPickerRequest/bar 改 internal）。
- `Package.swift` 加 testTarget FramePickTests；Tests/FramePickTests/FramePickTests.swift 12 项全部通过（`swift test`: Executed 12 tests, 0 failures）：XMP legacy元素/属性、保留未知字段、无rating文档、self-closing描述、Focus transform 0/3/5/6/非法、SelectionRules 组合/摘要、CompareLayout 自动6/自选9、BurstGrouper、FolderScanner、FileOps 冲突名/XMP/重命名冲突/新建冲突/Trash/Undo。
- AppState 仍约 2.4k 行；未一次性重写。

### P1-1 旗标/颜色/拒绝 + 筛选 + 快捷键 + Undo
- XMPRating 重写：PhotoFlag(pick/reject)、ColorLabel(Red/Yellow/Green/Blue/Purple, loose init)、PhotoMarks(rating/flag/color)、XMPConflict、RatingStore.readMetadata/write(metadata:)/parseMetadata；兼容旧 xmp:Rating 元素/属性/xmp:pick；写 xmp:Label、xmpDM:pick=1/-1；清除移除字段；字段级 patch 保留未知字段；atomic 写；自闭合 rdf:Description 展开修复并测试。
- AppState @Published flags/colors/flagFilter/colorFilter；filterURLs/filterLabel/hasActiveFilter/currentFilterState；setRating 写合并 marks；setFlag/togglePick/toggleReject/clearFlag/setColorLabel/toggleColorLabel/handleMarkKey；loadRatings 读 metadata 并恢复筛选；rebuildFilteredFiles 用 filterURLs；空筛选 message 改“没有符合筛选条件的照片（…）”。
- PhotoCanvasView onMarkKey 回调；ContentView 底栏旗帜/颜色菜单 + 组合筛选菜单（星级/旗标/颜色）+ 已选/筛选计数；胶片条缩略图显示绿旗/红旗/颜色点，help 加标记。
- 快捷键：P 保留、X 拒绝、U 清旗标、R/Y/G/B/V 颜色（再按同色取消）；旧的 Z/+-/0-5/方向键保持。
- AppState TransferProgress/canUndoFileOp/lastUndoRecord/activeTransferTask/cancelActiveTransfer/undoLastFileOperation；Undo 最近一次移动/重命名/废纸篓；Trash 记录 resultingItemURL；失败/目标被占/不可恢复返回明确提示；撤销后刷新当前目录并尽量保留筛选。FramePickApp 新增 CommandGroup(replacing: .undoRedo) ⌘Z。
- 实测 SELFTEST marks rating=5 flag=pick color=Red pickFiltered=1；sidecar 含 xmp:Label Red/xmpDM:pick 1/xmlns:xmpDM。SELFTEST undo move=true canUndo=true restored=true files=2/2。

### P1-2 文件管理增强
- FileManagerView：workingFolder（初始 state.folderURL；state.folderURL 变化时同步除非在目录选择器）；header 上级/切换目录(sheet FolderPickerView opening:true)/独立目录徽标；行 .draggable(url)，文件夹行 .dropDestination(for:URL.self) 高亮 + PendingDrop overlay（复制到这里/移动到…→确认/取消）；行 contextMenu；folder 行进入箭头；toolbar 撤销按钮；底部 ProgressView + 取消（state.cancelActiveTransfer），header spinner；footer 显示筛选保留提示；runTransfer 不阻塞；reload 使用 effectiveFolder；create 用 effectiveFolder；transferProgress 消失时 reload。
- AppState refreshCurrentFolder(preserve:) 保存 currentFilterState 并 openFolderInternal(restoreFilter:)；openFolderInternal scan 后 filterURLs，loadRatings 完成后 rebuildFilteredFiles(prefer pending/current)；重命名当前文件/包含当前目录的文件夹也保留筛选；transferPhotos/trash 使用 filterURLs。
- FramePickApp ⌘O 改 state.requestSourceFolderPicker() 递增 openSourcePickerRequest；ContentView .onChange 调 chooseSourceFolder() 打开应用内 picker；旧 chooseFolder 保留未被菜单调用。
- UI 截图 /tmp/yuze_v035_filemanager.png 确认布局（上级/切换目录/撤销/进入箭头/提示）。拖拽/真点击交互未自动化验证。

### P1-3 连拍/相似
- CompareLayout.maxSelected 9/autoCount 6；CompareView urls 用 CompareLayout.displayURLs，grid 用 CompareLayout.grid；AppState.maxCompareCount=CompareLayout.maxSelected；shiftCompare 自动模式 ±6。截图 /tmp/yuze_v035_compare6.png 标题“连拍对比 · 6 张”3×2。
- BurstGrouper：contentModificationDate 相邻≤2.5s 且同类图片，maxSize9；AppState burstGroup/keepOnlyInBurst/trashOtherBurstPeers；照片菜单 Section 连拍组（≥2）：保留当前其余标为拒绝 / 保留当前其余移入废纸篓…（NSAlert 确认，当前照片保护）。
- 仅时间相邻分组，非视觉相似/hash/曝光/焦点聚类，文档注明。

### P1-4 XMP 同步助手
- XMPSyncView.swift（780×660 Sheet，YUZE_SHOW_XMP_SYNC=1 可打开）：步骤条、字段映射表、统计、冲突列表、读回/写入动作卡、冲突二次确认。AppState xmpScanConflicts/marksSnapshot/xmpReadBack/xmpWriteMemoryToSidecars；不静默覆盖，未知字段保留；写为串行 detached。照片菜单加“XMP 同步助手…”。截图 /tmp/yuze_v035_xmpsync.png（2 照片/1 sidecar/0 冲突）。UI 冲突确认点击未自动化测试；Lr/C1 旗标语义差异注明。

### P1-5 色彩可信 UI
- HistogramData high/lowClippedChannels（top/bottom 3 bins 占比 >0.15% 阈值）；HistogramCard source label（RAW/预览）+ 底部高光/暗部剪切 R/G/B 警告；ColorPolicyView popover；ContentView @State showColorInfo、info.circle 按钮、直方图/高光/暗部 help 动态写数据来源与通道。sRGB 8-bit 显示统计，不管理 ICC/广色域/HDR；非 Bayer CI 近似说明。截图 /tmp/yuze_builtin_focus.png 可见 RAW + 高光剪切 R/G/B + info。

### P1-6 / 未完成
- 样片：Sony/OM/Canon/Nikon/Fuji/Panasonic 横拍均实测；非 Sony 竖拍无样片未验证；Fuji face fallback 未样片验证；Nikon AFPointsUsed 网格未实现；每品牌仅 1 样片。

### P2 / 工程化
- 清理 Package.swift CLibRaw 注释；新增 scripts/ci_regression.sh（swift test/build/build_app + 可选 selftest，缺样片跳过）、scripts/build_universal.sh（模板故意 exit 1，未构建 Universal）、docs/分发工程化.md（Developer ID 公证/沙盒/Universal 检查单，未实际执行）。配置导出/导入、便携缓存、万级性能脚本、FRAMEPICK_* 全量别名、真 CI/自动截图比对未做。

### 最终验证/版本
- swift build -c release 通过；swift test 12/12 通过；./scripts/build_app.sh 通过；FramePick.app 26MB v0.35.0(51)。
- selftests：filemanager create=ok rename=ok existed=true xmp=true listed=true trashRemoved=1 trashFailed=0 gone=true files=1/1；transfer notice=已复制 2 张照片；filter requested=4 files=1/2；marks rating=5 flag=pick color=Red pickFiltered=1；undo move=true canUndo=true restored=true files=2/2；focus 六品牌内置引擎结果见上。
- 截图：/tmp/timing_fuji.png、/tmp/timing_dng.png（性能）、/tmp/yuze_v035_compare6.png、/tmp/yuze_v035_filemanager.png、/tmp/yuze_v035_xmpsync.png、/tmp/yuze_builtin_focus.png。
- 文档：更新 docs/FramePick-开发情况说明.md（v0.35.0 全量重写）、docs/FramePick-使用说明.md（版本/快捷键/新功能速览/10.7）、README.md v0.35.0；备份 _backup/v0.34.1/。


## 2026-12-20 v0.36.0：P0 续作 + 工作流可信/可迁移收尾

### Apple RAW / 缓存
- 独立矩阵脚本 `scripts/experiments/apple_raw_render_matrix.swift`（512px RAF）测试 mtlDevice / mtlCommandQueue+sRGB × rgba8/bgra8/rgba16Float × shared/private × shaderRead+renderTarget：12/12 startTask ERR(2)（destination nil），shared 全 0/175104 像素（render(to:) 同样 0）；日志 `docs/artifacts/ciraw_matrix_v036.log`。直渲仍不可用，保留 CIContext.render(toBitmap) → MTLTexture.replace 回退（未改主路径）。
- 运行时试 CIContext(mtlCommandQueue+sRGB) + GCD 串行 renderQueue：RAF 1129ms vs 1084ms 无收益；尝试期间 /Volumes/<external> 卸载导致 DNG 样片断链，DNG 渲染变体无法验证，最终回退 mtlDevice CIContext + DecodeService detached 调度（AppleRawRenderer 注释记录）。
- 发现并修复 `AppleRawRenderer.supports` 对缺失文件返回 CIRAWFilter 非 nil 但 extent=(0,0,0,0) 的误判：现在要求 fileExists && outputImage.extent>0，false 不缓存（重新挂载可恢复）。
- 调试 DNG「无 settle/解码失败」：初以为是 hasCachedFitTexture await 或专用队列导致；实为 G2 卸载断链。仍移除 useFastFit 中同步 actor probe；改用占位耗时 <40ms（缓存命中/极小缩略图）时非 Bayer settle 延迟 20ms，否则 260ms。`DecodeService.gpuRawTexture` 缓存命中打印 `TIMING gpuCacheHit`。
- 实测：RAF DSCF0119 placeholder 51–78ms、final 922–1084ms（appleRender 502–673ms；v0.35 1121–1932ms）；`/tmp/yuze_fuji_pair` 两 RAF 软链 `YUZE_AUTOTEST_REVISIT=1`：a final 901ms，b final 538ms，回到 a placeholder 29ms → gpuCacheHit → apple final 75ms（另轮 72ms），rawApplied=true status=RAW 色彩·Apple RAW（缓存命中 <100ms 达成）。DNG v0.36 未测：/Volumes/<external> 卸载，v0.35 记录 140ms/6148ms 保留为待复测。
- Bayer 代码未改；Sony/OM 样片在已卸载外接卷，本轮未重测，历史数据 207ms/334ms 保留。

### XMP 写队列
- 新 `XMPWriteCoordinator.swift` actor：每 path 250ms debounce，新 enqueue 取消旧 Task 覆盖最新 marks；同步写串行；失败 stderr + NotificationCenter .xmpWriteFailed；AppState.init observer → toast "XMP 写入失败：…（照片文件未被修改）"；prepareToQuit flushSync；selftest 结束前 flushSync；persistMarks 接入 enqueue。
- 单测：3 次连续 marks（debounce 5s）→ pendingCount=1、flush written=1、writeCount=1、最终 rating3/reject/green、未知 crs:Exposure2012 保留；损坏 XML 写入失败原文件不变、coordinator failed=1、lastErrors 记录。SELFTEST marks 通过（rating=5 flag=pick color=Red pickFiltered=1，sidecar xmp:Label Red/xmpDM:pick 1）。

### 对焦点
- `FocusService.nikonGridGeometry`：解析 AFPointsUsed 名称，按机身映射 Z8/Z9 27×15、Z6III/Zf/Z5II 23×13、Z50II 21×11、Z6/Z7/Z30/Z50/Zfc/D780 9×9、D6 15×9、旧 39/51 近似 11×5；半格中心、多焦点并集；未知返回 nil。readRawFocus Nikon 优先真实 X/Y，否则 AFPointsUsed → RawFocus → transform flip 3/5/6。无实拍 AFPointsUsed 样片，单测覆盖中心/角点/多焦/Z8/Zf/未知/旋转，待实机校准。
- `FocusService.fujiGeometry`：取包含 FocusPixel（±2px）的最小 FaceElement/FacePositions 矩形尺寸，中心仍 FocusPixel；单测合成 face+eye 验证最小框/中心/外部/空。真实带面框 RAF 样片仍缺待验证。
- 内置 ExifTool 最终跑：Canon R10/Nikon Z6II/Fuji X-T50/Panasonic LX100 4 品牌通过；Sony/OM 软链外接卷已卸载 → focus none（非回归，无法读取）；v0.35 六品牌日志保留，待挂载复测。非 Sony 竖拍仍无样片。

### 配置/缓存/基准
- 新 AppConfig.swift：AppConfig(schema1, 默认筛选 rating/flag/color、cacheMode memoryOnly/global/project、cacheDirectory、exifToolStrategy bundledFirst/systemFirst/bundledOnly、windowWidth/Height；不存评分标记)、AppConfigStore（Application Support/local.yuze.culler/FramePick/config.json、normalize/clamp、decodeForImport 校验、exportData/importJSON）、ExifToolStrategy/CacheMode、CacheLocation（resolveRoot/configure/thumbnailRoot/clearDiskCache）、ThumbnailDiskCache（SHA256 path|mtime|size|maxPixel PNG）。
- AppState.init 配置 CacheLocation；openFolderInternal 用默认筛选（无 restoreFilter 时）+ configure cache；FocusService.resolveInvocation 按 exif strategy 排序（保留 YUZE_FOCUS_NO_SYSTEM 优先生效）；FramePickApp.defaultSize 读 config + CommandMenu("配置")：导出/导入配置、清空磁盘缩略图缓存、Finder 显示配置目录；AppState+Config.swift 提供 export/import/choose 面板/clear；ThumbnailService 读/写磁盘缩略图（默认 memoryOnly 不写盘）。
- `YUZE_AUTOTEST_IMPORT_CONFIG`：config import=ok rating=4 flag=pick color=green cacheMode=global cacheRoot=/tmp/yuze_cfg_cache exif=bundledOnly，验证目录创建；hook 结束恢复默认 config/memory cache。单测 JSON roundtrip/normalize/异常 schema/JSON 拒绝/CacheLocation 三模式 root。
- `scripts/perf_10k_scan.sh` + `YUZE_AUTOTEST_SCAN_BENCH=1`：10000 空 JPG + 20 目录 → files=10000 folders=20 ms=122.7（仅扫描不解码），默认清理，KEEP/REGENERATE 可选。

### UI 回归 / 拆分 / 提示
- ui_regression.sh + scripts/window_id.swift + docs/ui-baseline 4 张（800px）；本次全部 PASS：compare6 0.01、filemanager 0.02、folderpicker 0.35、xmpsync 0.01（阈值 18）；ci_regression.sh 末尾非阻塞调用 UI 回归。
- 新 selftest YUZE_AUTOTEST_CANCEL_TRANSFER=1：progressCleared=true taskCleared=true copiedBeforeCancel=0/2 notice=已取消：复制完成 0 项 → …；保留原有 selftest。
- AppState 拆分：AppState+Marks.swift（togglePick/toggleReject/clearFlag/setColorLabel/toggleColorLabel/handleMarkKey/setFlagFilter/setColorFilter/clearAllFilters），AppState+Config.swift（配置缓存动作）；XMPWriteCoordinator 独立 actor；AppState.swift 仍约 2400 行（中心状态+selftest hooks），完整子 store 未完成。
- 筛选空提示：rebuildFilteredFiles 在 active filter 无匹配且有 knownSidecars 缺失时输出缺少 XMP 张数/建议清除筛选或 XMP 同步助手；ContentView 显示并加“清除全部筛选”按钮；knownSidecars 来自 loadRatings 实际 keys，persistMarks 登记新写路径。连拍组菜单已写“按修改时间相邻”。

### 验证与版本
- swift build -c release / ./scripts/build_app.sh 通过；swift test **17 tests, 0 failures**；版本 0.36.0(52)；Bundle ID 未改。
- selftests：marks rating5 pick Red pickFiltered1；undo move=true canUndo=true restored=true files2/2；cancel progressCleared taskCleared copied0/2；config import ok…；filemanager create/rename/xmp/trash ok；filter requested4 files1/2；10000 scan 122.7ms；focus 本地 4 品牌通过（Sony/OM 外接卷卸载待复测）；RAF timing/revisit 见上；UI 4 PASS。
- 文档：README/NOTES/开发情况说明 v0.36.0；备份 _backup/v0.35.0/；文档/用户手册未同步 v0.36 的全部新快捷键（配置菜单/缓存/队列是内部及菜单，不影响既有操作）。



## v0.36.0 补记：23:24 外接盘重新挂载后的复测（覆盖前文“待挂载”项）**：<external> 与 <external>已挂载（G2 卷名/路径变为 `/Volumes/<external>`）。用挂载盘上的替代样片实测：
- Sony `DSC00159.ARW` focus：`center=0.497,0.396 size=0.016,0.023 area=Animal Eye Tracking mode=AF-C` ✅
- OM System `om1mark2/<user-folder>/P1050830.ORF`（OM-1MarkII；AFFocusArea `279 267 16 18`）：`center=0.448,0.575 size=0.025,0.037 area=AF Area mode=MF; C-AF, MF, Imager AF` ✅（原 P4290018 不在新卷路径）
- 线性全景 DNG 替代样片 `<user-folder>/DSC08640-Pano.dng`（13493×4143，非 Bayer）：`placeholder 146ms`（<300ms）、`appleRender 4482ms`、`apple final 4970ms`，截图 `/tmp/v036_dng_final.png` 状态 `13493 × 4143 · RAW 色彩 · Apple RAW`，直方图/高亮暗部提示/裁切正常。该文件与 v0.35 的 `DSC07260-Pano.dng`（10399×6743，6148ms）不同，不能直接当同文件 before/after，但同类线性全景 DNG 最终 <6.1s、占位 146ms 达标。
- 六品牌内置 ExifTool 横拍 focus 均有实拍证据；Nikon AFPointsUsed 网格、Fuji 面框、非 Sony 竖拍仍是合成单测/代码级待实机。


## 2026-12-20 v0.37.0：性能归因 + 对焦点复测 + UI 动作回归 + MarksStore

### DNG/RAF 归因
- 固定复制样片到 /tmp/framepick_fixtures/RAF/DSCF0119.RAF（SHA256 235316…a448894，7728×5155 native）与 DNG/DSC08640-Pano.dng（f34da9…15b5c0，13493×4144 native）。
- 独立 A/B（ciraw_scale_ab.swift → docs/artifacts/ciraw_ab_v037.log，2048 输出）：RAF baseline 1126ms / draft 735 / scale 312 / draft+scale 278；DNG baseline 4506 / draft 4427 / scale 4452 / draft+scale 4410。scaleFactor 是 RAF 主收益；DNG 无显著收益；不启用 draft（避免未验证画质差）。
- 实现 AppleRawRenderer.renderTexture：在 outputImage 前用 filter.nativeSize 设 scaleFactor=min(1,maxPixel/maxNative)；out extent 若按比例缩小则 full=extent/scale（nativeSize 尺寸，RAF 7728×5155 / DNG 13493×4144，较旧 extent 多 1–3px），否则原 CI transform 回退；仅 fit/zoom 缩放，full 不缩放。日志显示 full 尺寸变化。
- 同文件 v0.36→v0.37：RAF placeholder 51–78→51–67ms，appleRender 502–673→293–361ms，final 922–1084→721–774ms（约 -30~36%）；DNG placeholder 146→110–146ms，appleRender 4482→4400–4447ms，final 4970→4855–4981ms（持平无回归）；Apple cache hit 72–75→70–77ms（仍 <100ms）。
- DNG 内嵌预览仅 256×58（raw-identify），大代理无快速来源；LibRaw CPU half/full 对同 DNG 返回 rc=-2 Unsupported（libraw_dng_bench.c: half0 3ms half1 28ms）；路径 A/C 不可行。直渲 12/12 失败不再重复。更正 v0.36 误判：专用队列“令 DNG 卡死”实为 G2 卸载样本缺失；RAF 专用队列 1129 vs 1084 无收益，保留 mtlDevice CIContext+detached。
- 新 scripts/perf_nonbayer.sh 接入 ci_regression.sh：软阈值 placeholder<300、RAF final<1200、DNG final<6500、cache<100；最终 CI：RAF 54/727ms，DNG 116/4981ms，cache 77ms，0 warnings。

### 对焦
- 挂载盘复测六品牌横拍内置 ExifTool 全部通过：Sony .497,.396；Canon .422,.492；Nikon .500,.500；Fuji .430,.709；Panasonic .490,.510；OM P1050830 .448,.575（AFAreas 279 267 16 18 换算一致）。
- 额外下载 CZP_0300/0301.NEF（均 Single + AFCoordinatesAvailable Yes，真实 X/Y 3024/2012，无 AFPointsUsed）与 DSCF0120.RAF（Zone，FocusPixel 1591 2086，无 Face 标签，Horizontal）；挂载盘 maxdepth4 无 NEF/RAF 用户文件。Nikon grid/Fuji face/非 Sony 竖拍样本仍缺 → 待实机，不假装通过。
- UI：areaMode 含 grid approx 时 focus 框上方显示「近似网格 · 未实拍校准」胶囊，底栏 `焦点≈`，help 说明估算未校准。

### UI 动作回归
- osascript System Events 报“osascript 不允许辅助访问”(-1728)；真实物理点击/拖拽未自动化，不用 CUA 绕过。
- 新 scripts/ui_click_regression.sh：以 selftest hooks 执行按钮绑定动作 marks/undo/cancel/xmpConflict/filemanager；新 YUZE_AUTOTEST_XMP_CONFLICT=1 输出 `scan1=1 readBack=2 marksOK=true afterReadConflicts=0 scan2=1 written=2 failed=0 writeMarksOK=true afterWriteConflicts=0`（先修 XMP 写钩子转义显示字面量问题）；新 YUZE_AUTOTEST_PICKER_REQUEST=1 → `pickerRequest serial=1`，截图 /tmp/framepick-ui-click/picker-open.png 确认 FolderPickerView(opening:true) 弹出。
- scripts/ui_regression.sh 仍 4 项 PASS（0.00/0.02/0.22/0.01）；ci_regression 末尾接入 ui_click_regression（非阻塞）与 perf_nonbayer。
- 文档 §13.3 列 5 步可重复人工点击清单（拖拽复制移动、进度取消、Undo、XMP 冲突确认、⌘O 选择器导航）。

### 子 store / XMP 小修 / 版本
- 新 MarksStore.swift @MainActor ObservableObject：拥有 @Published ratings/flags/colors/knownSidecars；methods marks/reset/applyLoaded(只填缺失)/markSidecarKnown/renamePath/remove。AppState 移除这些 @Published 存储，保留 computed get/set 转发（API 不变）+ Combine objectWillChange 桥接；loadRatings/persistMarks/renamePath 改调 store。AppState 仍 2444 行（新增 selftest hooks 抵消减少量；行数未降，职责已迁），TransferCoordinator/XMPCoordinator 完整 store 未迁。
- XMPWriteCoordinator.performWrite 返回 Bool，flush 仅按本次写入结果计 written/failed；新增 testXMPFlushCountsOnlyCurrentFailureAndRecovers（先失败(0,1)、修复后(1,0)且 lastErrors 清除）；测试总数 19 全通过。
- 版本 0.37.0(53)，Bundle ID 未改，app 约 26MB；备份 _backup/v0.36.0/；README/NOTES/开发情况说明 §13/用户手册版本更新。
- 最终验证：swift build -c release、swift test 19/19、build_app.sh、ci_regression.sh rc=0（含 UI 外观、动作 hooks、perf soft）；六品牌 focus via CI 通过；遗留：实拍网格/面框/竖拍、物理点击回归、AppState 行数/完整 store、DNG ~5s 视觉等待未解、P2 未推进。


## 2026-12-20 v0.38.0：TransferCoordinator 真迁移 / full RAW 计时 / 近似网格开关 / 文档统一

- TransferCoordinator.swift @MainActor ObservableObject：拥有 @Published transferProgress/canUndoFileOp、activeTransferTask、undoRecord（didSet）、isTransferActive；transferPhotos/transferCurrentPhoto/cancel/performUndo 编排与 notice 组装；AppState 删除对应 @Published 存储与 transfer/undo 大部分实现，仅保留 coordinator + computed 只读转发 + applyTransferCompletion（宿主列表/筛选/刷新后果）+ undo 刷新入口 + 薄转发；init 绑定 host weak、Combine objectWillChange 桥接；fileOperationSerial 在 coordinator 完成时自增。
- 既有 maybeRunSelfTest() 整体移到 AppState+SelfTest.swift（internal；presentedFrameCount/pendingSteps/trace/decode/selectionEpoch 改 internal；activeCleared 用 !isTransferActive）；本轮仅新增 YUZE_AUTOTEST_FULLRAW=1 hook（在 extension）。
- 行数：AppState.swift 2444 → 2071（-373，-15.3%），非新增 hook 抵消；新增 testTransferCoordinatorOwnsProgressAndUndoRecord（空状态/设置 undoRecord 后 canUndo/真实 move undo restored=1/record 清空/再次 nil）；测试 21 通过。
- full RAW（固定样片）：RAF fit final 721–873ms、zoom 419ms 2560×1707、full 927ms appleRender 821ms 7728×5152 applied=true 可接受；DNG fit ~4.9–5.1s、zoom 7359ms 2560×787（本轮偏慢，波动）、full 4762ms appleRender 4723ms 13493×4143 applied=true，<30s 未超时但已知 ~5s 慢路径；scaleFactor 只在 maxPixel 非 nil fit/zoom 使用，full maxPixel nil 保持原全幅 CI 回退，不优化 full；pixelSize 各路径差 1–5px 取整观察。
- AppConfig：showApproxFocusGrid=true、firstApproxFocusNoticeShown=false；custom init(from:) decodeIfPresent 默认值兼容旧 JSON；normalized 保留；testApproxFocusConfigDefaultsAndLegacyDecode。
- AppState：focusIsApproxGrid/focusOverlayVisible/focusApproxHiddenBySetting；handleApproxFocusNoticeIfNeeded 首次 toast + 写 firstNotice=true；toggleApproxFocusGrid 配置菜单开关写回；关闭后不画近似框，底栏“焦点≈已隐藏”，真实 X/Y 仍显示；近似框胶囊保留；FramePickApp 配置菜单 ✓ 显示近似对焦网格。
- UI 边界：scripts/ui_click_manual_checklist.md（拖拽复制/移动确认、进度取消、Undo、XMP 冲突确认、⌘O 选择器导航人工步骤 + 未覆盖项）；ui_click_regression 仅动作级 selftest，非鼠标点击；AppleScript 权限 -1728，未绕过；ci/README/§14 明确 CI rc=0 不代表物理点击；UI 截图基线 4 项 PASS。
- perf_nonbayer.sh/ci_regression.sh 注释 DNG final<6500ms 为 known slow path guard-only，非性能目标；缺失样片跳过并记录；软警告数输出；XMP flush 修复测试保持通过。
- 版本 0.38.0(54)，Info.plist/底栏/README/NOTES/开发说明头部+§1+§14/使用说明（DNG/RAF/cache 预期：DNG 占位 110–146ms、final~5s 期间可浏览/缩放占位；RAF final 0.7–1.1s；cache 70–80ms）；开发说明顶部“当前状态以最新 §14 为准，§1–§13 历史”；备份 _backup/v0.37.0/。
- 最终验证：swift build -c release / swift test 21 / build_app / ci_regression（含 ui_regression、ui_click_regression、perf_nonbayer、六品牌 focus、transfer/cancel/undo/marks/filter）rc=0；遗留：实拍 AFPointsUsed/Fuji 面框/非 Sony 竖拍、AppState 2071 行/XMPCoordinator 未迁、物理点击未自动化、DNG ~5s 未优化、P2 未做。


## 2026-12-21 v0.39.0：XMPCoordinator 真迁移 / DNG zoom 复测 / pixelSize 审计

- XMPCoordinator.swift @MainActor ObservableObject：拥有 XMP 同步助手状态（files/existingCount/conflicts/scanning/busy/status/pendingAction/lastResult）+ 同步逻辑（scanConflicts/readBack/writeMemoryToSidecars/rescanCurrentFolder/rescan/requestAction/cancelPendingAction/perform）+ XMP 标记支撑（loadRatings/persistMarks/setRating/setFlag/refreshVisibilityIfNeeded/marksSnapshot/emptyFilterMessage）+ xmpWriteFailed observer；共享 MarksStore、weak host AppState + Combine objectWillChange 桥接；AppState init 必须先初始化 xmpCoordinator 再使用 self。
- XMPSyncView 删除全部 @State 与 rescan/requestAction/perform，改为 state.xmpCoordinator；UI 不变；AppState 删除 XMP 存储/逻辑/wrappers（xmpScanConflicts/xmpReadBack/xmpWriteMemoryToSidecars 实现与 wrapper、loadRatings、marksSnapshot、persistMarks、refreshVisibilityIfNeeded、setRating/setFlag 实现、XMP 空筛选提示分支、xmpErrorObserver），rating/flag/color getter 与 setRating/setFlag/setRatingFilter API 移到 AppState+Marks.swift（调用方 API 不变）；selftest xmpConflict 直接调 coordinator；按硬约束未移动任何 selftest hooks。
- AppState.swift 2071 → 1899 行（-172，-8.3%，<1900）；新增 testXMPCoordinatorScanConfirmReadBackWriteAndFailureCounts（扫描 conflict；有冲突 requestAction→pendingAction 不立即写；确认 readBack 后 MarksStore 正确且 conflicts=0；无冲突 writeMemory 直接写；坏 XML 写失败 lastResult “失败 1 个”且原文件不变）→ 22 tests 全通过；selftest xmpConflict 回归 scan1=1 readBack=2 ... afterWriteConflicts=0。
- DNG zoom 稳定性：发现 v0.38 fullraw hook 只 sleep 2s 就 zoom，此时 DNG fit 仍在渲染（fit final ~4.9s）→ 并发争用 7359ms。v0.39 hook 先等 statusText 含 Apple RAW（max10s）再 zoom，新增 YUZE_AUTOTEST_ZOOM_ONLY=1。4 次 fresh launch DNG zoom appleRender 4589/4478/4460/4505ms（2560×787 full=13493×4148），fit appleRender 4983/4438/4492/4534ms、final 5457/4903/4957/4999ms → zoom 中位 ~4492ms 与 fit 同量级，非稳定慢路径。DNG full 本轮 5165/4890ms（参考 4762；applied=true 13493×4143），known slow ~5s；RAF fit final 796–845ms、zoom 432ms、full 本轮 2501/4571ms（此前 927ms，无渲染改动，波动观察）。用户手册预期：DNG fit/zoom/full 4.5–5.2s；fit 未完成立刻缩放 ~7s 属并发等待；RAF fit 0.7–1.1s/zoom ~0.4s/full 0.9–4.6s 波动；cache 70–80ms。
- pixelSize 审计：DecodeService gpuTexKey = maxPixel|EV|USM|contrast|path（fit 2048/zoom 2560/full 分桶），不含 pixelSize；XMP xmpURL 仅删除扩展名换 .xmp；marks/XMP 匹配均按照片 URL path；1–5px 差异只影响显示 metadata → 不影响缓存命中/XMP 路径/已有 sidecar；键未改，加注释。
- 文档：版本 0.39.0(55)；README/NOTES/开发说明顶部+§1+§2 历史注记+§14.6 更正+§15/使用说明（DNG zoom/full 预期）；备份 _backup/v0.38.0/；顶部“当前状态以 §15 为准，§1–§14 历史”。
- UI 边界/样片：保留动作级 selftest + scripts/ui_click_manual_checklist.md，未获取辅助功能权限/未绕过/无 XCUITest；无新增 AFPointsUsed/Fuji 面框/非 Sony 竖拍样片，继续待实机；Nikon 近似标识+首次提示+配置开关不变；P2 未做。
- 验证：swift build -c release / swift test 22 / build_app.sh / ci_regression.sh rc=0（UI 基线 4 PASS、动作 hooks、perf soft warnings 0、六品牌 focus、transfer/cancel/undo/marks/filter/xmpConflict/revisit/import_config/scan_bench/fullraw 等既有 hooks 保留）。


## 2026-12-21 v0.40.0：自用版结构收尾完成声明（最后一轮）

- RAF full 五次 fresh launch（固定 RAF，fit 完成后 zoom→full）：fit appleRender 669/350/322/383/306ms、fit final 1126/766/763/793/718ms；zoom 478/417/379/430/397ms；full appleRender 1057/5240/1207/4395/3588ms、full final 1151/5334/1261/4481/3680ms（全部 applied=true 7728×5152）。中位 final 3680ms >2s，3/5 >2s → RAF full 相对 v0.38 927ms 稳定波动/变慢，原因待查（可能内存/系统负载/scaleFactor 交互；vm_stat free+inactive 1050–1206MB、loadavg 2.87–7.08、pmset 无 thermal warning 记录，无简单相关）。本轮不改 full 渲染逻辑；fit/zoom/占位/缓存未回归。DNG 同轮 fullraw：fit final 5064ms、zoom 4492ms、full 4737ms（applied=true，13493×4143）。
- XMPCoordinator 边界审视（P0）：检查 setRating/setFlag/persistMarks/loadRatings/refreshVisibilityIfNeeded/marksSnapshot/emptyFilterMessage。决定不迁移：MarksStore 保持纯内存状态 store（applyLoaded/rename/remove/marks），XMPCoordinator 保留 host-aware 标记应用 + sidecar 持久化/加载 + 同步助手（需要 AppState 筛选/重建/host 通知；迁回会引入 host/筛选耦合风险），XMPWriteCoordinator 仍是串行磁盘队列。marksSnapshot（纯快照）与 emptyFilterMessage（XMP 缺 sidecar 文案）列为可选后续整理，无功能收益不迁。仅在 XMPCoordinator.swift/MarksStore.swift 文件头加边界注释；调用方 API 未变；22 tests 保留通过。
- 物理 UI 点击自动化长期方案（不再 TODO）：动作级 selftest + 外观截图基线 + scripts/ui_click_manual_checklist.md 人工清单；AppleScript 辅助功能权限未获（-1728），不绕过、不新增 XCUITest；ci_regression 注释保留非点击边界。
- 样片：检查挂载 <external>/<external>/新 <external>（maxdepth 4）无 NEF/RAF；此前 raw.pixls.us 额外样片（CZP_0300/0301 Single 含真实 X/Y、DSCF0120 无 Face 标签横向）仍无三类样本；Nikon 近似网格标识/首次提示/可关闭保持，Fuji 面框/非 Sony 竖拍仅合成单测，待实机不假装通过。
- 停止声明：docs/FramePick-开发情况说明.md §16「自用版结构收尾完成声明」（P1-3）：列已完成核心能力、已知限制（样片三缺、物理点击长期方案、DNG ~5s、RAF full 波动、P2 未做）、后续按需维护范围（新样片再校准、分发需求再产品化、真实 bug 再修）；明确不再自动生成下一轮结构性收尾任务；README/NOTES 同步；顶部当前状态以 §16 为准、§1–§15 历史。
- 版本 0.40.0 (56)，Info.plist/底栏/README/NOTES/开发说明顶部+§1+§16/使用说明同步；备份 _backup/v0.39.0/；P2（分发/公证/Universal/沙盒/去 Perl/CI 服务/FRAMEPICK_* 全量别名/10k 真实吞吐）仅说明未做。
- 最终验证：swift build -c release、swift test 22 passed、build_app.sh、ci_regression.sh rc=0；UI 外观 compare6 0.00 / filemanager 0.02 / folderpicker 0.28 / xmpsync 0.01 PASS；transfer/undo/cancel/xmpConflict/filemanager/pickerRequest 通过；perf soft warnings 0（RAF placeholder 53ms/final 811ms；DNG placeholder 118ms/final 4948ms；cache hit 76ms）；Bayer Sony 207ms / OM 296ms 启动 raw；六品牌 focus 通过。


### v0.40.0 开源/GitHub 分发准备补充

- `build_app.sh`：bundle libraw.25.dylib/libomp.dylib/libjpeg.8.dylib/liblcms2.2.dylib 到 Contents/Frameworks；install_name_tool 改 @rpath、删除 /opt/homebrew/lib rpath、加 @executable_path/../Frameworks；默认 ad-hoc 逐库签字（codesign --verify --deep --strict 通过）；DYLD_PRINT_LIBRARIES 验证运行时加载 app 内 Frameworks；设置 FRAMEPICK_CODESIGN_IDENTITY 可 Developer ID/Hardened Runtime/timestamp 签名。
- 新 `package_release.sh`：生成 dist/FramePick-0.40.0-arm64.dmg（自包含，11MB，含 Applications 链接）和 .sha256，hdiutil verify 通过；带 FRAMEPICK_NOTARY_PROFILE 时 notarytool + stapler；当前环境无 Developer ID，所以本地产物是 ad-hoc 内测包，不能宣称已公证。
- 新 LICENSE(MIT)/THIRD_PARTY_NOTICES.md/LICENSES（LibRaw LGPL/CDDL、libomp、jpeg-turbo、little-cms2）；app 内随附。
- 隐私/可移植：脚本去掉 维护者固定 Python 路径，改为 FRAMEPICK_PYTHON/command -v python3；公开文档/脚本脱敏个人路径和外部卷名/相册文件夹名；.gitignore 排除 build/.build/dist/_backup/样片/日志/配置。测试夹具仍不随仓库分发。
- README 加 GitHub Releases 安装、DMG、自包含说明、ad-hoc Gatekeeper 提示、源码构建前提和可选样片说明；开发说明 §16.6 记录。git 本地初始化并提交（不配置 remote、不推送）。


## 2026-12-21 v0.41.0（按需维护增量）：DxO PureRAW 交接 + 缩略图右键菜单收敛

- 新 PureRawHandoff（DxOPureRawHandoff.swift）：findApplication（FRAMEPICK_PURERAW_APP / com.dxo-labs.PureRAWv7…v2.standalone / /Applications 扫描）；supportedExtensions 从目标 app Info.plist 读取并回退内置 RAW 列表（arw/raf/nef/cr3/cr2/crw/mrw 等）；filterSupported 跳过 XMP/不支持/不存在文件；copyRoot 默认 ~/Pictures/FramePick Handoff（AppConfig pureRawCopyDirectory 覆盖，旧 JSON 兼容默认空）；copyFiles 新建唯一 handoff-<yyyyMMdd-HHmmss>-<6hex> 批次目录，只复制 RAW，不覆盖、不复制 XMP、不移动/删除原片；uniqueDestination 处理同批次重名。
- 新 AppState+PureRaw.swift：sendToPureRaw/sendCurrent/sendPicked；原文件模式直接 NSWorkspace.open 原 RAW URL；副本模式后台复制 RAW 到 handoff 批次目录后把副本 URL 交给 PureRAW；toast 明确数量/跳过/副本根目录/启动失败/未安装；不调用 DxO 私有 API，不模拟键盘触发加工（PureRAW 无公开 CLI，确认/开始处理仍在 PureRAW UI）。
- UI：缩略图右键菜单收敛为原生短标签+SF Symbols：发送到 DxO PureRAW 子菜单（原文件/副本）、复制到…、移动到…、在 Finder 中显示；多选复制/移动 N 张到…；长文件名不再进菜单。菜单栏新增「照片」→ 发送到 DxO PureRAW（当前照片/所有 Pick × 原文件/副本）；「配置」加显示 PureRAW 副本目录。
- AppConfig 新增 pureRawCopyDirectory（默认 ""；normalize trim；init(from:) decodeIfPresent 旧 JSON 兼容）。
- 测试：新增 testPureRawHandoffFiltersCopiesWithoutOverwriteAndConfigDefault（支持扩展/过滤/唯一命名/复制字节一致/不复制 XMP/原文件保留/重复批次不覆盖/配置默认归一化旧JSON）；swift test 23 tests 全通过；build_app 通过。
- 实机：用 /tmp/fp_pureraw_test/A.ARW 临时占位触发 YUZE_AUTOTEST_PURERAW=original → `SELFTEST pureraw mode=original app=DxO PureRAW 6.app notice=已发送 1 张原文件到 DxO PureRAW 6；请在 PureRAW 中确认并开始处理`，PureRAW 6 被启动。该文件不是有效 RAW，仅验证查找/启动/传文件链路；真实 RAW 导入与副本实时导入待样片补测。测试后已退出 PureRAW。
- 环境说明：/tmp 夹具隔夜被清理、外接盘未挂载，本轮未重跑依赖真实 RAW 的六品牌 focus/UI 基线/非 Bayer 性能完整 CI；既有 22 测试 + 新 1 测试全通过，无渲染/缓存/写队列改动；待样片恢复补跑。
- 版本 0.41.0(57)；备份 _backup/v0.40.0/；README/NOTES/开发说明头部+§1+§17/使用说明同步；仍按 §16 自用版收尾声明进入按需维护，v0.41 为按需功能增量。后续重新打包 DMG（ad-hoc）并推 GitHub v0.41.0 Release。


## 2026-12-21 v0.42.0（按需维护增量）：可信连拍分组 + 界面设置保存 + 更新检查 + Canon 缩略图缓解

- 新 BurstDetector.swift：ImageIO 读 EXIF DateTimeOriginal/SubSecTimeOriginal + Make/Model；按拍摄时间排序；同相机、相邻拍摄时间 ≤1.5s、16×16 灰度指纹相似度 ≥0.82、最多 12 张才成组；缺日期/相机/缩略图不自动分组（不按 mtime 猜）；fingerprint/similarity 纯函数；detect 可注入 info/thumbnail 供测。
- 新 BurstCoordinator.swift @MainActor ObservableObject：groups/scanning/lastScanNote/canUndo；scan 异步用 ThumbnailService；applyKeep 仅在确认后设一张 pick 其余 reject，记录打组前旗标快照；undoLastGroupMark 恢复；关闭时 clear。无删除/移动/星级颜色改动。
- 新 BurstReviewView.swift sheet：逐组显示张数/最大间隔/相似度、横向缩略图；默认不预选，必须人工点选保留张 + 二次 NSAlert 确认才 applyKeep；支持重扫/撤销上次/关闭；空结果说明。顶栏照片菜单和菜单栏照片入口「连拍分组审阅…」；配置菜单开关 enableBurstGrouping（默认 true）；旧 mtime 直接打组/废纸篓 UI 入口移除（保留旧方法/BurstGrouper 历史测试）。
- AppConfig 新增：showHistogram/showExif/showFocusPoint/showSidebar/showFilmstrip/usmEnabled 默认 true、focusPeakingMode 默认0（normalize clamp 0...3）、enableBurstGrouping true、autoCheckUpdates false；custom init(from:) decodeIfPresent 旧 JSON 兼容。
- AppState+Interface.swift：init 调 applyInterfaceSettingsFromConfig() 恢复；interfaceFingerprint + ContentView .onChange 调 persistInterfaceSettings() 自动保存；配置菜单「恢复默认界面与设置…」NSAlert 确认→resetToDefaults+apply UI+clear burst+memory cache；不删照片/XMP/缓存文件；导入配置后也 apply UI。未做窗口拖动实时保存/sheet持久化。
- 新 UpdateChecker.swift（URLSession，GET GitHub releases/latest，semver isNewer，12s timeout）+ AppState+Updates.swift（手动检查 NSAlert 打开下载页/最新 toast；autoCheck 延迟2.5s静默；toggleAutoCheckUpdates）；配置菜单「检查更新…」「✓ 启动时检查更新」；只检查+打开下载页，不自动下载/替换。测试未跑网络。
- Canon 缓解：ThumbnailService.maxConcurrent 3→2；DecodeService.extractPreview 加线程安全 4 项 LRU 预览字节缓存（path key；缩略图/主图共用一次 LibRaw 提取；全局 LibRaw mutex 竞争缓解）。无解码结果变化；未用 CR3 实测（样片不可用），仅代码路径缓解，待用户复测。
- 单测新增 testBurstDetectorUsesTimeCameraAndSimilarity + testUpdateCheckerAndInterfaceConfigDefaultsAndLegacyDecode；25 tests 通过；build_app/package_release 通过；DMG 0.42.0 生成；GitHub 推送发布。
- 遗留：手工合并/拆分 UI 未做；真实连拍/Canon CR3 性能/界面持久化实际 UI 交互未实机验证（无样片或未做点击自动化）；更新检查未实际联网验证；既有样片依赖 CI 跳过。


### v0.42.1（59）：长连拍支持
- BurstDetector.defaultMaxSize 12→500；AppConfig.burstMaxSize 默认 500（clamp 2–2000，旧 JSON 默认 500）；BurstCoordinator 传配置值；BurstReviewView LazyHStack；新增 70 张 30fps 合成序列单测 → 1 组 70 张；25 tests 通过；README/使用说明/开发说明 18.6 更新；备份 _backup/v0.42.0/。
- Canon CR3 复制/改名可作长组 UI/内存/撤销压力夹具：副本 EXIF 时间相同、画面相同 → 同组；不能校准真实间隔/画面相似度/CR3 性能；不改原片。


### v0.42.2（60）：真实奥之心连拍校准 + 阈值 0.75 + 预取加速
- 通过 YUZE_AUTOTEST_BURST=1 / YUZE_AUTOTEST_BURST_DETAIL=1 只读测试 KIOXIA 真实 OM-1MarkII 连拍（lianpai1/2/3/5/7/9 基本成 1 组或按 9 秒间断正确两组）。lianpai6 81 张与 lianpai8 64 张在 sim>=0.82 时误拆；明细 lianpai6 最低相邻相似度 0.761、全部相机相同且间隔≤1s；调到 0.75 后两者各 1 组（平均 0.86/0.92），lianpai7 9 秒间隔仍正确拆开。根目录 4830 张 0.75 诊断 156 组、最大 365、耗时 196.4s（需人工抽查，非零误分证明）。
- 默认 minSimilarity 0.82→0.75；ThumbnailService cache/inFlight key 加 maxPixel（纹理指纹 64px 不污染 filmstrip 360px）；BurstDetector 并发预取指纹（ThumbnailService 2 并发）；lianpai5 224 张 10.18→7.16s，lianpai6 81 张 1.80→1.38s，lianpai8 64 张 1.19→0.80s；4830 全量未重跑并行后耗时，预计约减半仍分钟级；扫描仍需后台/可取消体验。
- 版本 0.42.2(60)；25 tests；README/使用说明阈值更新；备份 _backup/v0.42.1/；Canon CR3 卷内未找到，Canon 性能与连拍阈值仍待验证。


### v0.42.3（61）：连拍指纹快速路径
- BurstDetector.fastFingerprint：ImageIO embedded 64px thumbnail 指纹并行，不占 LibRaw mutex；detect 并发优先 fast，失败回退 ThumbnailService(64px)。真实 OM 样本：lianpai5 224 张 7.16→3.34s（热）；lianpai6 冷启动 9.09s（波动变慢）、lianpai8 1.70s（波动）；分组结果不变（1组 224/81/64，sim 0.95/0.86/0.92）。25 tests；版本 0.42.3；备份 _backup/v0.42.2/；仍需可取消扫描/大目录等待 UX 改进。


### v0.42.4（62）：连拍扫描默认关闭
- 原因：拍鸟/连拍是少数需求，默认开启会给普通用户额外负担/误操作担忧；AppConfig.enableBurstGrouping 默认 true→false；decodeIfPresent 旧 JSON 缺字段也 false；显式 true 配置仍保留。默认不扫描/不计算指纹；审阅入口禁用提示去配置开启。测试断言更新（默认/legacy false，显式 true roundtrip）；版本 0.42.4 (62)；备份 _backup/v0.42.3/。


### 本地未发布优化（待上传）：操作观感与快捷键巡检
- EV/对比 − 按钮扩大点击区域 26×24 + contentShape、字号 11、边界 disabled 变暗、help 提示；数值按钮 24 高。逻辑 −0.33/−1 原本正确，问题主要在 9pt 图标点击区。
- 常见快捷键：Space/Shift+Space 下一/上一；[ ] EV ∓0.33；, . 对比 ±1；M USM；I EXIF；H 直方图；F 焦点；L 侧栏；T 胶片条；C 对比；保持在画布焦点且不拦输入框/⌘⌥⌃ 组合。
- 新 ShortcutsView + 菜单「帮助 → 键盘快捷键…」⌘/，分类列出快捷键/鼠标/面板；README/使用说明已同步。
- 25 XCTest 通过，build_app 本地通过；仍未 commit/push/发版。


### 版本号整合 v1.0.1（内部构建 65）
- 对外清理：GitHub Releases 只保留最初公开版（重命名 v1.0.0，原 v0.40.0）与当前 v1.0.1；删除 v0.41/v0.42.0–v0.42.4 的 Release 与标签。以后仅在大版本功能/结构更新时上传 Release 并更新外部版本；小调整只在本地累计、递增内部 CFBundleVersion，不单独发版。
- 当前 Info.plist：CFBundleShortVersionString 1.0.1，CFBundleVersion 65；底栏 v1.0.1 (64)。打包 dist/FramePick-1.0.1-arm64.dmg。


### 版本号修正：v2.0.0 → v1.0.1
- 维护者确认允许 1.0.x 小版本：本次整合版外部版本定为 **v1.0.1**，内部构建 **64**；GitHub 原 v2.0.0 Release 重命名为 v1.0.1 并替换 DMG 资产，最初公开版仍为 v1.0.0。策略：有明确价值的批次可发 1.0.x；极小调整只累计内部构建号，不单独发版、不随意 bump 外部版本。

- 版本发布规则补充：下次用户要求上传时，在当前外部版本基础上末位 +0.0.1（当前 v1.0.1 → 下次 v1.0.2）；内部 CFBundleVersion 继续递增；不上传时只在本地累计。

- 更新提示（本地未发布）：autoCheckUpdates 默认 false→true（新安装/缺字段旧配置默认开启启动后约2.5s检查 GitHub Releases；有新版弹窗引导打开下载页，不自动替换）；已有配置显式保存的 false 仍尊重。v1.0.1 现有构建默认仍为关，需下次上传新版本或用户手动开启。


### v1.0.1 重新上传（内部构建 65，外部版本保持 1.0.1）
- 维护者明确要求本次不 bump 外部版本，仍为 v1.0.1；内部 CFBundleVersion 64→65。
- 改动：`autoCheckUpdates` 默认 false→true（新安装/缺字段旧配置启动约2.5s检查 GitHub Releases；有新版弹窗打开下载页，不自动替换；用户显式关闭 false 仍尊重）；旧 JSON decodeIfPresent 默认 true；单测断言更新（默认/legacy true，显式 false roundtrip），25 通过。
- 重新生成 dist/FramePick-1.0.1-arm64.dmg 并替换 GitHub v1.0.1 Release 资产；外部版本号不变。
