# 帧择 FramePick 软件开发情况说明

> 文档类型：软件开发状态 / 技术交接说明  
> 当前版本：**v1.0.1 (64)**  
> 更新日期：2026-12-20  
> 工程目录：`mac-bird-cull`（历史名，保留）  
> 应用产物：`build/FramePick.app`（约 26 MB，含内置 ExifTool）  
> 适用平台：macOS 14+，当前构建 arm64  
> 用户手册：[FramePick-使用说明.md](FramePick-使用说明.md)

> **当前状态以最新节 §18（v0.42.0）为准；§1–§17 为历史记录，保留用于追溯各轮决策与测试数据。** v0.42.0 是按需维护阶段的功能增量（可信连拍分组、界面设置持久化/恢复默认、检查更新、Canon 缩略图竞争缓解），不改变 §16 的自用版结构收尾完成声明；v0.40.0 起已进入按需维护。

---

## 1. 项目概述与当前结论（v0.38.0 摘要）

**帧择（FramePick）** 是本地 macOS RAW 快速看图与选片工具（原「羽择 / YuZe」）。定位不变：本地、不写 RAW、不云端、不导出成片；只写同目录 XMP sidecar，显示层调整不落盘。

当前版本 **v0.42.0 (58)**（2026-12-21，按需维护增量）。**自用版结构收尾完成声明见 §16；v0.40.0 起进入按需维护，不再自动生成下一轮结构性收尾任务。** 当前按需功能见 §17（DxO PureRAW 原文件/副本交接 + 缩略图右键菜单收敛）。 v0.36–v0.39 围绕「性能归因 + 对焦点实机验证 + UI 自动化边界 + 子 store 迁移」收尾：

- **渲染性能**：Bayer Metal GPU 管线保持；非 Bayer 预览先行（RAF 占位 51–67ms、DNG 占位 110–146ms <300ms）+ 后台 Apple RAW settle；v0.37 `CIRAWFilter.scaleFactor` 后同文件 RAF final 721–774ms（-30~36%）、Apple 缓存命中 70–77ms（<100ms）；DNG final 已知约 4.9s（Apple 线性 DNG 引擎限制；直渲 12/12 失败、scaleFactor 无显著收益、内嵌预览仅 256×58、LibRaw 返回 unsupported，保留 RGBA8 回退）。v0.38 补测 full RAW：RAF full 927ms、DNG full 4762ms（均 <30s；full 不走 preview scaleFactor）。
- **对焦点**：内置 ExifTool 13.55 + 系统回退；六品牌横拍实拍通过（Sony/Canon/Nikon/Fuji/Panasonic/OM，详见 §14）。Nikon AFPointsUsed 网格为近似（UI `焦点≈` + 框上“近似网格·未实拍校准”+ 首次 toast，可在配置菜单关闭；关闭后底栏 `焦点≈已隐藏`）；Fuji 实拍面框与非 Sony 竖拍仍缺样片，仅几何单测，待实机。
- **工作流**：旗标/颜色/拒绝/组合筛选、快捷键、最近一次 Undo、文件管理独立目录/拖拽/进度取消/保留筛选/⌘O 应用内选择器、自动对比 6 张、mtime 连拍分组、XMP 同步助手冲突确认、直方图来源/RGB 剪切警告、配置导出导入与 memoryOnly/global/project 缓存、XMP 写队列 actor（250ms 合并/flushSync/失败 toast/flush 计数修复）、空筛选 XMP 缺失提示。最近一次 move/rename/trash Undo 与传输状态已真实迁移到 TransferCoordinator。
- **代码结构**：MarksStore（v0.37）、TransferCoordinator（v0.38）、XMPCoordinator（v0.39，拥有 XMP 同步助手状态/冲突扫描/读写/侧车加载/标记持久化/空筛选提示）为真实 @Published 状态所有权子 store；AppState.swift 2071→**1899 行**（-172，约 -8.3%，低于 1900；XMP 逻辑迁出 + 转发删除，未移动 selftest hooks）；AppState+Config/AppState+Marks/AppState+SelfTest/XMPWriteCoordinator 等渐进拆分。**22 项 XCTest** 全通过。
- **UI 回归边界**：UI 外观截图基线 4 项 PASS；动作级 selftest（marks/undo/cancel/xmpConflict/filemanager/picker request）可重复；**动作级 selftest 不是鼠标点击测试**；AppleScript 受辅助功能权限限制（osascript -1728），物理拖拽/取消按钮/Undo 按钮/XMP 冲突确认按钮/⌘O 面板导航仍需按 `scripts/ui_click_manual_checklist.md` 人工确认；未新增 XCUITest 工程。
- **P2 未完成（不阻塞）**：纯 Swift MakerNote/去 Perl、真 Universal/Developer ID/公证/沙盒、CI 服务、FRAMEPICK_* 全量别名、10k 真实缩略图/解码吞吐基准仅文档/检查单说明。

**状态**：开发机自用可用；Bayer Sony/OM 未改且本机复测正常（Sony GPU RAW ~202ms/OM ~292ms 见 §14）；六品牌横拍焦点通过；Nikon 网格明确标“近似、未实拍校准”；DNG 最终 ~5s 为已知慢路径，只防回归。

---

## 2. 交付物与工程结构

```text
mac-bird-cull/
├── Package.swift                       SwiftPM：FramePick 可执行 + CLibRaw + FramePickTests
├── Sources/
│   ├── FramePick/                      Swift 应用源码（约 9k 行）
│   └── CLibRaw/                        LibRaw C 包装（预览/CPU/Bayer 解包/flip 探测/全局锁）
├── Resources/
│   ├── Info.plist                      v0.42.0 (58)，Bundle ID local.yuze.culler（保留）
│   ├── AppIcon.icns / AppIcon-1024.png / AppIcon.iconset/
│   └── ExifTool/                       内置 ExifTool 13.55 Perl 发行（约 20 MB）
├── Tests/FramePickTests/               XCTest 12 项
├── scripts/
│   ├── build_app.sh                    构建 .app，复制 ExifTool，ad-hoc codesign
│   ├── make_icon.py                    Logo 生成（黑曜叠片提亮版）
│   ├── ci_regression.sh                本地 CI：test + release build + 可选样片 selftest
│   └── build_universal.sh              分发给模板（故意 exit 1，未生成伪通用包）
├── docs/
│   ├── FramePick-开发情况说明.md        本文件
│   ├── FramePick-使用说明.md            用户手册
│   ├── 分发工程化.md                    签名/公证/沙盒/Universal 检查单（未实际签名）
│   └── logo.png、screenshot-*.png
├── build/FramePick.app                 本机构建产物
├── NOTES.md / README.md
└── _backup/                            版本文档/截图备份
```

- Swift 5.9，macOS 14+，arm64；`CFBundleIdentifier = local.yuze.culler` 保留（继承外接盘 TCC 权限和最近文件夹缓存；正式分发需迁移）。
- `Info.plist` 版本 `0.35.0 (51)`（**历史记录；当前版本以 §18 为准 = 0.42.0 (58)**），`NSRemovableVolumesUsageDescription` 已有。
- `Package.swift` 仍硬编码 `/opt/homebrew/include`、`/opt/homebrew/lib`、`-lraw`、rpath；当前本机依赖 LibRaw 0.22.x（`libraw.25.dylib`）。

---

## 3. 技术栈与依赖

| 层 | 技术 | 用途 |
|---|---|---|
| UI | SwiftUI + AppKit | 顶栏/底栏/侧栏/胶片条/Sheet、事件、窗口 |
| 显示 | Metal + `CAMetalLayer` | GPU RAW 纹理直显、缩放/平移、峰值/溢出、呈现去重 |
| Bayer RAW | Metal compute + LibRaw C | 解拜耳、相机 WB、S 曲线、USM、GPU 直方图、flip 旋转 |
| 非 Bayer RAW | Core Image `CIRAWFilter` | RAF / 线性 DNG → RGBA8 位图 → `MTLTexture`（同套显示） |
| 元数据 | ImageIO + 内置 ExifTool（Perl） | EXIF、对焦点；系统 exiftool 回退 |
| XMP | 自研 `RatingStore` | `xmp:Rating`、`xmp:Label`、`xmpDM:pick`；保留未知字段 |
| 图标 | Python Pillow + numpy + iconutil | `scripts/make_icon.py` |
| 测试 | XCTest（SwiftPM test target） | XMP/Focus/Filters/Compare/Burst/FolderScanner/FileOps/Undo |

**ExifTool 解析顺序**（`FocusService.resolveInvocation`）：

1. `Contents/Resources/ExifTool/exiftool` + `lib`（`/usr/bin/perl` + PERL5LIB；应用内置）
2. `/opt/homebrew/bin/exiftool`
3. `/usr/local/bin/exiftool`
4. `/usr/bin/exiftool`

调试环境变量 `YUZE_FOCUS_NO_SYSTEM=1` / `FRAMEPICK_FOCUS_NO_SYSTEM=1` 可跳过 2–4 验证内置副本。执行约 65ms/文件，actor 缓存 300 条，并发闸门最多 2 个 exiftool 子进程，任务取消后跳过排队任务。

---

## 4. 模块职责（v0.35.0）

| 文件 | 职责 / 本轮变化 |
|---|---|
| `AppState.swift` (~2.4k 行) | 核心状态机；新增 flags/colors/组合筛选、Undo、进度、XMP 同步、mark/focus/undo/marks selftest；传输/文件管理调用 FileOps |
| `ContentView.swift` (~1.15k 行) + `ContentView+TopBar.swift` | 顶栏/菜单/Sheet 挂载/顶部目标选择流程抽到 extension；底栏加旗标/颜色/组合筛选/色彩信息按钮；对焦点/直方图/EXIF 叠层 |
| `DecodeService.swift` | 增加 `DecodeEpoch`、预览先行（`decodeFastFit` tiny preview 快速返回并补全像素尺寸）、GPU 纹理 epoch 跳过过期排队任务、参数缓存键 |
| `AppleRawRenderer.swift` | 非 Bayer fallback 保留 RGBA8 上传；加 `YUZE_GPU_TIMING`/`FRAMEPICK_TIMING` 计时日志 |
| `GPURawRenderer.swift` / `CLibRaw` / `MetalPhotoPresenter` | Bayer GPU 管线/翻转/直方图/呈现；CLibRaw 注释更新；行为不改 |
| `FocusService.swift` | 内置 ExifTool 查找、并发闸门/取消、计时日志、Fuji FaceElementPositions/FacePositions fallback；`RawFocus`/`transform` 供测试 |
| `FileOps.swift`（新） | 纯文件 I/O：复制/移动（冲突 `-1/-2`、XMP、目录、取消、进度）、新建文件夹、重命名冲突、废纸篓记录、Undo；`FileUndoRecord`/`TransferProgress` |
| `FolderScanner.swift`（新） | 目录扫描/子目录列表/treeRoot 纯逻辑（AppState 委托） |
| `SelectionRules.swift`（新） | `PhotoFlag`/`ColorLabel` 之外，`FlagFilter`/`ColorFilter` 与组合筛选/摘要 |
| `CompareLayout.swift`（新） | 对比显示选择策略（自选最多 9，自动 6）与网格布局（列/行/cellH） |
| `BurstGrouper.swift`（新） | 按修改时间相邻的轻量连拍分组（默认 2.5s、最多 9 张） |
| `XMPRating.swift` | 扩展 `PhotoMarks`、`PhotoFlag`、`ColorLabel`、`XMPConflict`；字段级 patch 保留未知字段；旧 rating 元素/属性兼容 |
| `XMPRating` 相关 `XMPSyncView.swift`（新） | 应用内 XMP 同步助手 Sheet：字段映射、扫描、冲突列表、方向确认、执行结果 |
| `FileManagement.swift` | 文件管理面板：`workingFolder` 独立目录、上级/切换目录、拖拽到文件夹行（复制/移动确认）、进度条/取消、Undo 按钮、保留筛选提示；文件夹选择器不变 |
| `Histogram.swift` | 直方图数据来源标签、高/暗部 R/G/B 逐通道剪切指示、`ColorPolicyView` 色彩策略 popover |
| `ThumbnailService.swift` / `RAWFormats.swift` / `EXIFService.swift` / `CompareView.swift` | 缩略图并发/方向；CompareView 使用 CompareLayout；原功能保持 |
| `TopBarMonitor.swift` / `FramePickApp.swift` | 顶栏窗口行为；菜单：⌘O 改应用内选择器、⌘Z 撤销、⌘A 全选 |

> 结构说明：本轮按约束做「渐进拆分」：纯逻辑/文件 I/O/对比/扫描/分组抽成独立模块与测试目标；ContentView 顶栏菜单拆到 extension。`AppState` 仍是核心 `@MainActor` 状态文件（约 2.4k 行），没有冒进重写，以降低回归风险。

---

## 5. 关键数据流与可靠性设计

### 5.1 非 Bayer 首帧（P0-1）

```text
select(index)
  ├─ is RAW && rawMode
  ├─ hasBayerGpu? ── yes → GPU texture 主路径（不等待 Apple；行为不变）
  └─ 非 Bayer（AppleRawRenderer.supports）
       1. decode.fitPreview / zoomPreview：LibRaw 内嵌 JPEG（tiny DNG 缩略图也立即返回，用容器尺寸补 pixelSize）→ 首屏占位
       2. scheduleRawSettle(delay 260ms)：
            DecodeService.gpuTextureFit(epoch) → AppleRawRenderer.renderTexture
            → applyFitGPUTexture（status `RAW 色彩 · Apple RAW`）
       3. 若过期/切图：DecodeEpoch 不匹配的任务在排队获得槽位后直接跳过
```

- 缓存键：`maxPixel|EV×100|USM|contrastGrade|path`（已在 `DecodeService.gpuRawTexture`），CA 占位图缓存仍在 fitPreview 缓存；`clearCache` 清空。
- `DecodeEpoch.shared`（NSLock）在 `select` 递增；`gpuTextureFit/Zoom/Full` 增加可选 `epoch` 参数，prefetch 使用捕获 epoch；非 Bayer 邻居只预取内嵌预览，不预取 Apple RAW，避免拖慢当前选中。
- `applyFitGPUTexture` 走同一个 `currentGPUFitImage`/CAMetalLayer 路径，直方图来自 Apple texture；切换仍由 `selectionGeneration` 丢弃旧结果。
- **直渲尝试**：本轮用独立脚本实验 `CIRenderDestination(mtlTexture:commandBuffer:)` + `startTask`（private/shared、rgba8/bgra8）返回 `CIContextStartTask Code=2 destination is nil`；`CIContext.render(..., to: mtlTexture, commandBuffer:, bounds:, colorSpace:)` 返回零像素（rgba8/bgra8/rgba16Float 均 0/699392）。因此保留 `CIContext.render(toBitmap:)` → `MTLTexture.replace` 回退；原因已记录，未声称直渲成功。

### 5.2 对焦点（P0-2）

- ExifTool 参数仍覆盖 Sony/Canon/Nikon/Fuji/Panasonic/Olympus 所需标签；新增 `-FaceElementPositions -FacePositions -FacesDetected -NumFaceElements`。
- Fuji `FocusPixel` 继续以 `ExifImageWidth/ExifImageHeight`（回退 PixelX/YDimension、ImageWidth/Height）归一化；如果点落在 `FaceElementPositions`/`FacePositions` 返回的矩形内，取**最小包含矩形**作为 AF 框尺寸，中心仍用 FocusPixel（与相机实际对焦点一致；该分支用代码实现，X-T50 样片无面部框数据，未实机验证）。
- Canon 多点 `AFPointsInFocus`/`AFPointsSelected`/`PrimaryAFPoint` 合并框；Y 向上（EOS）按 `0.5 - cy/H` 处理；Nikon `AFAreaXPosition/YPosition` + `AFImageWidth/Height`；Panasonic `AFPointPosition` 0..1 默认小框；OM `AFFocusArea` 640×480 网格 + `AFPointSelected` 百分比 fallback；Sony 不变；全部经 `transform` 按 flip 3/5/6 旋转。
- **未完成**：Nikon `AFPointsUsed`（自动区域/3D 追踪没有 X/Y 坐标时）的网格到坐标映射未实现；当前直接不显示框，避免画错。未找到带该形态的可用 Nikon 样片，记录为遗留项。

### 5.3 标记、XMP 与筛选（P1-1）

- 内存：`ratings: [path:Int]`、`flags: [path:PhotoFlag]`、`colors: [path:ColorLabel]`，`loadRatings` 用 `RatingStore.readMetadata` 一次读回。
- XMP 字段：`xmp:Rating` 0–5；`xmp:Label` = Red/Yellow/Green/Blue/Purple；保留=`xmpDM:pick=1`、拒绝=`xmpDM:pick=-1`；兼容旧 `xmp:Rating` 元素与属性写法、旧 `xmp:pick` 会规整为 `xmpDM:pick`；空值清除对应元素/属性。未知字段（`crs:*`、CreatorTool、关键词…）通过字符串级 field patch 保留。写入 `Data.write(options:.atomic)`；失败只记 stderr，不会破坏原图；没有自动重写 RAW。
- 筛选：`FilterState{rating, flag, color}`；`SelectionRules.matches/apply` 组合过滤；`hasActiveFilter` / `filterLabel`；星级、旗标、颜色菜单可叠加，全部清除回“全部照片”；筛选影响 `files`/导航/对比/`⌘A`/批量菜单；筛选不删文件。
- 快捷键：画布 key monitor 中 `P` 保留、`X` 拒绝、`U` 清旗标、`R/Y/G/B/V` 颜色（再按取消）；`0–5` 星级、`Z`、`+/-`、方向键保持；输入框文本焦点时不截获。底栏新增旗标/颜色菜单与组合筛选菜单。
- XMP 写入是异步 `Task.detached`；UI 立即更新内存，快速连续按键可能产生多次写，最终以最后一次写入为准；正在写入时退出应用可能丢失最后一次（已知小风险，未做写队列合并）。

### 5.4 Undo 与文件 I/O（P1-1 / P1-2）

- `FileOps.performTransfer` 记录每一对 `original → placed`（含 XMP sidecar），支持目录、冲突命名、`Task.isCancelled` 协作取消与 progress 回调；AppState 用 `activeTransferTask` 持有 detached 任务，`transferProgress` 发布 done/total/title，`cancelActiveTransfer()` 取消剩余项目；已复制/移动的部分保留并更新列表，提示 cancelled。
- `FileOps.renameItem` / `trashItems` / `undo` 均为纯同步函数，可单元测试；`FileUndoRecord` 只保存**最近一次**移动/重命名/废纸篓的 pairs；复制不覆盖 undo；新建文件夹不进入 undo。
- Undo（`⌘Z` 或文件管理「撤销」）：移动/重命名反向 move，目标已存在时跳过并计数；废纸篓把 `trashItem` 记录的 Trash URL 移回原路径，若 Trash 条目已不可访问/清空或原路径被占用会返回明确 message（`"无法撤销：…"` / `"已撤销 N 项，另有 M 项无法恢复…"`），不会盲目覆盖；undo 后刷新当前看图目录并尽量保留当前筛选。
- AppState `transferPhotos` 仍同步入口，但实际 I/O 在可取消的 detached task；进度更新通过 `Task { @MainActor }`; `fileOperationSerial` 递增驱动文件管理面板 `reload()`。
- 筛选保留：`refreshCurrentFolder(preserve:)` 捕获 `FilterState` 传给 `openFolderInternal(restoreFilter:)`；scan 后先 `filterURLs`，XMP 元数据读完后 `loadRatings → rebuildFilteredFiles(prefer:)`；重命名当前主图/当前文件夹（子路径映射）、文件管理操作后刷新都保留星级/旗标/颜色筛选。外部打开新文件夹仍重置筛选（原行为）。

### 5.5 文件管理增强（P1-2）

- `FileManagerView` 增加 `workingFolder`：初始为看图当前目录；`state.folderURL` 变化（且不是目录选择器打开时）会同步；可在面板内「上级」「切换目录…」浏览其他目录，不影响看图窗口；顶部显示“独立目录”徽标。
- 行支持 `.draggable(url)`；文件夹行 `.dropDestination(for: URL.self)`，`isTargeted` 高亮；松开弹应用内选择：复制到这里 / 移动到…（二次确认）/取消；右键也有复制/移动/重命名为/废纸篓；文件夹行有进入箭头。
- 传输中底部显示 ProgressView(value:)、done/total、取消按钮；header 的 isWorking/transferProgress 小 spinner。工具条新增「撤销」，disabled 条件为 `!state.canUndoFileOp || 正在传输`；传输中禁用废纸篓避免并发冲突。
- `runTransfer` 立即调用 `state.transferPhotos` 并提示“后台进行，可在底部取消”，不阻塞面板；完成由 `fileOperationSerial`/`transferProgress` 触发 `reload()`。
- ⌘O：`FramePickApp` 调用 `state.requestSourceFolderPicker()` 递增 `openSourcePickerRequest`；ContentView `.onChange` 调 `chooseSourceFolder()` 打开应用内 `FolderPickerView(opening:true)`；原 `AppState.chooseFolder()` 仍保留但不再被菜单调用。

### 5.6 对比与连拍（P1-3）

- `CompareLayout.displayURLs`：自选 ≥2 显示前 9（3×3）；自动模式从当前锚点取 **6 张**（3×2；不足 6 则实际数量）；`CompareOverlay` 使用 `CompareLayout.grid`，标题/滚动/共享缩放保持。
- `shiftCompare(delta)` 自动模式一次移动 6 张（`CompareLayout.autoCount`），自选模式 no-op。
- `BurstGrouper.groups(urls:maxGap:2.5s,maxSize:9)` 用文件 `contentModificationDate` 相邻差 + 同类图片判断分组，不读缩略图/EXIF/曝光/焦点/hash；属于轻量连拍分组而非视觉相似聚类。
- 「照片」菜单根据当前图所在 group（≥2）出现 `连拍组（N 张…）`：`保留当前，其余标为拒绝`（写 XMP：当前 pick、其余 reject）；`保留当前，其余移入废纸篓…`（NSAlert 确认后 `trashOtherBurstPeers`，当前不动）。未选中/无分组时不显示。

### 5.7 XMP 同步助手（P1-4）

- 入口：顶栏「照片」菜单 → `XMP 同步助手…`（对比模式该菜单禁用）。
- `XMPSyncView` 780×660 Sheet：步骤条 `扫描 sidecar → 冲突确认 → 执行并回读结果`；字段映射表（Rating / xmpDM:pick / xmp:Label 与 Lightroom/C1/Bridge 兼容说明）；统计 照片/已有 sidecar/无 sidecar/字段冲突；冲突列表逐项显示“应用 vs XMP”；操作卡「从 XMP 读回」「把应用标记写入 XMP」。
- `xmpScanConflicts(for:)`：`marksSnapshot` 内存 vs `RatingStore.readMetadata`；仅比较已有 sidecar（sidecar 缺失不算冲突）；冲突非空时点动作只设置 `pendingAction`，必须再点 `确认从 XMP 读回` / `确认以应用为准写入`；无冲突直接执行。两个方向都不静默覆盖；读回会替换内存 Rating/Flag/Color；写入只 patch 三个字段并保留未知字段；结果/失败数显示并完成后重扫。`xmpWriteMemoryToSidecars` 串行 detached 写所有照片。
- 兼容性说明：`xmpDM:pick` 并非 Lightroom/C1 全版本都读写（不同版本旗标语义/存储位置不同）；颜色名 `xmp:Label` 也可能被其他软件映射成自己的标签；星级 `xmp:Rating` 最通用。本助手不做 Lightroom catalog / C1 session 数据库同步，只针对同名 sidecar。

### 5.8 色彩可信 UI（P1-5）

- `HistogramData` 增加 high/low 逐通道剪切判定：R/G/B 各自 253–255 或 0–2 分箱占比 >0.15%。
- `HistogramCard` 增加 `source`（`RAW` / `预览`）标签和底部 `高光剪切 R/G/B` / `暗部剪切 R/G/B` 警告；`ContentView.histogramOverlay` 用 `state.isRawApplied ? "RAW" : "预览"`。
- 直方图按钮 help 标明数据来源 sRGB 8-bit、不管理 ICC/广色域/HDR；底栏新增 `info.circle` 按钮弹 `ColorPolicyView`：说明 RAW 分析视图 vs 相机 JPEG 预览、sRGB 8-bit 不做 HDR/广色域映射、逐通道阈值、非 Bayer Core Image 近似；高光/暗部按钮 help 动态列出当前剪切通道。
- 未做：Display P3 输出、ICC profile 嵌入/转换、16-bit 线性直方图或 HDR 管线；仍为显示层 sRGB 8-bit。

---

## 6. 功能实现状态（P0/P1/P2）

| 项 | 状态 | 说明 / 证据 |
|---|---|---|
| P0-1 非 Bayer 预览先行 | ✅ 完成（直渲保留回退） | RAF placeholder 80ms / final 1932ms；DNG placeholder 140ms / final 6148ms（暖缓存环境）；Bayer Sony 207ms；直渲尝试失败记录 |
| P0-2 对焦点去外部依赖 | ✅ 基本完成；Nikon grid 保留 | 内置 ExifTool 20MB，内置+系统回退+gate 2；六品牌禁用系统路径通过；Nikon AFPointsUsed 网格映射未做 |
| P0-3 结构拆分 + XCTest | ✅ 基本完成 | FolderScanner/SelectionRules/FileOps/CompareLayout/BurstGrouper + ContentView+TopBar；`swift test` 12 passed；AppState 仍大 |
| P1-1 旗标/颜色/拒绝+筛选+快捷键+Undo | ✅ 完成 | XMP 字段兼容+未知字段保留；3 组合筛选；P/X/U/R/Y/G/B/V；最近移动/重命名/Trash Undo；单测+marks/undo selftest |
| P1-2 文件管理增强 | ✅ 代码完成；交互待实机手感确认 | 独立目录/上级/切换、拖拽复制移动确认、进度取消、Undo、筛选保留、⌘O 应用内；截图确认布局 |
| P1-3 连拍/相似 | ✅ 轻量版完成 | 自动对比 6 张（单测+截图）；mtime 分组；保留一张其余拒绝/废纸篓；未使用 hash/曝光/焦点相似度 |
| P1-4 XMP 同步助手 | ✅ 完成 | 菜单入口+Sheet 截图；冲突确认、读回/写入、映射说明；不静默覆盖；仅 sidecar 非 catalog |
| P1-5 色彩可信 UI | ✅ 完成（sRGB 8-bit 范围内） | RAW/预览标注、R/G/B 剪切警告、ColorPolicyView、help；无 HDR/ICC 管理 |
| P1-6 对焦点多机型/竖拍补样 | ⚠️ 部分 | 6 品牌横拍样本/截图；非 Sony 竖拍仍无样片；Fuji Face fallback 仅代码级；Canon 仅 R10、Nikon 仅 Z6II、Fuji 仅 X-T50、Panasonic 仅 LX100、Sony 仅 DSC00159 |
| P2-1 配置/缓存可移植 | ❌ 未做 | 项目缓存仍在内存（重启清空），无配置导出导入/便携模式/万级性能脚本 |
| P2-2 分发工程化 | ⚠️ 仅模板/文档 | `scripts/build_universal.sh` 故意 exit 1；`docs/分发工程化.md` 检查单；未实际 Developer ID/公证/沙盒/Universal |
| P2-3 CI/回归/清理 | ⚠️ 部分 | `scripts/ci_regression.sh`、关键注释清理、文档更新；未接 CI 服务，无自动截图比对基线；FRAMEPICK_* 全量别名未加（仅 timing/no-system 等个别） |

---

## 7. 验证记录（v0.35.0）

### 7.1 构建 / 测试命令

```bash
cd mac-bird-cull
swift build -c release      # Build complete
swift test                  # Executed 12 tests, 0 failures
./scripts/build_app.sh      # Built: .../build/FramePick.app
```

- `Package.swift` 新增 `FramePickTests` target；12 项测试：XMP legacy rating 元素/属性、写入保留未知字段、无 rating 文档插入/清除、self-closing rdf:Description；Focus transform 0/3/5/6 与非法值；SelectionRules 组合筛选/摘要；CompareLayout 列/行/自动 6/自选 9；BurstGrouper mtime；FolderScanner 排序/过滤；FileOps 冲突 `-1` 命名+XMP+move undo；重命名冲突/XMP 改名+undo；新建冲突/废纸篓+undo。
- 测试输出：`Test Suite 'FramePickTests' passed ... Executed 12 tests, with 0 failures`。

### 7.2 selftest（保留原有环境变量）

| 测试 | 命令/样片 | 结果 |
|---|---|---|
| 文件管理 | `/tmp/yuze_fm` 2 ARW（DSC00087 带 4★ XMP）`YUZE_AUTOTEST_FILEMANAGER=1` | `create=ok rename=ok existed=true xmp=true listed=true trashRemoved=1 trashFailed=0 gone=true files=1/1` |
| 批量复制 | `/tmp/yuze_fm_src` → `/tmp/yuze_fm_dst`（2 ARW+1 XMP）`YUZE_AUTOTEST_TRANSFER_ALL=1` | `move=false files=2/2 notice=已复制 2 张照片 → yuze_fm_dst`（保留原 notices 文案） |
| 星级筛选 | `/tmp/yuze_fm_src`（DSC00080 5★）`YUZE_AUTOTEST_FILTER=4` | `filter requested=4 files=1/2 index=1 current=DSC00080.ARW` |
| 标记 + 组合筛选 | `/tmp/yuze_marks` 2 ARW `YUZE_AUTOTEST_MARKS=1` | `marks rating=5 flag=pick color=Red pickFiltered=1 undoable=false`；验证 sidecar 含 `<xmp:Label>Red</xmp:Label>`、`<xmpDM:pick>1</xmpDM:pick>`、xmlns:xmpDM |
| Undo | `/tmp/yuze_undo` `YUZE_AUTOTEST_UNDO=1` | `undo move=true canUndo=true restored=true files=2/2`（移动后能撤销恢复） |
| 对焦点（六品牌、内置 ExifTool、禁系统回退） | `YUZE_FOCUS_NO_SYSTEM=1 YUZE_AUTOTEST_FOCUS=1` + `YUZE_RAW=1` | Sony `center=0.497,0.396 size=0.016,0.023 Animal Eye Tracking AF-C`；OM `0.500,0.500 size=0.025,0.037 AF Area`；Canon `0.422,0.492 size=0.037,0.056 AF Point Expansion (4 point)`；Nikon `0.500,0.500 size=0.047,0.077 Single`；Fuji `0.430,0.709 size=0.035,0.023 Zone`；Panasonic `0.490,0.510 size=0.035,0.035 Pinpoint` |
| 自动对比 6 张 | `YUZE_START_COMPARE=1 YUZE_FOLDER=/tmp/yuze_fast6` | 截图 `/tmp/yuze_v035_compare6.png` 标题 `连拍对比 · 6 张`，3×2 网格，正常共享控制；单测 CompareLayout 自动 6/自选 9 |
| 文件管理 UI | `YUZE_SHOW_FILE_MANAGER=1` | 截图 `/tmp/yuze_v035_filemanager.png`：上级/切换目录/撤销按钮、进入箭头、提示文案；`/tmp/yuze_v032_filemanager.png` 为旧版对照 |
| XMP 同步 UI | `YUZE_SHOW_XMP_SYNC=1 YUZE_FOLDER=/tmp/yuze_marks` | 截图 `/tmp/yuze_v035_xmpsync.png`：映射表、统计（2 张/1 sidecar/0 冲突）、读回/写入卡、步骤条 |
| 内置 ExifTool 确认 | ORF 启动 `YUZE_FOCUS_NO_SYSTEM=1 YUZE_FOCUS_TIMING=1` | log `TIMING focusEngine bundled P4290018.ORF`；截图 `/tmp/yuze_builtin_focus.png` 焦点框/直方图 RAW/高光剪切 R/G/B/色彩信息按钮 |
| 原 selftest 回归 | `YUZE_AUTOTEST=0/2` 等 | 文件管理/传输/筛选/对焦点保留输出；旧比较/选择/筛选代码路径未删 |

### 7.3 性能：before / after（同一台 Apple M5，本机/外接盘缓存状态有关）

| 场景 | Before（v0.34.1） | After（v0.35.0） | 备注 |
|---|---|---|---|
| Sony DSC00159 Bayer GPU fit | 约 180–210ms（同机历史值） | 207ms（GPU 内部 183ms：unpack+scan 170 / demosaic 11 / sharpen 1） | 不等待 Apple；缓存/epoch 额外开销可忽略 |
| OM ORF Bayer | 268–335ms | 334ms（selftest；`TIMING bayer`） | 路径未改 |
| RAF DSCF0119 首帧占位 | 无（等待 Apple 全量） | **80ms**（`fitPreview` 内嵌预览） | 首帧可见 <300ms 达成 |
| RAF 最终 Apple 纹理 | 2.7–3.2s（历史） | **1932ms**（冷启动本轮；另一轮 1121ms；含 Apple 渲染 1485ms + 占位/调度） | 后台替换，期间 UI 可用 |
| 线性 DNG DSC07260 首帧占位 | 无（等待 Apple/长预览） | **140ms**（tiny 缩略图 + 容器尺寸） | 256px 级占位放大显示，后台替换 |
| 线性 DNG 最终纹理 | 5.7–6.1s | **6148ms**（appleRender 5679ms + 调度） | Apple 引擎本身慢；未改 RGBA 上传 |
| 缓存命中 | Bayer 缓存命中 51–93ms（历史 selftest/日志） | Bayer 不变；Apple 最终纹理缓存直接 `cachedGpuTex` 返回、未重新起 CIRAWFilter；占位 fitPreview 缓存直接返回 | 未做独立 Apple 缓存命中微基准；续作可用 revisit hook 测 <100ms 门槛 |
| 缩略图/大 ORF 文件夹 | 37 ORF selftest ~3s（v0.29.x） | 不变（代码未回归） | 本轮未重跑大目录 selftest（时间原因） |

> 说明：Before 的 RAF/DNG 数据来自 v0.29–v0.34 的历史日志/截图记录；After 来自 `/tmp/final_timing_fuji.log`、`/tmp/final_timing_dng.log`、`/tmp/final_timing_sony.log`。每条 `TIMING` 行直接打印：`placeholder ...`、`appleRender ...`、`apple final ...`、`bayer ...`。

### 7.4 已知未验证 / 需实机确认

- 文件管理拖拽内部排序/复制/移动、`切换目录`独立浏览、进度取消、Undo 按钮点击、`⌘O` 应用内选择器弹出这 6 项 UI 交互：已编译+布局截图，尚未自动化鼠标/拖拽回归（`FileOps`/Undo 底层有测试）。
- XMP 同步冲突确认按钮的端到端 UI 点击未截图验证；`xmpScanConflicts`/`RatingStore` 纯函数有单测，Sheet 初始态截图已确认。读回后筛选刷新、写入覆盖冲突路径未做 UI 自动点击测试。
- `FaceElementPositions`/`FacePositions` fallback 未用带面部框的 Fuji 样片验证；非 Sony 竖拍对焦点方向未验证（下载的 Canon/Nikon/Fuji/Panasonic 样片均 Horizontal）。
- Nikon `AFPointsUsed` 网格：未实现/未验证。
- 真实用户库的批量移动/撤销/Trash 权限（外接盘 Trash 结果 URL 可能为 nil）未在 <external>/G2 上实际撤销；不可访问时按代码返回明确提示。
- 快速连续星级/旗标按键时的 XMP 异步写无合并队列（最终写入顺序通常为最后一次；极端退出竞态可能未落盘）。

---

## 8. 回归风险

1. **Apple RAW 首帧行为**：非 Bayer 从原先直接 await GPU 分支改为 preview-first + 后台 settle；已用 RAF/DNG 截图/log 验证，但不同 macOS/CIRAWFilter 版本下内嵌预览尺寸、setttle 260ms 与缓存命中时机可能不同；AppleRender 本身仍在 `applyFitGPUTexture` 中更新 `currentGPUFitImage`，若用户在此之前缩放，`ensureFullRawForCurrent` 可能在 `isRawApplied=false` 时不触发，等最终 settle 后 `applyFitGPUTexture` 会 `ensureFullRawForCurrent()` 捕获；测试了初始 fit 的 RAF/DNG，未逐帧验证缩放竞态。
2. **筛选状态恢复**：`openFolderInternal(restoreFilter:)` 在 XMP 加载完成后 `rebuildFilteredFiles`；快速切换目录时 generation guard 丢弃旧任务；理论正确但未做“带筛选重命名当前图/文件夹 + 视图刷新”自动化 UI 测试；如果 XMP 读盘失败或缺失，恢复的 ≥N★ 筛选可能暂时/最终为空（符合元数据）。
3. **Undo 与 Trash**：撤销重命名/移动使用目标存在性检查；若有其他程序在撤销前占用了原路径会跳过并提示；Trash URL 在跨卷/废纸篓关闭/权限受限时可能 nil → 无法恢复并提示；不会覆盖现有文件。
4. **文件管理独立目录 + 主状态**：在 `workingFolder != state.folderURL` 时调用 `state.createManagedFolder/rename/trash` 会走它们的目录树 invalidation 和状态更新（仅匹配 state 当前 allFiles 的路径才清理）；代码对路径做了匹配，但 UI 自动化未覆盖跨目录操作组合。
5. **XMP 字段兼容**：`xmpDM:pick` 非所有软件通用；`xmp:Label` 颜色名也可能被其他软件映射；保留未知字段基于字符串 patch，遇到复杂 nested RDF/特殊命名空间/自闭合 Description（已有测试）以外的非常规 XML 可能返回失败（明确报错不静默覆盖）。LR/C1 数据库/catalog 不读取同名 sidecar 的自动同步未实现。
6. **AppState 仍然很大**：本轮抽出纯逻辑/文件 I/O/部分 UI，但 AppState 仍有 ~2.4k 行状态逻辑；未来添加功能应继续用 extension/子 store，避免一次性重写引入回归。
7. **Bundle 大小**：内置 ExifTool 使 .app 从 ~6MB 增加到 ~26MB；依赖 macOS 自带 `/usr/bin/perl`；系统 ExifTool 路径回退保留；若未来去 Perl 需纯 Swift 解析或自带解释器。

---

## 9. P2 与后续路线

### 已完成/部分

- `scripts/ci_regression.sh`（本地 CI：test/build/selftests，缺失样片跳过并记录）
- `scripts/build_universal.sh`（模板说明，故意不产出；见 `docs/分发工程化.md`）
- `docs/分发工程化.md`（Bundle ID 迁移、TCC、ExifTool/Perl、LibRaw 链接、Developer ID/公证/沙盒检查单；未执行真实签名/公证）
- Package/CLibRaw 旧注释清理、README/NOTES/开发说明更新

### 未完成（明确遗留）

- **P2-1**：缓存/配置可移植（配置导出导入、便携模式、万级文件夹性能基准脚本）未做；当前缓存仅内存、退出即清。
- **P2-2**：Universal Binary 未构建（`Package.swift` 硬编码 arm64 Homebrew LibRaw）；无 Developer ID 签名、公证、App Sandbox。
- **P2-3**：未接 CI 服务/自动截图对比；`FRAMEPICK_*` 只新增 `FRAMEPICK_TIMING`/`FRAMEPICK_FOCUS_NO_SYSTEM` 个别别名，未覆盖全部 `YUZE_*`。
- **Nikon AFPointsUsed 网格映射**、非 Sony 竖拍对焦点校准、Fuji 面部框样片验证、Apple RAW 直渲、纯 Swift MakerNote 解析（去 Perl）为后续优先。

### 建议下一步

1. 下载/收集 Nikon `AFPointsUsed`（自动区域/3D 追踪）与 Fuji 带 FaceElementPositions 的竖拍样片，补全 P0-2/P1-6；用 `FocusService` 单测覆盖 grid/face 分支。
2. 继续拆 `AppState`：抽出 `FolderStore`、`MarksStore`、`TransferCoordinator`、`XMPCoordinator`，让 @Published 状态进入可测试的子 store；为筛选恢复/Undo/文件管理 UI 加 XCTest/UI 回归。
3. 用 `CIRenderDestination` 替代 RGBA readback（换纹理格式/usage/命令队列重新验证）或把 Apple RAW 渲染移动到专用后台 `MTLCommandQueue`，减少 DNG 最终 6s 的视觉等待。
4. XMP 写队列合并/错误 toast；更多软件字段映射（`xmpDM:colorLabel`、C1 `crs:`?）与冲突后台监测；配置导出/便携缓存。
5. 分发工程化：x86_64 LibRaw（XCFramework/静态库）、Universal 构建、Developer ID 公证、沙盒权限回归；CI 自动 screenshots。

---

## 10. 构建、运行与版本

### 10.1 构建/测试

```bash
cd mac-bird-cull
swift build -c release
swift test
./scripts/build_app.sh
open build/FramePick.app --args "/Volumes/<external>/<user-folder>"
```

- 图标重建：`python3 scripts/make_icon.py`（依赖 Pillow/numpy/iconutil；使用 DSH bundled python）。
- 每次发布：bump `Resources/Info.plist` 版本号 + `ContentView` 版本文案 → build/build_app → 回归 test/selftest/关键截图 → 备份 `_backup/v<旧版本>/` → 追加 `NOTES.md`/更新本文档。

### 10.2 版本里程碑（摘要）

| 版本 | 变化 |
|---|---|
| v0.24–0.29 | GPU RAW/直显/对比；批量复制移动；`⌘A`、右键、9 张对比上限；多品牌 RAW、Apple RAW fallback、大文件夹缩略图/目录树修复 |
| v0.30–0.31 | 竖拍 RAW 翻转、改名 FramePick/帧择、Logo、缩略图方向/画格 |
| v0.32 | 应用内文件管理 + 文件夹选择器；竖拍同高窄画格 |
| v0.33–0.34.1 | 对焦点回显（Sony/OM/Canon/Nikon/Fuji/Panasonic），raw.pixls.us 样片校准 Fuji FocusPixel |
| **v0.35.0** | 非 Bayer 预览先行/epoch；内置 ExifTool+gate+Fuji face；旗标/颜色/组合筛选/快捷键/Undo；文件管理独立目录/拖拽/进度取消/筛选保留/⌘O 应用内；自动对比 6 张+mtime 连拍分组；XMP 同步助手；色彩可信 UI；纯逻辑模块+XCTest 12；CI/分发模板；版本 51 |

---

## 11. 结论

- **本轮交付可构建、可测试、可回归**：`swift test` 12/12 通过、`swift build -c release` 通过、`build_app.sh` 通过；核心 selftest（文件管理、复制、筛选、标记、Undo、对焦点六品牌）均通过；Bayer 性能未回归。
- **P0/P1 主要目标达到**：非 Bayer 首帧占位 <300ms（RAF 80ms、DNG 140ms）、后台最终替换；对焦点内置引擎不依赖系统安装；标记与 Undo 可信；文件管理与 XMP 同步有安全确认；测试和模块化有实质进展。
- **未完成项已明确列出**（Nikon grid、直接 Metal 直渲保留回退、非 Sony 竖拍/ Fuji face 未实机、P2 可移植/分发/CI 仅部分）；没有把未验证项写成已完成。


---

## 12. v0.36.0 续作补记（2026-12-20 23:xx）

> 本节记录 v0.35.0 之后完成的 P0 续作与 P1 收尾，覆盖前文相应「未完成/后续」项。前文历史数据保留作对照；冲突处以本节为准。

### 12.1 Apple RAW 直渲实验矩阵与调度结论

- 独立脚本 `scripts/experiments/apple_raw_render_matrix.swift`（RAF DSCF0119 缩至 512px）覆盖：
  - CIContext：`mtlDevice`、`mtlCommandQueue+sRGB working/output`；
  - 纹理格式：`rgba8Unorm` / `bgra8Unorm` / `rgba16Float`；
  - storage：`shared` / `private`；usage：`shaderRead+renderTarget`（此前还试过加 `shaderWrite`，同失败）；
  - API：`startTask(toRender:from:to:at:)` 与 `render(to:mtlTexture,commandBuffer:,bounds:,colorSpace:)`。
- 结果（`docs/artifacts/ciraw_matrix_v036.log`，12 行）：**12/12 `startTask=ERR(2)`**（CIContextStartTask / destination nil）；所有 shared 纹理 `startTaskPixels=0/175104`、`renderPixels=0/175104`；private 无法 getBytes，但 startTask 同样 ERR(2)。结论：当前 macOS/M5 环境下两种 API 都不可用，继续保留 `CIContext.render(toBitmap:)` → `MTLTexture.replace` 回退。
- 运行时调度实验：尝试 CIContext(mtlCommandQueue + sRGB) 与 GCD 串行 renderQueue；RAF 最终约 1129ms（对照 mtlDevice 约 1084ms）无明显收益；由于 `/Volumes/<external>` 在本轮中途卸载，DNG 无法验证这些变体，最终回退到 v0.35 验证过的 `mtlDevice` CIContext + DecodeService detached 调度（代码中保留说明注释）。
- **DNG 样片不可用记录**：v0.36 开始不久外接盘 G2 卸载，`/tmp/yuze_dng/DSC07260-Pano.dng` 成为断链；`CIRAWFilter(imageURL:)` 对缺失文件仍返回非 nil，但 `outputImage.extent = (0,0,0,0)`。因此 v0.36 的 DNG 最终 timing 无法重测；v0.35 记录仍为 placeholder 140ms / final ~6148ms（待 G2 重新挂载后复测）。这同时暴露并修复了一个健壮性问题：`AppleRawRenderer.supports` 现在要求 `FileManager.fileExists` 且 `outputImage.extent.width/height > 0`，并且 false 结果不缓存（重新挂载后即可恢复）；`renderTexture` 本来已有 fullW/fullH>0 检查。
- **缓存命中优化**：移除了在 useFastFit 中 await `hasCachedFitTexture` 的同步探测（v0.36 实验发现此调用会拖住 DNG 的 settle 调度；DNG 断链期间看似「卡死」的另一个原因是样本缺失）；改为非 Bayer 占位耗时 <40ms（缓存命中或极小内嵌缩略图）时 settle 延迟 20ms，其余保持 260ms。`DecodeService.gpuRawTexture` 缓存命中时打印 `TIMING gpuCacheHit`。
- `YUZE_AUTOTEST_REVISIT=1`（`/tmp/yuze_fuji_pair` 两个 RAF 软链）实测：首次 a placeholder 65–66ms → final 891–901ms（appleRender 494ms）；b placeholder 28–30ms → final 538–847ms；回到 a：placeholder 29ms、`gpuCacheHit`、`apple final elapsed=75ms`（另一轮 72ms），`SELFTEST revisit rawApplied=true status=7728×5152 · RAW 色彩 · Apple RAW` → **缓存命中 <100ms 达成**。RAF 首帧最终（2026-12-20 23:14 运行）placeholder 51–78ms、final 922–1084ms（appleRender 502–673ms），比 v0.35 的 1121–1932ms 快或持平；DNG 未复测。
- Bayer Sony（v0.35 23:14 前记录 207ms / GPU 183ms）、OM 334ms 未改代码；本轮未重测因外接卷卸载。Sony DSC00159 等历史数据保留。

### 12.2 XMP 写队列合并

- 新增 `Sources/FramePick/XMPWriteCoordinator.swift`（actor）：每个 path 250ms debounce，新 enqueue 取消旧 pending task 并覆盖最新 `PhotoMarks`；实际写串行；失败写 stderr + `NotificationCenter .xmpWriteFailed`；`AppState.init` 观察并 toast `XMP 写入失败：…（照片文件未被修改）`；`prepareToQuit()` 调 `flushSync()`；`maybeRunSelfTest` 结束前也 flushSync。
- `AppState.persistMarks` 改为 `Task { await XMPWriteCoordinator.shared.enqueue(url:marks:) }`；RatingStore 字段级 patch/未知字段保留/旧 rating 元素属性兼容未改。
- 注意：`XMPWriteCoordinator.flush()` 的失败计数实现为「本次最后 lastErrors 是否非 nil」，若同一 path 之前已失败且本次仍失败会计入 failed；测试覆盖单次失败。失败通知在后台线程同步 post，AppState observer 用 queue .main + Task @MainActor。
- 单测新增：三次连续 enqueue（debounce 5s）+ flush → `pendingCount=1`、`writeCount=1`、写到磁盘最终值 `rating=3 flag=reject color=green`、未知 `crs:Exposure2012` 保留；损坏 XML（无 rdf:Description）写入失败、原 sidecar 内容不变、coordinator `failed=1` 并记录 error。`SELFTEST marks` 通过且 sidecar 含 `xmp:Rating=5 / xmp:Label=Red / xmpDM:pick=1`。

### 12.3 Nikon AFPointsUsed 网格 + Fuji 面框

- `FocusService.nikonGridGeometry(points:model:)`：解析 ExifTool 打印的 AF 点名（如 `E5` / `G12,H14`），按机身网格：Z8/Z9 27×15（中心 H14）；Z6III/Zf/Z5II 23×13（中心 G12）；Z50II 21×11（中心 F11）；Z6/Z7/Z30/Z50/Zfc（及 D780）9×9（中心 E5）；D6 15×9；旧 39/51 点近似 11×5；未知机型返回 nil（不画错点）。点为半格中心 `(col-0.5)/cols, (row-0.5)/rows`，多焦点取包围框；返回 RawFocus 后照常经 `transform(raw, flip)`（3/5/6 旋转）与画布几何。
- 当前 `readRawFocus`：Nikon 有 AFAreaX/YPosition 时优先真实坐标；没有 X/Y 但有 `AFPointsUsed` 时走上述近似网格（areaMode 追加 `· grid approx`）；`(none)`/未知机型/无样片不显示。
- **未实机验证**：本机现有 NEF 样片（CZP_0299）走真实 X/Y 单点；没有 AFPointsUsed（自动区域/3D tracking）实拍样本，网格尺寸/覆盖范围是近似，必须在真实 NEF 上校准后才能宣称完成。单测覆盖中心/角点/多焦点/Z8/Zf/未知机型/illegal + flip 5 旋转。
- `FocusService.fujiGeometry(px:py:width:height:rects:)`：矩形数组 [left,top,right,bottom,…]（按 4 个一组），忽略空/非法，取包含 FocusPixel（±2px 容差）的最小面积矩形，输出中心仍为 FocusPixel、宽高为矩形尺寸；无包含矩形返回 nil 后回退默认框。读取 `FaceElementPositions` + `FacePositions` 拼接传入。单测用合成 face 200×200 + eye 50×50 验证选 eye、中心不变、外部点/空数组返回 nil；**真实带 FAC 框的 RAF 样本仍缺，待实机验证**。
- 非 Sony 竖拍：下载的 Canon/Nikon/Fuji/Panasonic 样片仍全为横向；flip 变换与 Sony 共用且单测覆盖，但未用非 Sony 竖拍样片实机校准，列为待验证。
- 内置 ExifTool 最终跑样片：本地 Canon R10/Nikon Z6II/Fuji X-T50/Panasonic LX100 4 品牌 `focus` 通过（与 v0.35 相同坐标）；Sony/OM 的文件夹是外接卷软链（<external>/G2 已卸载）→ 本轮返回 `focus none`（不是回归，无法读取）；v0.35 `YUZE_FOCUS_NO_SYSTEM=1` 六品牌日志仍保留，待挂载后复测。

### 12.4 配置导出/导入 + 缓存可迁移 + 万级扫描脚本

- 新 `Sources/FramePick/AppConfig.swift`：`ExifToolStrategy`（bundledFirst 默认 / systemFirst / bundledOnly）、`CacheMode`（memoryOnly 默认 / global / project）、`AppConfig`（schemaVersion 1、defaultRatingFilter、defaultFlagFilter、defaultColorFilter、cacheMode、cacheDirectory、exifToolStrategy、windowWidth/Height）；`normalized()` clamp（rating 0–5、窗口 720–5000×460–4000、enum fallback）；`AppConfigStore.shared` 线程安全，配置存 `~/Library/Application Support/local.yuze.culler/FramePick/config.json`，导入 `decodeForImport` 校验 schemaVersion==1 + enum 解码失败即拒绝；不包含任何评分/旗标/颜色数据。
- 应用：`AppConfigStore` 默认/导入配置的默认筛选在 `openFolderInternal`（无 restoreFilter 时）用于 rating/flag/color；`exifToolStrategy` 在 `FocusService.resolveInvocation` 选择顺序（环境变量 NO_SYSTEM 优先级保留）；`FramePickApp.defaultSize` 读 config 窗口尺寸（新窗口/下次启动生效）；导入后 `CacheLocation.configure(config:projectFolder:)` 立即生效；`AppState.init` 设为无项目目录（memory/global）。
- `CacheLocation`：`resolveRoot` 纯函数：memoryOnly→nil；global→自定义 cacheDirectory（~ 展开）或 `~/Library/Caches/local.yuze.culler/FramePick`；project→`folder/.framepick-cache`（需要 folder，只有显式 project 模式才写照片目录）；`configure` 创建目录；`clearDiskCache()` 删除并重建。`ThumbnailDiskCache`：SHA256(`path|mtime|size|maxPixel`) → `<root>/thumbnails/<hash>.png`，ImageIO 读写；`ThumbnailService.thumbnail` 先内存再磁盘再解码，成功后异步写盘；移动硬盘/换机器因 path/mtime 键不同自动 miss 重建；默认内存模式完全不写盘。
- UI：`FramePickApp` 新 `CommandMenu("配置")`：导出配置…（NSSavePanel）/导入配置…（NSOpenPanel）/清空磁盘缩略图缓存/在 Finder 中显示配置目录；`AppState+Config.swift` 实现 exportConfig(to:)/importConfig(from:)/chooseExportConfig()/chooseImportConfig()/clearThumbnailDiskCache()。
- 验证：`YUZE_AUTOTEST_IMPORT_CONFIG=/tmp/yuze_config.json` → `SELFTEST config import=ok rating=4 flag=pick color=label(green) cacheMode=global cacheRoot=/tmp/yuze_cfg_cache exif=bundledOnly`，并确认 `/tmp/yuze_cfg_cache` 创建；hook 结束恢复默认配置/内存缓存避免污染用户偏好。单测覆盖 JSON roundtrip、异常 schema/JSON 拒绝、normalize、CacheLocation 三种模式 root（memory nil、global custom、project `.framepick-cache`）。真实 UI 菜单选择文件点击、磁盘缩略图实际读写的完整端到端未单独自动化（代码路径/纯函数测试过）。
- `scripts/perf_10k_scan.sh` + `YUZE_AUTOTEST_SCAN_BENCH=1`：生成/复用 10,000 空 `.JPG` + 20 子目录，只测 `FolderScanner.scan`（不解码），结果 `SELFTEST scanbench files=10000 folders=20 ms=122.7`；脚本默认清理临时目录，`KEEP=1` 保留、`REGENERATE=1` 重建。未测 10k 实际解码/缩略图吞吐（需求允许不要求 RAW 全量解码）。

### 12.5 UI 自动化/截图回归与 AppState 拆分

- 新增 `scripts/ui_regression.sh`：环境变量（`YUZE_SHOW_FILE_MANAGER=1` / `YUZE_SHOW_FOLDER_PICKER=1` / `YUZE_SHOW_XMP_SYNC=1` / `YUZE_START_COMPARE=1`）启动应用 → `scripts/window_id.swift` 取窗口号 → `screencapture -l`；输出默认 `/tmp/framepick-ui`；与 `docs/ui-baseline/*.png`（800px 宽基线，来自 v0.35 截图：filemanager/folderpicker/xmpsync/compare6）比较平均绝对 RGB 差，阈值 `FRAMEPICK_UI_DIFF_THRESHOLD` 默认 18；本轮全部 **PASS**：compare6 0.01、filemanager 0.02、folderpicker 0.35、xmpsync 0.01。`ci_regression.sh` 末尾调用 UI 回归（非阻塞，diff 仅报告，不会破坏 unit/build CI）。基线需在受控桌面/固定窗口下更新；忽略时间/鼠标高亮等造成的轻微差异。
- 新增 selftest：
  - `YUZE_AUTOTEST_CANCEL_TRANSFER=1`：`SELFTEST cancel progressCleared=true taskCleared=true copiedBeforeCancel=0/2 notice=已取消：复制完成 0 项 → …`（取消后进度/任务清理；立即取消可能 0 项已复制，符合协作取消）。
  - `YUZE_AUTOTEST_REVISIT=1`：Apple 缓存命中见 §12.1。
  - `YUZE_AUTOTEST_IMPORT_CONFIG`、`YUZE_AUTOTEST_SCAN_BENCH` 见 §12.4。
  - 保留 `YUZE_AUTOTEST_FILEMANAGER`、`TRANSFER`、`FILTER`、`MARKS`、`UNDO`、`FOCUS`。
- `AppState+Config.swift`（配置/缓存动作）与 `AppState+Marks.swift`（togglePick/Reject/clearFlag/toggleColorLabel/handleMarkKey/setFlagFilter/setColorFilter/clearAllFilters 移出）为渐进拆分；`XMPWriteCoordinator` 独立 actor；`FileOps/FolderScanner/SelectionRules/CompareLayout/BurstGrouper` 维持。`AppState.swift` 仍约 2400 行（核心状态+selftest hooks），**未完成**完整子 store（MarksStore/TransferCoordinator/XMPCoordinator 类层面的状态所有权迁移），仅等价 extension/actor 拆分；`ContentView.swift` 约 1162 行 + TopBar extension。
- 仍未自动化 UI 实际点击：内部拖拽行到文件夹、取消按钮、Undo 按钮、XMP 冲突确认按钮、⌘O 面板内导航（已有截图/状态路径/底层 selftest；不声称完整 XCUITest 覆盖）。`docs/ui-baseline` 是外观截图回归，不是功能点击测试。
- 筛选空提示：`rebuildFilteredFiles` 当 active filter 无匹配且有 `knownSidecars` 缺失时输出多行说明（缺少数 N、可能未评分/未复制 sidecar、建议清除筛选或 XMP 同步助手，不会凭空生成评分）；ContentView 空结果状态显示并加「清除全部筛选」按钮；`knownSidecars` 来自 `loadRatings` 实际读到的 sidecar keys，`persistMarks` 会登记新写路径。连拍组菜单标题 `连拍组（N 张，按修改时间相邻）` 明确依据。

### 12.6 v0.36.0 验证汇总与剩余

- 构建：`swift build -c release` 通过；`./scripts/build_app.sh` 通过；版本 `0.36.0 (52)`，Bundle ID 仍 `local.yuze.culler`，app 约 26MB。
- 测试：`swift test` **17 tests, 0 failures**（新增：XMP coordinator coalescing、XMP 写失败不破坏原文件、Nikon 网格中心/角/多焦/Z8/Zf/未知/旋转、Fuji face 最小框几何、config normalize/decode/cache roots）。
- selftests：marks/undo/cancel/config/filemanager/filter 通过；内置 ExifTool 本地 4 品牌通过；Sony/OM 外接卷卸载导致本轮 none（待重挂复测）；10k scan 122.7ms；UI 4 项 PASS。
- 性能：RAF placeholder 51–78ms（<300ms），final 922–1084ms（<1s 本轮；v0.35 1121–1932ms）；Apple cache hit `gpuCacheHit`→`apple final 72–75ms`（<100ms）；DNG v0.36 未测（G2 卸载；v0.35 140ms/6148ms）；Bayer 代码未改（Sony 历史 207ms/OM 334ms 本轮无法重测外接卷）。
- **v0.36 未完成/待验证**：
  1. DNG 最终/占位本轮复测（样片所在 G2 卸载）——代码未删，待重新挂载；Apple 直渲/专用队列在 DNG 上未验证（RAF 专用队列对照无收益）。
  2. Nikon AFPointsUsed 网格实拍样本校准、Fuji FaceElementPositions 实拍样本、非 Sony 竖拍对焦点样片校准。
  3. 完整子 store（MarksStore/TransferCoordinator/XMPCoordinator 状态所有权迁移）未做；AppState 仍约 2.4k 行。
  4. UI 实际拖拽/取消/Undo/冲突确认/⌘O 面板导航的点击自动化未做，仅截图基线+底层 selftest。
  5. 配置文件选择面板/配置菜单点击端到端未自动化；磁盘缩略图真实读写未单独基准；10k 仅扫描。
  6. P2 分发仍仅模板/检查单；纯 Swift MakerNote、去 Perl、CI 服务、FRAMEPICK_* 全量别名未做。
- 文档：README 顶部加 v0.36.0；NOTES.md 追加 v0.36.0；本文档更新版本/追加本节；备份 `_backup/v0.35.0/`。



## v0.36.0 补记：23:24 外接盘重新挂载后的复测（覆盖前文“待挂载”项）**：<external> 与 <external>已挂载（G2 卷名/路径变为 `/Volumes/<external>`）。用挂载盘上的替代样片实测：
- Sony `DSC00159.ARW` focus：`center=0.497,0.396 size=0.016,0.023 area=Animal Eye Tracking mode=AF-C` ✅
- OM System `om1mark2/<user-folder>/P1050830.ORF`（OM-1MarkII；AFFocusArea `279 267 16 18`）：`center=0.448,0.575 size=0.025,0.037 area=AF Area mode=MF; C-AF, MF, Imager AF` ✅（原 P4290018 不在新卷路径）
- 线性全景 DNG 替代样片 `<user-folder>/DSC08640-Pano.dng`（13493×4143，非 Bayer）：`placeholder 146ms`（<300ms）、`appleRender 4482ms`、`apple final 4970ms`，截图 `/tmp/v036_dng_final.png` 状态 `13493 × 4143 · RAW 色彩 · Apple RAW`，直方图/高亮暗部提示/裁切正常。该文件与 v0.35 的 `DSC07260-Pano.dng`（10399×6743，6148ms）不同，不能直接当同文件 before/after，但同类线性全景 DNG 最终 <6.1s、占位 146ms 达标。
- 六品牌内置 ExifTool 横拍 focus 均有实拍证据；Nikon AFPointsUsed 网格、Fuji 面框、非 Sony 竖拍仍是合成单测/代码级待实机。


---

## 13. v0.37.0 收尾迭代（性能归因 / 实机复测 / 动作级 UI 回归 / MarksStore）

### 13.1 DNG 与 RAF 同文件性能归因

固定样片路径（复制到本机，避免外接卷挂载影响）：`/tmp/framepick_fixtures/RAF/DSCF0119.RAF`（SHA256 2353162430a3d4e47ed4adf3e220f2ccdb1ef364a10528bb492432090d448894，45MB，7728×5155 native）与 `/tmp/framepick_fixtures/DNG/DSC08640-Pano.dng`（SHA256 f34da92afb1c7873ee9ad586648f62d972ce72c081265a2fd8873ea3b215b5c0，29MB，13493×4144 native）。

| 同文件 A/B | RAF v0.36 baseline（无 scaleFactor） | RAF v0.37（scaleFactor） | DNG v0.36 baseline | DNG v0.37（scaleFactor） |
|---|---:|---:|---:|---:|
| placeholder | 51–78ms | 51–67ms | 146ms | 110–146ms |
| appleRender | 502–673ms | **293–361ms** | 4482ms | 4400–4447ms |
| final | 922–1084ms | **721–774ms** | 4970ms | 4855–4981ms |
| Apple cache hit final | 72–75ms | **70–77ms** | — | — |
| 结论 | — | 约 -30~36% | — | 基本持平，未回归 |

实现：`AppleRawRenderer.renderTexture` 在 `outputImage` 前用 `filter.nativeSize` 求 `requestedScale = min(1, maxPixel/maxNative)` 并设 `filter.scaleFactor`；`outputImage` extent 若已按比例缩小则 `fullW/H = extent/scale`（nativeSize 尺寸，RAF 7728×5155 / DNG 13493×4144；比旧 extent 尺寸多 1–3px，属 nativeSize 取整，显示几何一致），若滤镜忽略 scaleFactor 则仍走原 CI transform 回退。仅对 fit/zoom（maxPixel 非 nil）缩放；full 不缩放。未启用 `isDraftModeEnabled`。

独立矩阵（`scripts/experiments/ciraw_scale_ab.swift`，`docs/artifacts/ciraw_ab_v037.log`，512px? 实际 2048 max）：
- RAF：baseline setup238+render888=1126ms；draft 33+702=735ms；scale 42+270=312ms；draft+scale 31+247=278ms。
- DNG：baseline 35+4471=4506ms；draft 27+4400=4427ms；scale 28+4424=4452ms；draft+scale 33+4377=4410ms。
- 结论：scaleFactor 是 RAF 主收益；DNG 无论 draft/scale 都 ~4.4s，Apple 仍解码整幅线性 DNG。
- 路径 A（更大内嵌预览/代理）：DNG 内嵌预览只有 **256×58**（raw-identify：Thumb size 256×58 vs Full 13493×4143）；v0.29 已测 ImageIO RAW fit 约 6s，无法更快提供高分辨率代理；沿用 256×58 快速占位 110–146ms，后台替换。
- 路径 C（LibRaw CPU half/full）：`scripts/experiments/libraw_dng_bench.c` 对同 DNG `libraw_unpack` 返回 rc=-2 Unsupported file format or not RAW file（half=0 3ms、half=1 28ms）→ 该线性全景 DNG 不能走 LibRaw CPU，路径 C 不可行。
- CIRenderDestination 12/12 失败矩阵不再重复；保留 RGBA8 回退。v0.36 文档中「专用队列令 DNG 卡死」的结论已更正：实际是 G2 卸载造成 DNG 缺失；RAF 专用队列对照 1129ms vs 1084ms 无收益，仍保留 mtlDevice CIContext + DecodeService detached 调度（`AppleRawRenderer` 注释已更正）。
- `ci_regression.sh` 末尾调用 `scripts/perf_nonbayer.sh`（固定 `/tmp/framepick_fixtures` 样片；缺失跳过）；软阈值 placeholder<300ms、RAF final<1200ms、DNG final<6500ms、cache hit<100ms。最终一次：RAF placeholder 54ms / final 727ms；DNG placeholder 116ms / final 4981ms；cache hit 77ms；`perf soft warnings: 0`。

### 13.2 对焦点实机复测 / 近似标识

- 挂载后六品牌实拍横采样片重新跑内置 ExifTool（`YUZE_FOCUS_NO_SYSTEM=1`）全部通过：Sony DSC00159 `.497,.396`（Animal Eye Tracking AF-C）；Canon R10 `.422,.492`（AF Point Expansion 4 point）；Nikon Z6II `.500,.500`（Single-point AF-S）；Fuji X-T50 `.430,.709`（Zone）；Panasonic LX100 `.490,.510`（Pinpoint）；OM `P1050830.ORF`（OM-1MarkII，AFFocusArea 279 267 16 18）`.448,.575`（AF Area）。详细日志见 `/tmp/framepick_ci_v037.log`。
- 补充下载样片（raw.pixls.us CC0）：`CZP_0300.NEF` / `CZP_0301.NEF`（Nikon Z6II）均为 `AFAreaMode Single`、`AFCoordinatesAvailable Yes`、真实 X/Y=3024/2012（无 AFPointsUsed）；`DSCF0120.RAF`（Fuji X-T50）Zone、FocusPixel 1591 2086、无 FaceElementPositions/FacePositions；均为 Horizontal。查挂载盘 <external>/<external> maxdepth 4 无 NEF/RAF 用户文件。**Nikon AFPointsUsed、Fuji 面框、非 Sony 竖拍样本仍缺 → 待实机校准，不声称通过**。
- UI 标识：`FocusPoint.areaMode` 含 `grid approx` 时，对焦框上方显示 `近似网格 · 未实拍校准` 琥珀胶囊；底栏按钮 `焦点≈`；help 说明按 `AFPointsUsed` 点名/机型网格估算、尚未实拍校准。默认仍显示但明确标注；单测覆盖网格中心/角点/多焦/Z8/Zf/未知机型/flip。
- `FocusService.transform` 等未改；六品牌横拍 selftest 不回归。

### 13.3 UI 动作级回归与限制

- `scripts/ui_click_regression.sh`：用 selftest hooks 执行与按钮绑定的 **AppState/FileManager 动作**（marks、undo、cancel transfer、xmpConflict、filemanager），并将 ⌘O 同一动作 `requestSourceFolderPicker()` 注入（`YUZE_AUTOTEST_PICKER_REQUEST=1`），验证 ContentView 弹出应用内 `FolderPickerView(opening:true)`；`pickerRequest serial=1`，截图 `/tmp/framepick-ui-click/picker-open.png` 已确认显示「打开文件夹 / 选择要查看的照片文件夹 / 打开这个文件夹」与位置列表。
- 关键结果：`SELFTEST xmpConflict scan1=1 readBack=2 marksOK=true afterReadConflicts=0 scan2=1 written=2 failed=0 writeMarksOK=true afterWriteConflicts=0`（冲突检测 → 读回确认 → 再冲突 → 以应用为准写入确认 → 冲突清零）；`undo`、`cancel`、`marks`、`filemanager` 与 §12 一致。
- **真实鼠标/AppleScript 点击未自动化**：尝试 `osascript` System Events 报 `osascript 不允许辅助访问 (-1728)`；未获得辅助功能授权，未使用 CUA 绕过。`drag&drop`（文件管理行拖到文件夹行 → 复制/移动确认）、进度取消按钮、Undo 按钮、XMP 冲突确认按钮的物理点击无自动化结果；外观截图回归 4 项 PASS 与上述动作级 selftest 共同覆盖，但不能宣称完整 XCUITest。
- 可重复人工点击清单（约 2 分钟）：
  1. 打开 `/tmp/yuze_fm`（或实际文件夹）→ 顶栏文件管理 → 勾选一张照片并拖到文件夹行 → 确认弹出「复制到这里 / 移动到… / 取消」；分别点复制与移动到（再确认）观察 toast/列表。
  2. 在文件管理选中 2 项 → 复制到… 开始批量复制 → 底部出现进度条时立即点取消 → 预期 toast「已取消：复制完成 N 项…」、进度条消失。
  3. 选中一项 → 重命名/移动/废纸篓 → 点工具条「撤销」或 ⌘Z → 预期恢复且提示撤销数量；确认原路径占用或废纸篓清空时出现明确无法恢复提示。
  4. 打开含冲突 sidecar 的文件夹 → 照片菜单 → XMP 同步助手 → 扫描出现冲突 → 点「从 XMP 读回」先出现确认条 → 点「确认从 XMP 回读」→ 冲突数归零；再制造冲突点写入并确认以应用为准。
  5. 按 ⌘O（或点击顶栏文件夹）→ 应用内选择器 → 进入子文件夹 → 点「打开这个文件夹」→ 主窗口切换目录。
  - 截图/日志保存到 `/tmp/framepick-ui-click/`；UI 外观基线仍为 `docs/ui-baseline/`。

### 13.4 MarksStore 真实状态迁移

- 新 `Sources/FramePick/MarksStore.swift`（@MainActor final class MarksStore: ObservableObject）：拥有 `@Published ratings: [String:Int]`、`@Published flags: [String:PhotoFlag]`、`@Published colors: [String:ColorLabel]`、`knownSidecars: Set<String>`；方法 `marks(for:)`、`reset()`、`applyLoaded(_:)`（只填缺失，记录真实 sidecar keys）、`markSidecarKnown`、`renamePath(from:to:)`、`remove(paths:)`。
- `AppState` 移除这三个 @Published 字典和 knownSidecars 存储，改为持有 `let marksStore = MarksStore()` + computed get/set 转发（保持 `state.ratings[path]` 等调用方 API 不变）；`init` 用 Combine `marksStore.objectWillChange → AppState.objectWillChange`；`loadRatings` 调 `applyLoaded`；`persistMarks` 调 `markSidecarKnown` + `marks(for:)`；文件重命名调 `renamePath`。
- 测试：`testMarksStoreOwnershipLoadedRenameRemove`（加载只填缺失、内存修改优先、rename 迁移、remove、reset、knownSidecars）通过；现有 marks/筛选/传输/文件管理 selftests 全部通过。
- **行数说明**：`AppState.swift` 仍 2444 行（v0.36 约 2400；本轮新增 selftest hooks 抵消了移出字典的减少），但状态所有权已真实迁入 MarksStore，职责更清晰；TransferCoordinator/XMPCoordinator 状态所有权迁移未做。

### 13.5 XMP coordinator 小修与测试

- `performWrite` 改为 `@discardableResult -> Bool`；`flush` 按本次每个 pending path 的写入结果计数 `written/failed`，不再参考/累加历史 `lastErrors`。新增 `testXMPFlushCountsOnlyCurrentFailureAndRecovers`：先损坏 sidecar → first flush (0,1)；修复后再次 enqueue/flush → (1,0)，lastErrors 清除，最终 marks 正确。原有 coalescing/unknown-preserve/失败不破坏原文件测试仍通过；XCTest 共 **19** 项。

### 13.6 v0.37.0 验证与遗留

- 版本 `0.37.0 (53)`；Info.plist / 底栏 `v0.37` / README / NOTES / 本文头部与 §13 已同步；备份 `_backup/v0.36.0/`（注意备份是本轮修改前文档）。
- 测试命令：`swift build -c release`、`swift test`（19 passed）、`./scripts/build_app.sh`、`./scripts/ci_regression.sh`（rc=0，含 UI 外观回归、ui_click_regression、perf_nonbayer）。
- 遗留：Nikon AFPointsUsed/Fuji 面框/非 Sony 竖拍仍缺实机样本（网格 UI 已标近似，默认显示但注明未校准）；物理鼠标点击/拖拽回归受可访问性权限限制未做；AppState 行数未降且 TransferCoordinator/XMPCoordinator 完整 store 未迁；DNG 最终仍 ~4.9s（scaleFactor 无显著收益，大代理/ LibRaw CPU 路径不可行；CIRender 回退保留）；P2 去 Perl/Universal/公证/沙盒/CI 服务/FRAMEPICK_* 全量别名未做；10k 脚本仅扫描。


---

## 14. v0.38.0 收尾：TransferCoordinator 真迁移 / 文档统一 / full RAW 计时 / 近似网格提示

### 14.1 TransferCoordinator 真实状态迁移（P0）

- 新 `Sources/FramePick/TransferCoordinator.swift`（@MainActor final class TransferCoordinator: ObservableObject）拥有：
  - `@Published var transferProgress: TransferProgress?`
  - `@Published private(set) var canUndoFileOp: Bool`
  - `private var activeTransferTask: Task<TransferOutcome, Never>?`
  - `var undoRecord: FileUndoRecord? { didSet { canUndoFileOp = ... } }`
  - `isTransferActive`
  - 方法：`transferCurrentPhoto(to:move:)`、`transferPhotos(_:to:move:)`、`cancelActiveTransfer()`、`performUndo()`（在 detached task 跑 FileOps.undo 并清空 record）。
- AppState 删除了 `@Published transferProgress`、`@Published canUndoFileOp`、`lastUndoRecord` 存储 didSet、`private activeTransferTask` 以及原 `transferPhotos`/`cancelActiveTransfer`/`transferCurrentPhoto`/`undoLastFileOperation` 的大部分实现；仅保留：
  - `let transferCoordinator = TransferCoordinator()`；init 设 `host = self` 并订阅 `objectWillChange` 转发（与 MarksStore 同桥接模式）；
  - 只读转发 `transferProgress`/`canUndoFileOp`/`lastUndoRecord`（computed）/`isTransferActive`；
  - 极薄入口 `transferPhotos`/`cancelActiveTransfer`/`transferCurrentPhoto`（调用 coordinator）；
  - `applyTransferCompletion(...)`：只做 AppState 列表/筛选/当前索引/视图刷新等**宿主状态后果**（coordinator 不直接访问 private allFiles 等）；
  - `undoLastFileOperation()`：调用 coordinator.performUndo，按返回的 record/result 重开文件夹/刷新并提示（原逻辑保留在 AppState，因需 private folder refresh）。
  - coordinator 负责进度、取消、pairs/movedSrc/notice 组装、撤销记录、`fileOperationSerial += 1`；AppState 保留 `transferNotice`（全局 toast，文件管理/配置也使用）。
- 既有调用方 API 未变（ContentView/FileManagerView 仍读 `state.transferProgress`、`state.canUndoFileOp`、`state.canUndoFileOp`，调用 `state.transferPhotos`/`state.cancelActiveTransfer`/`undoLastFileOperation`）。
- **selftest hooks 拆分**：既有 `maybeRunSelfTest()`（约 340 行，全部是 v0.36/v0.37 已存在 hooks，本轮未新增）原样移到 `Sources/FramePick/AppState+SelfTest.swift` extension；仅为访问把 `presentedFrameCount`、`pendingSteps`、`trace(_:)`、`decode`、`selectionEpoch` 从 private 调整为 internal；`activeCleared` 改用 `isTransferActive`；`maybeRunSelfTest` 改 internal 供 bootstrap 调用。本轮为 full timing 新增 1 个 `YUZE_AUTOTEST_FULLRAW=1` hook（约 30 行，计入 AppState+SelfTest，不在 AppState.swift）。
- **行数 before/after**：`AppState.swift` v0.37 末 **2444 行** → v0.38 **2071 行**（-373 行，约 **-15.3%**；超过 -200 行 / -10% 目标）。减少来源：原 Transfer 实现/存储移入 TransferCoordinator（约 130 行） + 既有 selftest hooks 移到 AppState+SelfTest.swift（约 340 行） − 恢复/新增的宿主 applyTransferCompletion/undo 包装/只读转发/近似网格 helper 等；不是靠新增 hook 抵消（新增 timing hook 在 extension 内且仅 ~30 行）。
- 新增单测（总数 19→**21**）：
  - `testTransferCoordinatorOwnsProgressAndUndoRecord`：空 progress/canUndo/isActive；设置 undoRecord 后 canUndo true；performUndo 真移动文件恢复 restored=1、record 清空、canUndo false；再次 performUndo 返回 nil。
  - TransferCoordinator 依赖 `host` weak，AppState 持强引用；init 中绑定 host，避免循环引用。
- selftest 回归（最终 CI 与单独）：transfer 复制 2/2 成功；filemanager create/rename/xmp/trash 正常；marks/undo/cancel/xmpConflict/filter 全通过；`SELFTEST cancel progressCleared=true taskCleared=true ...` 正常（`activeCleared` 来自 `!isTransferActive`）。

### 14.2 full RAW 路径 timing（P0）

- 固定样片仍为 `/tmp/framepick_fixtures/RAF/DSCF0119.RAF`（SHA256 235316…a448894）与 `/tmp/framepick_fixtures/DNG/DSC08640-Pano.dng`（f34da9…15b5c0）。新 selftest `YUZE_AUTOTEST_FULLRAW=1`：等 fit 完成后测 `gpuTextureZoom`（2560 maxPixel）并调用 `viewer.actual()` 触发 full RAW 应用；full 最多等 30s，打印 `SELFTEST zoomraw/fullraw`；配合 `YUZE_GPU_TIMING=1` 记录 `appleRender`/`apple final`。
- 实测（同文件、2026-12-20 晚间；`YUZE_RAW=1`）：
  - **RAF `DSCF0119.RAF`**（7728×5155 native）：
    - fit：placeholder 51–67ms，appleRender 293–392ms，apple final 721–873ms（v0.37 CI 727ms；本轮 fullraw run 873ms 为波动）。
    - zoom（2560 maxPixel）：`TIMING appleRender 418ms 2560×1707 full=7728×5153`；`SELFTEST zoomraw ok=true ms=419 dims=2560x1707`。
    - full：`TIMING appleRender 821ms 7728×5152 full=7728×5152`；`SELFTEST fullraw applied=true ms=927 dims=7728×5152 status=7728×5152 · RAW 色彩`；**full 927ms，<30s，不慢于 fit 量级，可接受**。
  - **DNG `DSC08640-Pano.dng`**（13493×4144 native）：
    - fit：placeholder 110–146ms，appleRender 4400–4598ms，apple final 4855–5069ms。
    - zoom（2560 maxPixel）：`TIMING appleRender 7358ms 2560×787 full=13493×4148`；`SELFTEST zoomraw ok=true ms=7359 dims=2560x787`（本轮该次较慢，可能受系统负载/热影响；无 scaleFactor 之外的优化）。
    - full：`TIMING appleRender 4723ms 13493×4143 full=13493×4143`；`SELFTEST fullraw applied=true ms=4762 dims=13493×4143 status=13493×4143 · RAW 色彩`；**full 4762ms，<30s，未超过 fit 量级，可接受但仍是 ~5s 已知慢路径**。
- 结论：`scaleFactor` 仅对 maxPixel 非 nil 的 fit/zoom 生效；full（maxPixel=nil / `gpuTextureFull`）不设 scaleFactor，仍走原 CIContext 全幅 RGBA8 回读 + 上传（原 CI transform 回退链），本轮不优化 full。full 对 DNG 没有等待缓解（~4.7–4.9s 与 fit 同量级），RAF full <1s 可接受。full 与 fit/zoom 的 pixelSize 可能相差 1–5px（scaleFactor extent 取整/nativeSize：RAF fit 7728×5155、zoom 7728×5153、full 7728×5152；DNG fit 13493×4144、zoom 13493×4148、full 13493×4143），属显示元数据取整差异，列为回归观察项；本轮不改 full 逻辑。
- 后续建议：若必须缩短 DNG zoom/full，优先在 Android/Apple API 之外评估预生成高质量代理（不得改原 RAW、需用户确认）或等待 Apple 线性 DNG 引擎改进；否则保持 fit 占位先行、后台 full 替换，并在 UI 明示约 5s 预期。

### 14.3 Nikon 近似网格首次提示 + 可关闭配置（P1）

- `AppConfig` 新增：`showApproxFocusGrid: Bool = true`、`firstApproxFocusNoticeShown: Bool = false`（schemaVersion 仍 1）；增加自定义 `init(from:)`（`decodeIfPresent` 默认值）保证 v0.37 及更早导出的 JSON（无新字段）仍可导入，老配置默认开启近似网格且未提示。
- AppState 新增：`focusIsApproxGrid`（areaMode 含 grid approx）、`focusOverlayVisible`（近似网格且配置关闭时不画框；真实 X/Y 焦点永不被该开关隐藏）、`focusApproxHiddenBySetting`；`loadExif` 设 fp 后调用 `handleApproxFocusNoticeIfNeeded`：首次显示近似网格且配置开启时 toast “Nikon AFPointsUsed 为近似网格、尚未实拍校准，仅作参考；可在「配置」菜单关闭…”并把 `firstApproxFocusNoticeShown=true` 写回 AppConfig，之后不再重复。
- UI：对焦框仍显示“近似网格 · 未实拍校准”琥珀胶囊；底栏 `焦点≈`；关闭配置后不绘制近似框，底栏改为 `焦点≈已隐藏`，help 说明已隐藏且真实 X/Y 不受影响。「配置」菜单新增复选项 `✓ 显示近似对焦网格（Nikon AFPointsUsed 估算）`（`toggleApproxFocusGrid` 写回配置 + toast + objectWillChange）；真实 X/Y 焦点（Sony/Canon/Nikon 单点/Fuji/Panasonic/OM）路径未改。
- 单测 `testApproxFocusConfigDefaultsAndLegacyDecode`：默认 showApproxFocusGrid=true / firstNotice=false；v0.37 旧 JSON 缺字段仍解码成功且默认 true/false；false/true roundtrip 与 normalized 保留。未用实拍 AFPointsUsed NEF（仍缺），继续标注近似/未校准。

### 14.4 UI 物理点击边界（P1）

- 保留 `scripts/ui_click_regression.sh` 动作用例（非鼠标点击）；新增 `scripts/ui_click_manual_checklist.md`（拖拽复制移动确认、进度取消、Undo 按钮、XMP 冲突确认、⌘O 选择器导航的人工可重复步骤 + 自动化命令 + 未覆盖清单）；显式写“动作级 selftest ≠ 鼠标点击测试；AppleScript 受辅助功能权限限制 -1728；未新增 XCUITest”。
- `docs/FramePick-开发情况说明.md` §13.3/§14、`README.md`、`ci_regression.sh` 注释同步：CI rc=0 / ui_click_regression 通过不代表物理点击通过；UI 截图基线只覆盖外观；CI 中 ui_click_regression 仅非阻塞报告。
- 本轮继续不获取辅助功能权限、不使用 CUA 绕过。

### 14.5 ci_regression / 性能软阈值 / 文档（P1）

- `scripts/perf_nonbayer.sh` 与 `ci_regression.sh` 注释明确：DNG final `<6500ms` 是 **known slow Apple linear DNG path，仅防回归，非性能目标**；软阈值检查输出软警告数，缺失 `/tmp/framepick_fixtures/{RAF,DNG}` 样片时跳过并记录；Apple cache hit <100ms、RAF final <1200ms、placeholder <300ms 保持。DNG/RAF 固定样片 SHA256 见 §13.1/§14.2。
- 文档版本统一：`Info.plist` 0.38.0 (54)、底栏 `v0.38`、README 顶部/当前状态、NOTES、开发说明头部/§1/§14、使用说明版本；`_backup/v0.37.0/` 保存修改前文档（历史节 §1–§13 保留）；开发说明顶部显式说明“当前状态以最新节 §14 为准，§1–§13 为历史记录”。
- 用户手册新增“DNG/RAF 性能预期”段：线性 DNG 首帧占位约 110–146ms、最终 RAW 纹理约 5s，期间可继续浏览/缩放占位；RAF 最终约 0.7–1.1s；Apple 缓存命中约 70–80ms；DNG full/zoom 也约 5s（已知慢路径）。
- P2 仅文档/说明：10k 真实缩略图/解码吞吐、分发模板/Developer ID/公证/Universal/沙盒、纯 Swift MakerNote/去 Perl、CI 服务、FRAMEPICK_* 全量别名未做；不阻塞。

### 14.6 v0.38.0 验证摘要与遗留

- `swift build -c release` 通过；`swift test` **21 tests, 0 failures**；`./scripts/build_app.sh` 通过；`ci_regression.sh`（含 UI 基线、ui_click_regression、perf_nonbayer、六品牌 focus、transfer/cancel/undo/marks/filter 等）rc=0；`ui_regression.sh` 4 项 PASS；perf soft warnings 0；full RAW timing 见 §14.2。
- 遗留（v0.38 当时）：Nikon AFPointsUsed/Fuji 实拍面框/非 Sony 竖拍仍缺样片，仅代码+单测+近似标识；AppState 当时 2071 行；物理 UI 点击仍受权限限制仅人工清单+动作级 selftest；DNG ~5s 未优化（按约束只防回归）；P2 未做。**v0.39 更正**：selftest hooks 已移至 AppState+SelfTest.swift（仅文件组织）；MarksStore、TransferCoordinator、XMPCoordinator 状态所有权均已迁移；AppState 1899 行。


---

## 15. v0.39.0：XMPCoordinator 真迁移 / DNG zoom 复测 / pixelSize 确认 / 文档小修

### 15.1 XMPCoordinator 真实状态迁移（P0）

- 新增 `Sources/FramePick/XMPCoordinator.swift`（@MainActor final class XMPCoordinator: ObservableObject）拥有：
  - **同步助手状态**（从 XMPSyncView 的 @State 迁入）：`@Published files`、`existingCount`、`conflicts: [XMPConflict]`、`scanning`、`busy`、`status`、`pendingAction: PendingAction?`、`lastResult`；`PendingAction` 枚举也迁入。
  - **同步逻辑**：`scanConflicts(for:)`（读 RatingStore、比较内存与 sidecar、统计 existing/conflicts）、`readBack(_:)`（XMP 胜，更新 MarksStore + 宿主筛选/通知/序号）、`writeMemoryToSidecars(_:)`（应用胜，保留未知字段，返回 written/failed 并提示）、`rescanCurrentFolder()`、`rescan(files:)`、`requestAction(_:)`（有冲突先进入 pendingAction 等确认；无冲突直接执行）、`cancelPendingAction()`、`perform(_:)`（执行并重新扫描、写 lastResult/status）。
  - **XMP/标记支撑逻辑**：`loadRatings(for:gen:)`（detached 读 sidecar → MarksStore.applyLoaded → 活动筛选下重建）、`persistMarks(for:)`（登记 known + XMPWriteCoordinator.shared.enqueue）、`setRating`/`setFlag`（clamp/更新 MarksStore/persist/可见性刷新）、`refreshVisibilityIfNeeded`（SelectionRules + 宿主 rebuild）、`marksSnapshot`、`emptyFilterMessage`（缺 XMP 空筛选提示）、以及 `.xmpWriteFailed` 通知观察（toast）。
  - 持 `let marksStore: MarksStore` 共享同一 MarksStore；`weak var host: AppState?` + init 绑定；AppState init 订阅 `xmpCoordinator.objectWillChange` 转发到 AppState。
- AppState 删除：`xmpErrorObserver` 属性与 init 中观察代码、原 `xmpScanConflicts/xmpReadBack/xmpWriteMemoryToSidecars` 实现、`marksSnapshot`、`loadRatings`、`persistMarks`、`refreshVisibilityIfNeeded`、`setRating`/`setFlag` 实现（改为 3 行薄入口调用 coordinator）、XMP 空筛选提示分支（改为 coordinator.emptyFilterMessage 一行）、`xmpCoordinator.loadRatings` 调用点；原 rating/flag/color getter、setRating/setFlag/setRatingFilter 兼容 API 移到 `AppState+Marks.swift`（行为不变，ContentView/SelfTest 调用 API 保持）；XMP 同步助手 selftest 改为直接调用 `xmpCoordinator.scanConflicts/readBack/writeMemoryToSidecars`（AppState 兼容 wrapper 删除）。
- `XMPSyncView.swift`：删除全部本地 @State 状态和 rescan/requestAction/perform 逻辑；视图通过 `state.xmpCoordinator` 读取状态并调用 `rescanCurrentFolder/requestAction/perform/cancelPendingAction`；外观/交互保持不变。
- **AppState.swift 行数**：v0.38 **2071 行 → v0.39 1899 行（-172 行，约 -8.3%，低于 1900 目标）**。本轮**未移动任何 selftest hooks**；下降完全来自 XMPCoordinator 状态/逻辑迁出 + 对应实现/转发删除（纯兼容 API 移至既有 marks extension 不计入行数下降理由）。累计 v0.37 2444 → 1899 行（-545，约 -22.3%）。
- 新增单测 `testXMPCoordinatorScanConfirmReadBackWriteAndFailureCounts`（22 项）：sidecar 扫描 existing/conflict；有冲突时 requestAction 不直接执行而进入 pendingAction；确认读回后 MarksStore 与 XMP 一致、conflicts 清零；无冲突写入方向直接写，sidecar 更新为 memory 并 lastResult 正确；不支持的 XML sidecar 写入失败（lastResult “失败 1 个”）且原文件逐字不变。XMPWriteCoordinator flush 历史/当前失败计数测试仍通过。
- selftest `YUZE_AUTOTEST_XMP_CONFLICT=1` 已改为 coordinator 调用，输出回归：`scan1=1 readBack=2 marksOK=true afterReadConflicts=0 scan2=1 written=2 failed=0 writeMarksOK=true afterWriteConflicts=0`。

### 15.2 DNG zoom 2560 稳定性复测（P0）

- 固定样片 `/tmp/framepick_fixtures/DNG/DSC08640-Pano.dng`（SHA256 `f34da92afb1c7873ee9ad586648f62d972ce72c081265a2fd8873ea3b215b5c0`）。
- **发现并修正计时方法**：v0.38 fullraw hook 只 sleep 2s 就测 zoom；DNG fit final 约 4.9s，此时 zoom 与仍在运行的 fit Apple 渲染并发争用，导致单次 7359ms。v0.39 改为先等待 fit `statusText` 含 `Apple RAW`（最多 10s）再发起 zoom，并新增 `YUZE_AUTOTEST_ZOOM_ONLY=1` 只测 zoom 后退出；渲染代码未改。
- 4 次独立 fresh launch（每次先等 fit 完成）：
  - run1: fit appleRender 4983ms / fit final 5457ms；zoom appleRender **4589ms**（2560×787，full dims 13493×4148）
  - run2: fit 4438 / final 4903ms；zoom **4478ms**
  - run3: fit 4492 / final 4957ms；zoom **4460ms**
  - run4: fit 4534 / final 4999ms；zoom **4505ms**
  - zoom 中位数约 **4491.5ms**（范围 4460–4589ms），与 fit appleRender 4438–4983ms 同量级，**不是稳定 >5s 的慢路径**；v0.38 的 7359ms 属“fit 未完成时 zoom 并发争用”的计时偏差/争用现象。
- 补充 full 观察（同 v0.39 hook，等待 fit 后 zoom 再 full；本轮无渲染改动）：
  - DNG full：v0.38 参考 4762ms；v0.39 两次 5165ms / 4890ms（appleRender 5053/4804ms，均 applied=true 13493×4143）→ 约 4.9–5.2s，仍为 known slow path，波动在系统负载范围。
  - RAF：fit final 796–845ms（CI 另测）；zoom 432ms；full 本轮两次 2501ms / 4571ms（此前 v0.38 927ms）→ RAF full 本轮波动 0.9–4.6s，无代码改动，暂列观察（可能内存/系统负载），不宣称回归或改进；均 <30s applied=true 7728×5152。
- 用户手册/README 预期：DNG fit/zoom/full 约 4.5–5.2s（fit 未完成时立刻缩放可到约 7s，属并发等待），期间可继续浏览/缩放 fit 占位；RAF fit 约 0.7–1.1s、zoom 约 0.4s、full 约 0.9–4.6s（波动）；Apple 缓存命中约 70–80ms。不新增 UI 提示（未稳定 >5s，按默认决策不要求优化/提示）。

### 15.3 pixelSize 1–5px 差异影响确认（P0）

- **GPU 纹理缓存键**：`DecodeService.swift` `gpuTexKey` 为 `"\(maxPixel.map(String.init) ?? "full")|\(Int((exposureEV * 100).rounded()))|\(usmEnabled ? 1 : 0)|\(contrastGrade)|\(url.path)"`，不包含 pixelSize/output extent；fit=2048、zoom=2560、full=nil 是三个不同 key 桶，差异只存在于各自桶内显示元数据，不会改变 key。`gpuRawCache` 键是预览 URL/尺寸（FastFitPreview 原始尺寸），`hasCachedFitTexture` 用同一 maxPixel 构造 key；Apple 回退 fit texture 缓存同样按 maxPixel 分桶。→ **1–5px pixelSize 差异不会导致缓存 miss/命中回退**。
- **XMP sidecar 路径匹配/已有 sidecar 关联**：`RatingStore.xmpURL(for:)` 仅 `file.deletingPathExtension().appendingPathExtension("xmp")`；marks 字典 key 为原始照片 `url.path`；`xmpScanConflicts`/readBack/write 均按文件 URL path 匹配 sidecar，完全不使用 pixelSize、显示尺寸或 GPU 纹理。fit/zoom/full 切换不会改变照片 URL、sidecar URL 或 MarksStore key。→ **不会导致 sidecar 路径不匹配、已有 XMP 关联丢失或重复评分**。
- 结论：pixelSize 1–5px 差异仅影响**显示层 metadata**（状态栏/缩放几何/日志里的全尺寸标签）；无缓存键/XMP/持久化功能影响。已在 `DecodeService.swift` 键定义处加审计注释；不修改键、不补 key 单测（未改行为）。观察项：如未来用 pixelSize 作为裁剪/对齐依据，需统一取整/使用 nativeSize。
- 其余确认：`marksStore`/sidecar key 用 path 而非 pixelSize；selftest xmpConflict 仍按 path 通过。

### 15.4 文档与版本（P1）

- 版本统一 **v0.39.0 (55)**：Info.plist 0.39.0/55、底栏 v0.39、README 顶部/当前状态 v0.39 摘要、NOTES 追加、开发说明头部/§1/§15、使用说明版本与性能预期；备份 `_backup/v0.38.0/`。开发说明顶部明确“当前状态以最新节 §15 为准，§1–§14 为历史”；§2 Info.plist 0.35 标注历史并指向 §1/§15=0.39；§14.6 措辞更正为：selftest hooks 已移至 AppState+SelfTest.swift（仅文件组织）；MarksStore/TransferCoordinator/XMPCoordinator 状态所有权已迁移；AppState 1899 行。
- P1 样片：继续查询挂载盘与 raw.pixls.us 额外样本，无新增可用 AFPointsUsed NEF、Fuji 带 Face 标签 RAF、非 Sony 竖拍样片 → Nikon 网格保持近似标识+首次提示+可关闭；Fuji 面框/非 Sony 竖拍仍只有合成单测，待实机样片验证，不宣称通过。
- P1 UI 边界保持：ui_click_regression 仍为动作级 selftest；AppleScript 辅助功能权限未获（-1728）；`scripts/ui_click_manual_checklist.md` 人工清单保留；README/§15/CI 注释继续明确动作级 ≠ 鼠标点击；未新增 XCUITest。
- xmpErrorObserver 迁入 XMPCoordinator；XMP 写入失败 toast 行为不变（coordinator host 通知）。XMPWriteCoordinator.flush 历史/当前失败计数测试仍通过。

### 15.5 v0.39.0 验证与遗留

- 构建/测试：`swift build -c release`、`swift test`（**22 tests, 0 failures**）、`./scripts/build_app.sh`、`./scripts/ci_regression.sh`（rc=0，含 UI 外观、动作级 ui_click、perf_nonbayer 软阈值、六品牌 focus、transfer/cancel/undo/marks/filter/xmpConflict/revisit 等）。
- 性能：DNG fit final 约 4.9–5.5s（CI 以软阈值 6500ms 防回归）；DNG zoom 4 次 4460–4589ms（同 fit 量级，中位 ~4492ms）；DNG full 4890–5165ms（参考 v0.38 4762ms）；RAF fit 约 0.72–0.85s、zoom ~0.43s、full 本轮 2.5–4.6s（波动；此前 0.93s）；Apple cache hit 70–80ms；Bayer Sony/OM 本轮无代码改动，CI focus 启动 raw 约 0.20/0.28s。
- 遗留：Nikon AFPointsUsed/Fuji 面框/非 Sony 竖拍无实拍样片；AppState 1899 行（已 <1900；Transfer/XMP/Marks 已迁，SelfTest extension 仅文件组织；其余协调逻辑未拆粒度更细）；XMPCoordinator 在行数上增加的是新子 store 文件，但为真实状态所有权迁移；物理点击未自动化；DNG ~5s 未优化；RAF full 波动需后续多次观察；P2 未做（仅文档/检查单）。


---

## 16. v0.40.0：自用版结构收尾完成声明（最终节，当前状态以此为准）

> **结论：自用版结构收尾完成，进入按需维护。** 不再自动生成下一轮结构性收尾任务；只有出现新样片、真实 bug 或新的产品化需求时再启动对应工作。§1–§15 保留为历史记录。

### 16.1 RAF full 5 次波动复测与定性（P0）

- 固定样片 `/tmp/framepick_fixtures/RAF/DSCF0119.RAF`，SHA256 `2353162430a3d4e47ed4adf3e220f2ccdb1ef364a10528bb492432090d448894`；5 次 fresh launch，`YUZE_AUTOTEST_FULLRAW=1`（等 fit `Apple RAW` 后 zoom → full），同轮记录 fit/zoom 对照与环境备注；渲染代码本轮未改。
- 环境：`vm_stat` free+inactive 约 1050–1206MB；`vm.loadavg` 2.87–7.08；`pmset -g therm` 报告未记录到 thermal/performance/CPU power warning level（无可用温度/限频数据，仅作备注）。

| 次 | free+inactive | loadavg | fit appleRender / final | zoom appleRender | full appleRender | full final（applied=true） |
|---|---:|---|---:|---:|---:|---:|
| 1 | 1086MB | 2.87 | 669 / 1126ms | 477ms | 1057ms | **1151ms** |
| 2 | 1050MB | 3.36 | 350 / 766ms | 417ms | 5240ms | **5334ms** |
| 3 | 1126MB | 6.82 | 322 / 763ms | 379ms | 1207ms | **1261ms** |
| 4 | 1077MB | 7.08 | 383 / 793ms | 430ms | 4395ms | **4481ms** |
| 5 | 1206MB | 6.37 | 306 / 718ms | 397ms | 3588ms | **3680ms** |

- **定性**：完整排序 full final = 1151 / 1261 / 3680 / 4481 / 5334ms，**中位数 3680ms > 2s**，5 次中 3 次 >2s；full appleRender 中位数 3588ms。按默认判定：**RAF full 相对 v0.38 的 927ms 存在稳定波动/变慢（中位 ~3.7s，范围 1.15–5.33s），原因待查**（可能 unified memory/系统负载/GPU 调度/scaleFactor 交互；free+inactive 与 loadavg 均无简单单调相关，pmset 无热限频记录）。同轮 fit final 718–1126ms、zoom 379–478ms，非 Bayer 占位/缓存未回归；无证据指向缓存键/epoch 误跳，本轮不改 full 渲染逻辑。CSS 记录观察项：后续如 full 体验成为问题，再单独采样/诊断，不作为结构性收尾阻塞。
- 同轮 DNG full 参考：`DSC08640-Pano.dng` 一次 fullraw：fit final 5064ms、zoom 4492ms、full **4737ms**（applied=true，13493×4143；appleRender 4694ms），仍在已知 ~4.7–5.2s 区间，无回归。v0.39 数据（DNG zoom 4 次 4460–4589ms；DNG full 4890–5165ms）保留为对照。
- 最终 CI 本轮：RAF placeholder 53ms / final 811ms；DNG placeholder 118ms / final 4948ms（known slow path guard-only）；Apple cache hit 76ms；perf soft warnings 0；Bayer Sony 启动 raw 207ms / OM 296ms（无渲染改动，六品牌 focus 通过）。

### 16.2 XMPCoordinator 边界审视结论（P0）

检查范围与归属判断：

| 方法/职责 | 当前位置 | 是否纯 marks/持久化 | 结论 |
|---|---|---|---|
| `setRating` / `setFlag` | XMPCoordinator | 修改 MarksStore 后需 `persistMarks`（XMPWriteCoordinator）并 `refreshVisibilityIfNeeded`（依赖 AppState 筛选/当前列表/rebuild） | **保留在 XMPCoordinator**：它是 host-aware 应用层协调；迁回 MarksStore 会让纯状态 store 依赖 AppState/筛选/重建与异步写入，增加最终轮行为风险 |
| `persistMarks` | XMPCoordinator | 标记 knownSidecar + enqueue XMPWriteCoordinator | 保留；薄应用层钩子；XMPWriteCoordinator 仍只负责串行磁盘写 |
| `loadRatings` | XMPCoordinator | 读 sidecar → MarksStore.applyLoaded；活动筛选下选 preferred/rebuild | 保留；需 host folderGeneration/hasActiveFilter/pendingSelectionName；MarksStore.applyLoaded 仍是纯状态入口 |
| `refreshVisibilityIfNeeded` | XMPCoordinator | SelectionRules + host.rebuildFilteredFiles | 保留；依赖 AppState 筛选，不属于纯 MarksStore |
| `marksSnapshot` | XMPCoordinator | 从 MarksStore 生成 path→PhotoMarks 快照（纯函数） | 保留；被 scanConflicts/writeMemoryToSidecars 使用，离 MarksStore 很近但移动无功能收益；记录为可后续整理项 |
| `emptyFilterMessage` | XMPCoordinator | 缺 XMP sidecar 空筛选文案 | 保留；属于 XMP 缺失说明，不是 marks 状态 |
| `applyLoaded` / `markSidecarKnown` / `renamePath` / `remove` / `marks(for:)` | MarksStore | 纯内存状态所有权 | 保持；MarksStore 仍是无 host/无筛选依赖的纯 @Published store |
| 同步助手状态（files/existingCount/conflicts/scanning/busy/status/pendingAction/lastResult）与 `scanConflicts/readBack/writeMemoryToSidecars/rescan/requestAction/cancelPendingAction/perform` | XMPCoordinator | 同步助手状态 + sidecar 扫描/方向确认/读写编排 | 保持；v0.39 已从 AppState/XMPSyncView 迁入，v0.40 不再改动 |
| 串行 debounce 磁盘写、flush、`.xmpWriteFailed` 通知 | XMPWriteCoordinator | 低层写队列 actor | 保持 |

**决定**：v0.40 **不做边界迁移**（调用方 API 不变，未改代码逻辑；仅在 `XMPCoordinator.swift`/`MarksStore.swift` 文件头补充边界注释）。理由：这是有意的三层边界——MarksStore = 纯内存状态；XMPCoordinator = host-aware 标记应用/XMP 持久化/同步助手；XMPWriteCoordinator = 串行写盘。`setRating/setFlag` 虽名为 marks 操作，但离开 host/持久化/筛选刷新不能独立正确工作；在最终收尾轮迁移风险高于收益。`marksSnapshot`/`emptyFilterMessage` 列为后续可选整理，不阻塞维护。已有 22 项测试（含 MarksStore 纯状态、XMPCoordinator 扫描/读回/写入/失败计数）继续通过；xmpConflict/marks/filter selftest 不回归。

### 16.3 已知限制与长期方案（P1）

- **物理 UI 点击自动化 = 已知限制 + 长期方案，不再是 TODO**：采用「动作级 selftest + 外观截图基线 + 人工点击清单（`scripts/ui_click_manual_checklist.md`）」。AppleScript 在本机被系统拒绝辅助访问（-1728），按约定不获取权限、不用 CUA 绕过、不新增 XCUITest；`ui_click_regression.sh` 只是按钮绑定动作的回归，不等同于物理点击。该方案长期保留；只有将来分发/多人使用需要时才考虑 XCUITest 工程。
- **样片三缺（不阻塞，待实机样片验证）**：Nikon AFPointsUsed（自动区域/3D tracking）实拍 NEF、Fuji FaceElementPositions/FacePositions 实拍 RAF、Canon/Nikon/Fuji/Panasonic 非 Sony 竖拍。v0.40 检查挂载卷 <external>/<external>/新增 <external>（maxdepth 4 无 NEF/RAF 用户样本）；此前 raw.pixls.us 额外下载的 CZP_0300/0301.NEF 为 Single+真实 X/Y、DSCF0120.RAF 无 Face 标签且横向；仍无三类样本。Nikon grid 保持“近似网格 · 未实拍校准”胶囊、`焦点≈`、首次 toast、配置可关闭、关闭后 `焦点≈已隐藏`；Fuji 最小包含矩形/旋转仅合成单测。**未校准，不宣称通过。**
- **DNG ~5s**：fit/full/zoom 约 4.5–5.2s，已知 Apple 线性 DNG 引擎限制（CIRender 12/12 失败、scaleFactor 无显著收益、内嵌预览仅 256×58、LibRaw unsupported，保留 RGBA8 回退）；只防回归不优化。
- **RAF full 波动**：v0.40 五次中位 3.68s（见 §16.1），列为观察；fit/zoom/占位/缓存未受影响。原因待查，不再自动列为结构收尾 P0。
- **P2 未做**：分发工程化（Developer ID/公证/真实 Universal/沙盒）、纯 Swift MakerNote/去 Perl、CI 服务、FRAMEPICK_* 全量别名、10k 真实缩略图/解码吞吐（10k 脚本只测空 JPG 扫描）均未做，仅文档/检查单说明。

### 16.4 自用版结构收尾完成声明（停止条件）

**已完成的核心能力**（自用可长期使用）：
- Bayer Metal GPU 管线 + 非 Bayer 预览先行/Apple RAW 后台 settle（RAF/DNG 占位 <300ms、RAF fit ~0.7–1.1s、Apple 缓存命中 ~70–80ms、DNG 已知 ~5s 慢路径）；
- 本地 RAW 快速看图/缩放/对比、色彩来源/RGB 剪切、对焦点（六品牌横拍实拍通过、Nikon 近似网格明确标注/可关闭）、XMP 评分/旗标/颜色/组合筛选、快捷键、Undo、文件管理（独立目录/拖拽/复制移动确认/进度取消/保留筛选/⌘O 应用内选择器）、直方图来源；
- XMP 同步助手（冲突确认、不静默覆盖未知字段）、XMP 写队列 actor（merge/debounce/flushSync/失败 toast/失败计数正确）、配置导出导入 + memoryOnly/global/project 缓存、空筛选 XMP 提示；
- 子 store 真实状态迁移：MarksStore / TransferCoordinator / XMPCoordinator；AppState.swift 2444→1899 行（-22.3%）、XMPWriteCoordinator 写队列；22 项 XCTest；
- 回归：CI（含 UI 外观 4 项 PASS、动作级 selftest、perf 软阈值、六品牌 focus）、人工点击清单、`_backup/` 版本备份；核心操作不写 RAW，只写同目录同名 XMP sidecar，移动/删除均有确认，显示层调整不落盘。

**后续进入按需维护的范围（不做自动迭代）**：
1. **有新样片再校准**：Nikon AFPointsUsed、Fuji 面框、非 Sony 竖拍；拿到实拍样本后再做对焦点校准并更新“近似”标识；无样本不自动开任务。
2. **有分发/多人使用需求再启产品化**：Developer ID 签名/公证、真实 Universal、沙盒、去 Perl/纯 Swift MakerNote、CI 服务、FRAMEPICK_* 全量别名、10k 真实吞吐。
3. **有真实 bug / 体验需求再修**：如 RAF full 波动若影响使用再诊断；DNG ~5s 仅在 Apple 引擎/用户许可代理方案变化时再评估；不重复已失败直渲矩阵。
4. **物理 UI 点击**：维持动作级 selftest + 人工清单的长期方案，不作为待办 TODO。
5. **安全/数据边界不变**：评分/旗标/颜色只写同名 XMP sidecar、不覆盖未知字段、不写 RAW、不自动删除、移动/删除必须确认。

> **停止条件：v0.40.0 是自用版结构收尾最后一轮；本文档到此结束，不再自动生成下一轮“结构收尾/P0-P1-P2”任务。之后仅在上述按需维护触发条件出现时，按具体 bug/样片/产品化需求单独处理。**

### 16.5 v0.40.0 最终验证

- 版本 **0.40.0 (56)**；Info.plist / 底栏 v0.40 / README / NOTES / 开发说明顶部+§1+§16 / 使用说明已同步；备份 `_backup/v0.39.0/`。
- `swift build -c release` 通过；`swift test` **22 tests, 0 failures**；`./scripts/build_app.sh` 通过；`./scripts/ci_regression.sh` rc=0（UI 外观 4 项 PASS：compare6 0.00 / filemanager 0.02 / folderpicker 0.28 / xmpsync 0.01；动作级 transfer/undo/cancel/xmpConflict/filemanager/pickerRequest 通过；perf soft warnings 0；六品牌 focus 通过）。
- 最终 CI 性能：RAF placeholder 53ms / final 811ms（fit；五次 RAF full 中位 3680ms 见 §16.1）；DNG placeholder 118ms / final 4948ms；Apple cache hit 76ms；Bayer Sony raw 启动 207ms、OM 296ms。
- 既有 hooks 保留：xmpConflict/transfer/cancel/undo/marks/filter/focus/compare（UI 截图 compare6）/revisit/import_config/scan_bench/fullraw；UI 手动清单保留；P2 仅说明。


### 16.6 开源 / GitHub Releases 分发准备（v0.40.0 追加）

- `scripts/build_app.sh` 现在把 `libraw.25.dylib`、`libomp.dylib`、`libjpeg.8.dylib`、`liblcms2.2.dylib` 复制到 `FramePick.app/Contents/Frameworks`，将主程序与 dylib 的 install name/依赖改为 `@rpath/...`，加入 `@executable_path/../Frameworks` / `@loader_path`，并删除 `/opt/homebrew/lib` rpath；默认 ad-hoc 签所有内容（`codesign --verify --deep --strict` 通过），运行时 `DYLD_PRINT_LIBRARIES` 验证加载路径全部指向 app 内部 Frameworks，不依赖 Homebrew。设置 `FRAMEPICK_CODESIGN_IDENTITY` 可用 Developer ID + Hardened Runtime + timestamp 签名。
- 新 `scripts/package_release.sh`：构建 `dist/FramePick-<version>-<arch>.dmg`（含 Applications 符号链接）与 `.sha256`；设置 `FRAMEPICK_NOTARY_PROFILE` 时用 `notarytool submit --wait` + `stapler staple`。已实测本机生成 `dist/FramePick-0.40.0-arm64.dmg`（11MB，hdiutil verify 通过）为自包含 ad-hoc 包；**未做 Developer ID 公证**（本环境无证书/账号，需维护者配置后重新打包）。
- 新根 `LICENSE`（MIT，FramePick contributors）、`THIRD_PARTY_NOTICES.md`、`LICENSES/{LibRaw,libomp,jpeg-turbo,little-cms2}`；README 增加 GitHub Releases 安装、DMG 打包、自包含依赖、源码构建前提、ad-hoc Gatekeeper 说明与可选测试样片说明。`.gitignore` 排除 `.build/`、`build/`、`dist/`、`_backup/`、日志、样片与用户配置。
- 隐私/可移植清理：移除 `ui_regression.sh`/`perf_nonbayer.sh` 的维护者 Python 固定路径（改为 `FRAMEPICK_PYTHON`/`command -v python3`）；README/NOTES/开发说明/使用说明/脚本中的个人用户路径、卷名、个人相册文件夹名脱敏（`/Users/<user>`、`/Volumes/<external>`、`<user-folder>`）。测试夹具仍不随仓库分发，脚本缺失时跳过。
- 当前产物：`dist/FramePick-0.40.0-arm64.dmg` 为 **ad-hoc 内测包**，不是已公证发布包；正式上传 GitHub Releases 前需用 Developer ID 重新 `package_release.sh` 并验证 `spctl -a -vv` / 干净 Mac 安装。源码仓库将本地初始化 git 并提交首个开源版本，未配置远端/未推送。


---

## 17. v0.41.0（按需维护增量）：DxO PureRAW 交接 + 缩略图右键菜单收敛

> v0.41.0 是 §16 停止条件之后的按需功能增量（用户明确要求），不是重新开启“结构收尾轮”；不改变 §16 的维护模式声明。

### 17.1 DxO PureRAW 快速交接（原文件 / 副本可选）

- 新增 `Sources/FramePick/DxOPureRawHandoff.swift`（`PureRawHandoff`）：
  - 发现本机 PureRAW：支持 `FRAMEPICK_PURERAW_APP` 路径覆盖；按 bundle id `com.dxo-labs.PureRAWv7…v2.standalone`（本机 PureRAW 6.4 = `com.dxo-labs.PureRAWv6.standalone`）通过 LaunchServices 查找，再扫描 `/Applications`、`~/Applications` 下 `DxO PureRAW*.app`；
  - 支持的 RAW 扩展从目标 app `Info.plist` 的 `CFBundleDocumentTypes/CFBundleTypeExtensions` 读取（本机含 arw/raf/nef/cr3/cr2/crw/mrw 等），读不到时回退内置 RAW 列表；`filterSupported` 只保留存在且支持的 RAW，自动跳过 XMP/不支持的格式；
  - `copyRoot(config:)`：默认 `~/Pictures/FramePick Handoff`，可用 AppConfig `pureRawCopyDirectory` 覆盖（旧导出的 JSON 缺字段默认空字符串）；不写入照片目录；
  - `copyFiles(_:toRoot:)`：在 root 下创建唯一 `handoff-<yyyyMMdd-HHmmss>-<6hex>` 批次文件夹，只复制 RAW 原文件（不复制 XMP sidecar），同批次重名用 `name 2.ext` 不覆盖；不修改/不移动原片、不自动删除；
  - `uniqueDestination` 防覆盖命名。
- 新增 `Sources/FramePick/AppState+PureRaw.swift`：
  - `sendToPureRaw(_:copy:)` / `sendCurrentToPureRaw(copy:)` / `sendPickedToPureRaw(copy:)`；
  - **原文件模式**：直接把筛选后的原 RAW URL 列表通过 `NSWorkspace.open(_:withApplicationAt:configuration:)` 交给 PureRAW（不复制、不改写）；
  - **副本模式**：先把支持的 RAW 复制到 `~/Pictures/FramePick Handoff/handoff-…`（或配置目录），再把**副本 URL**交给 PureRAW；原照片目录完全不动，也不复制 XMP；toast 显示副本根目录；部分复制失败/不支持格式会统计并提示，不静默；
  - 找到/找不到应用都有明确 toast；PureRAW 未安装时不会静默失败；
  - **不调用 DxO 私有 API、不模拟键盘点击触发处理**：PureRAW 没有公开 CLI/AppleScript 触发批处理，FramePick 只负责打开并载入文件列表，用户仍需在 PureRAW 中确认参数并开始处理。
- 入口：
  - 缩略图右键：`发送到 DxO PureRAW` 子菜单 → `发送原文件（N 张）` / `发送副本（原片不动）`；
  - 菜单栏新增「照片」→ `发送到 DxO PureRAW`：当前照片（原文件/副本）与所有保留 Pick（原文件/副本）；Pick 为 0 时提示先按 P 标记；
  - 「配置」菜单增加「在 Finder 中显示 DxO PureRAW 副本目录」；
  - AppConfig 新增 `pureRawCopyDirectory`（默认 `""` → `~/Pictures/FramePick Handoff`；可在配置 JSON 中设置任意路径，支持 `~` 展开；不包含在照片内）。
- 验证：
  - 单测（23 项，新增 `testPureRawHandoffFiltersCopiesWithoutOverwriteAndConfigDefault`）：扩展过滤（含 arw/raf/nef、排除 xmp/缺失文件）；唯一目标不覆盖；copyFiles 复制字节一致、位于新的时间戳批次目录、不复制 XMP、原文件保留、重复调用不覆盖旧批次；AppConfig 默认/归一化/旧 JSON 兼容；
  - 本机实机：临时 `/tmp` 的 `.ARW` fixture 通过 `YUZE_AUTOTEST_PURERAW=original` 调 `sendToPureRaw(..., copy:false)`，日志 `app=DxO PureRAW 6.app notice=已发送 1 张原文件到 DxO PureRAW 6；请在 PureRAW 中确认并开始处理`，PureRAW 6 进程被 LaunchServices 启动。该测试文件是临时占位（不是真实 RAW），仅验证“查找/启动/传文件”链路；**未用真实有效 RAW 验证 PureRAW 导入与加工结果**（本机 /tmp 样片已清理、外接盘未挂载），待有真实样本时补测。副本模式由单测验证复制与路径，未再做实时 DxO 副本导入验证。
  - 该功能不改 RAW、不写 XMP、不移动/删除，不影响 XMP/标记/传输现有 selftest；构建通过，23 tests 全通过。
- 已知限制：PureRAW 无公开自动化触发接口，不能自动开始处理；不同版本 bundle id/文档类型可能变化（已做动态扩展读取和版本回退）；PureRAW 已运行时是追加还是替换当前批次需实机确认；副本会累积在 `~/Pictures/FramePick Handoff`，需用户自行清理（不会自动删除）；默认副本目录不随配置导入自动创建，直到首次副本发送。

### 17.2 缩略图右键菜单 UI 收敛

- 针对截图中的菜单：原先 `复制 P3150085-DxO_DeepPRIME XD3.jpg 到…` / `移动 <长文件名> 到…` 把长文件名塞进动作标签，菜单过宽、与文件管理菜单文案不一致。
- 改为原生 NSMenu 短标签 + SF Symbols（不改为自绘浮层，保留系统键盘/辅助功能/材质）：
  - 单张：`复制到…`（doc.on.doc）、`移动到…`（folder）；
  - 多选：`复制 N 张到…`、`移动 N 张到…`（与文件管理文案一致）；
  - `在 Finder 中显示`（magnifyingglass）在分隔线后的次要组；
  - 顶部主操作组：`发送到 DxO PureRAW` 子菜单（原文件 / 副本）。
- 目标 `.ARW / .RAF / .NEF / .ORF / .RW2 / .CR3` 等筛选逻辑未变；文件名不再作为单张菜单文案，避免长 DxO 输出名造成的视觉割裂。UI 外观基线 4 项未包含打开的菜单，不受影响。

### 17.3 v0.41.0 版本/验证

- 版本 **0.41.0 (57)**；Info.plist/底栏 `v0.41`/README/NOTES/开发说明/使用说明同步；备份 `_backup/v0.40.0/`；自用版停止声明（§16）保持不变。
- 测试：`swift test` **23 tests, 0 failures**；`swift build -c release`、`./scripts/build_app.sh` 通过；`package_release.sh` 重新生成 `dist/FramePick-0.41.0-arm64.dmg`（ad-hoc，仍非公证）；GitHub 推送并发布 v0.41.0 Release。
- 回归说明：本机 `/tmp` 测试夹具在隔夜后被清理且外接盘未挂载，本轮无法重跑依赖真实 RAW 的六品牌 focus/UI 基线/非 Bayer 性能完整 CI；既有 22 项测试 + 新增 1 项测试全部通过，PureRAW 原文件交接实机链路已验证，UI 菜单改动为原生 SwiftUI contextMenu/CommandMenu + 编译通过；待挂载样片后可补跑 `ci_regression.sh`/UI 截图回归。无渲染/缓存/写队列逻辑改动。


---

## 18. v0.42.0（按需维护增量）：可信连拍分组 + 界面设置持久化 + 检查更新 + Canon 缩略图竞争缓解

### 18.1 可信连拍分组（默认开启，可在配置菜单关闭）

- 新 `BurstDetector.swift`：读取 ImageIO 容器元数据（EXIF `DateTimeOriginal` + `SubSecTimeOriginal`、Make/Model），按拍摄时间排序；同组条件：**相同相机 + 相邻拍摄时间 ≤1.5s + 相邻缩略图灰度相似度 ≥0.82 + 最大 12 张**；缺少拍摄时间/相机或缩略图不可用 → **不自动分组**（不再用 mtime 猜）；相似度用 16×16 灰度指纹平均绝对差，不引入第三方依赖。
- 新 `BurstCoordinator.swift`（@MainActor ObservableObject）：`groups`、`scanning`、`lastScanNote`、`canUndo`；`scan()` 对当前 `files` 异步检测（使用 ThumbnailService，无完整 RAW 解码）；`applyKeep(in:keep:)` 只对明确确认的组改旗标：保留一张 `.pick`、其余 `.reject`，**不改星级/颜色、不删除/不移动、不写 RAW**；记录每组打组前旗标快照，`undoLastGroupMark()` 恢复原旗标；关闭分组开关时清空 groups/undo。
- 新 `BurstReviewView.swift`（sheet）：逐组显示 `组 N · 张数 · 最大间隔s · 相似度%`，横向缩略图，**默认不预选保留张**，用户必须点选一张后点「保留所选，其余标为拒绝」并二次确认 NSAlert；有「重新扫描」「撤销上次连拍打组」「关闭」；空结果说明需要 EXIF 拍摄时间、相同相机和可比较缩略图；提示只改旗标、不删除。
- 入口：顶栏「照片」菜单 `连拍分组（EXIF 拍摄时间 + 画面相似度）→ 连拍分组审阅…`；菜单栏「照片」也新增同名入口。旧的按修改时间 mtime 的「保留当前其余拒绝/废纸篓」UI 入口已移除（旧方法/BurstGrouper 保留供历史测试，不再作为 UI 操作入口）；不自动删除或移废纸篓任何照片。
- 配置：`AppConfig.enableBurstGrouping` 默认 `true`；「配置」菜单 `✓ 启用连拍分组（EXIF + 相似度）` 可关闭/开启（关闭后菜单入口禁用，openBurstReview 提示去配置开启）；关闭后不会扫描/分组或改旗标。
- 单测：`testBurstDetectorUsesTimeCameraAndSimilarity`（同相机/时间近/相似图成组；缺 EXIF 日期不猜入组；不同画面拆分；相似度边界与数组比较）。
- **未实现/限制**：手工合并/拆分 UI 未做（当前安全策略是预览+人工选保留张+确认+撤销+可关闭，不做自动最佳/自动删除）；真实连拍样片校准（不同品牌阈值/连拍间隔/画面相似度）待挂载样片验证；当前没有真实样本验证过 1.5s/0.82 阈值，可能偏严/偏松，UI 会显示每组间隔与相似度供人工核对。

### 18.2 界面设置持久化 + 恢复默认

- `AppConfig` 新增 UI 字段（全部 `decodeIfPresent` 向后兼容旧 JSON）：`showHistogram/showExif/showFocusPoint/showSidebar/showFilmstrip/usmEnabled` 默认 true、`focusPeakingMode` 默认 0（0–3 clamp）、`enableBurstGrouping` true、`autoCheckUpdates` false。
- `AppState+Interface.swift`：`applyInterfaceSettingsFromConfig()` 在 AppState init 恢复上述 UI 状态；`interfaceFingerprint` + ContentView `.onChange` → `persistInterfaceSettings()` 在用户切换面板/EXIF/直方图/焦点/USM/峰值时保存到配置 JSON（下次启动不再恢复默认）；`resetInterfaceAndSettingsToDefaults()`（配置菜单「恢复默认界面与设置…」+ NSAlert 二次确认）：`AppConfigStore.resetToDefaults()` + 应用默认 UI + 清空连拍 groups + CacheLocation 内存模式 + toast；**不删除照片、XMP 评分/旗标/颜色或缓存文件**；配置导入后也 `applyInterfaceSettingsFromConfig()`。
- 注意：窗口尺寸仍按 AppConfig windowWidth/Height 仅用于新窗口默认（未实现拖动窗口实时保存）；`showFileManager`/`showXMPSync` 是临时 sheet，不作为启动时打开的界面状态保存；当前持久化的是面板/工具显示、直方图/EXIF/焦点/USM/峰值、默认筛选、缓存、窗口默认尺寸、连拍开关等设置。

### 18.3 GitHub 更新检查

- 新 `UpdateChecker.swift`（URLSession 无第三方依赖）：GET `https://api.github.com/repos/qigegugugu/FramePick/releases/latest`，语义版本比较 `isNewer`（去 v 前缀/按数字段，0.41.10 > 0.41.9），返回 latest tag/page；超时 12s；解析失败/非 2xx 抛错误。
- `AppState+Updates.swift`：`checkForUpdates(silent:)` 手动检查显示 `发现 FramePick 新版本 v…` NSAlert（打开下载页面 / 稍后）或 toast `已是最新版本`；失败 toast（自动检查静默失败不打扰）；`toggleAutoCheckUpdates()` 写入 AppConfig.autoCheckUpdates（默认 false）；bootstrap 若开启则延迟 2.5s 静默检查。
- 「配置」菜单：`✓ 启动时检查更新`、`检查更新…`。
- **范围**：只做“检查 + 打开 GitHub Release 下载页”，不自动下载/不自动替换 app（避免未签名/未公证包静默覆盖；也无需 Sparkle 等大依赖）。用户下载 DMG 后拖入 Applications 替换；之后如接入 Developer ID 公证可再考虑自动更新器。
- 单测：`testUpdateCheckerAndInterfaceConfigDefaultsAndLegacyDecode` 覆盖版本比较/默认值/旧 JSON 兼容/roundtrip/峰值 clamp；实际 GitHub 网络请求未在 XCTest 中跑（手动菜单检查依赖本机网络；本轮未实机验证网络响应）。

### 18.4 Canon RAW 文件夹卡顿/缩略图慢的缓解

- 线索：`Sources/CLibRaw/birdcull_raw.c` 的 `cb_extract_preview` 使用全局 `g_libraw_mutex` 串行化；主图 `fitPreview` 与胶片条缩略图（3 并发）都可能调用 LibRaw 内嵌预览提取；Canon CR3 的预览提取比 Fuji RAF 慢，打开文件夹时缩略图任务可能抢占/排在主图前，表现为“卡一小会才反应”。
- 本轮低风险缓解：
  1. `ThumbnailService.maxConcurrent` 3 → **2**（减少缩略图占用 LibRaw 全局锁的队列长度，让首张主图解码有机会更快进入）；
  2. `DecodeService.extractPreview` 增加线程安全 **4 项 LRU 预览字节缓存**（按 path，锁保护），让同一文件的缩略图与主图 fit/full 共用一次 LibRaw 预览提取，避免重复成本；不改变 RAW/解码结果，不改变缓存键/XMP。
- **未验证**：本机 `/tmp` RAW 样片已清理、外接盘未挂载，没有 Canon CR3 实拍样本可复测；以上是基于代码路径的低风险缓解，不保证完全解决，也未拿到 Canon vs Fuji 的 before/after 时间。需要用户/有样片时用 `YUZE_GPU_TIMING=1`/Instruments/记录打开文件夹与缩略图耗时验证；若仍慢，下一步可考虑 Canon 专用快速缩略图路径或按文件类型并行策略。

### 18.5 v0.42.0 验证 / 发布

- 版本 **0.42.0 (58)**；Info.plist/底栏 v0.42/README/NOTES/开发说明/使用说明同步；备份 `_backup/v0.41.0/`。
- 测试：`swift test` **25 tests, 0 failures**；`swift build -c release`、`build_app.sh`、`package_release.sh` 通过；DMG 已重新生成 `dist/FramePick-0.42.0-arm64.dmg`（ad-hoc 未公证）；GitHub 提交/推送/Release v0.42.0。
- 回归限制：`/tmp` 样片/外接盘未挂载，依赖真实 RAW/截图的完整 CI（六品牌 focus、UI 截图、非 Bayer 性能）跳过；无渲染解码逻辑之外的行为改变（仅预览 LRU 缓存与并发 2→2 变更）；PureRAW/已有 23→25 项测试均通过（含新加 burst/update/config 2 项）。


### 18.6 v0.42.1：长连拍支持（12 → 默认 500 张）

- 鸟拍 A1 20–30fps 长连拍可达几十上百张，原默认 maxSize 12 会强制拆组。v0.42.1 将 `BurstDetector.defaultMaxSize` 与 AppConfig 新增 `burstMaxSize` 默认 **500**（normalize clamp 2–2000，旧 JSON decodeIfPresent 默认 500）；BurstCoordinator.scan 使用配置值。
- BurstReviewView 缩略图横排由 HStack 改 LazyHStack，避免 100+ 张长组一次创建全部缩略图视图；检测仍按 EXIF 时间/相机/相邻相似度切组，长组只在超过安全上限时再切。
- 单测新增 70 张同相机 30fps 合成序列 → 1 组 70 张（maxSize 500）；`swift test` 25 全通过；版本 **0.42.1 (59)**；无分组算法/删除/写 RAW 行为变化。
- 说明：Canon CR3 副本测试可用于验证长组 UI/计数/撤销/内存与缩略图压力；副本 EXIF 完全相同会被判为同一组（相似度 1.0），不能替代真实连续拍摄的间隔/画面变化校准，也不验证 CR3 解码性能。未做手工合并/拆分 UI。


### 18.7 v0.42.2：真实奥之心连拍样片校准（阈值 0.75）+ 指纹并行预取

- 使用 `/Volumes/KIOXIA/2026.2.7深圳湾观鸟/`（用户提供的真实奥之心 OM-1MarkII 连拍文件夹，占位路径脱敏为外部样本）通过 `YUZE_AUTOTEST_BURST=1` 只读诊断（不写 XMP/不改文件）：lianpai1 37 张 → 1 组 37；lianpai2 92 → 1 组 92；lianpai3 37 → 1 组 37；lianpai5 224 → 1 组 224；lianpai7 263 → 2 组 145 + 118（两者 EXIF 时间相隔 9 秒，拆分正确）；lianpai9 154 → 1 组 154。
- **发现误拆**：lianpai6 81 张（09:49:10–12，连续）在阈值 0.82 时被拆成 5 组 + 9 张未分组；明细相邻相似度最低 0.761、全部同相机且间隔 ≤1s。lianpai8 64 张同样被拆成 2 组 + 4 张未分组（同一秒内画面变化）。将默认相似度阈值从 **0.82 下调到 0.75** 后：lianpai6 → 1 组 81 张（平均相似度 0.86），lianpai8 → 1 组 64 张（平均 0.92）；lianpai7 的 9 秒间隔仍正确分成两组。
- 全目录根（4830 张可读 ORF）0.75 阈值只读诊断：156 组、全部 4830 张入组、最大组 365 张；耗时 196.4s（串行指纹阶段）。样本来自同一观鸟行程，组间隔/画面需人工复核，不把它当作“零误分”证明。
- 性能：缩略图缓存键加入 maxPixel（burst 指纹用 64px 不再污染 filmstrip 360px 缓存）；BurstDetector 并发预取指纹（ThumbnailService 仍限 2 并发）；lianpai5 224 张从 10.18s 降到 7.16s；lianpai6 81 张 1.80s→1.38s；lianpai8 64 张 1.19s→0.80s。4830 张全目录未重跑并行后总时长，预计约减半但仍是分钟级；大文件夹扫描应为后台进度任务、不要当秒级操作。
- 单测更新默认阈值 0.75 断言；25 tests 通过；版本 0.42.2 (60)；旧 mtime 路径不用于 UI；Canon CR3 未在本轮挂载卷中找到（find /Volumes/KIOXIA -maxdepth 3 -iname '*.cr3' 无结果），Canon 实拍性能与连拍阈值仍待验证；副本压力法见 NOTES/对话记录，不作为真实连拍校准。


### 18.8 v0.42.3：连拍指纹 ImageIO 快速并行路径（基础使用响应）

- 真实 OM 复核后新增 `BurstDetector.fastFingerprint(for:)`：只用 ImageIO 嵌入 64px 缩略图 + 指纹，不进入 LibRaw 全局预览锁；`detect` 并发 task group 优先用该路径，失败才回退 ThumbnailService（LibRaw，最多 2 并发）。无文件修改/无 XMP 写入；分组阈值仍 0.75，lianpai6/8 结果不变（均 1 组）。
- 回测（真实 KIOXIA OM 样本，冷/热缓存有波动）：lianpai5 224 张 7.16s→3.34s（同一轮热缓存）；lianpai6 冷启动 9.09s（比之前 1.38s 慢，首次外接盘随机读/ImageIO 冷路径），lianpai8 1.70s（之前 0.80s）；结果分组一致、平均相似度一致（0.86/0.92/0.95）。因此快速路径并非所有场景都更快，保留缩略图回退；基础使用仍需后台可取消扫描（当前只有 sheet 进度，未实现取消按钮）与巨大的 4830 张目录分钟级等待预期。
- 25 tests 通过；版本 0.42.3 (61)；README/使用说明维持 0.75 阈值说明；备份 _backup/v0.42.2/。


### 18.9 v0.42.4：连拍扫描默认关闭（opt-in）

- 大多数用户不是拍鸟/连拍用户；将 `AppConfig.enableBurstGrouping` 默认从 `true` 改为 **`false`**，旧 JSON 缺字段也默认 false；用户显式导出的 true 仍保留（配置菜单手动开关）。
- 默认启动不扫描连拍、不计算指纹；“照片 → 连拍分组审阅…”在未开启时禁用并提示去「配置」菜单开启 `启用连拍分组（EXIF + 相似度）`。开启后仍为 v0.42.3 的可信检测/上限 500/阈值 0.75/人工确认/撤销行为。
- 单测默认断言更新为 false（legacy/默认均 false；显式配置 true 仍可 roundtrip）；版本 **0.42.4 (62)**，打包 GitHub Release；备份 `_backup/v0.42.3/`。


---

## 19. v1.0.1 大版本整合（GitHub 版本清理）

- 对外版本策略：GitHub Releases 仅保留大版本。最初公开版原 v0.40.0 重命名为 **v1.0.0**（保留原 DMG 资产与历史构建）；本轮本地累积的全部优化整合为 **v1.0.1**（内部构建 64）；v0.41.0、v0.42.0–v0.42.4 的 Release 与标签清理。以后小调整只在本地累计并递增内部 CFBundleVersion，不单独上传 Release；只有功能/结构达到新的大版本时再上传并更新外部版本号。
- v1.0.1 包含：DxO PureRAW 原文件/副本交接、可选可信连拍分组（默认关闭，500 张，阈值 0.75，人工确认+撤销）、界面设置持久化/恢复默认、更新检查、RAF 高质量优先直出/预取、Bayer 稳定 zoom 直出 full/空闲 full 预取、放大切图跟随对焦点（预取+首个绘制同帧定位，无迟到跳动）、对比模式按原图比例缩放/鼠标拖动与双指平移修复、EV/对比按钮扩大与边界反馈、新建文件夹自动聚焦、常用快捷键与 ⌘/ 快捷键说明。
- 版本：Info.plist 1.0.1 / 64；底栏 v1.0.1 (64)。测试：25 XCTest 通过、build_app/package_release 通过。DMG `dist/FramePick-1.0.1-arm64.dmg`（ad-hoc 未公证）。


### 版本号修正：v2.0.0 → v1.0.1
- 维护者确认允许 1.0.x 小版本：本次整合版外部版本定为 **v1.0.1**，内部构建 **64**；GitHub 原 v2.0.0 Release 重命名为 v1.0.1 并替换 DMG 资产，最初公开版仍为 v1.0.0。策略：有明确价值的批次可发 1.0.x；极小调整只累计内部构建号，不单独发版、不随意 bump 外部版本。
