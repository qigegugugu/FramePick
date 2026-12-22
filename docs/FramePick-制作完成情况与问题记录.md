# FramePick 制作、完成情况与问题记录

- 项目：FramePick — macOS 本地 RAW 选片 / 浏览软件
- 仓库：https://github.com/qigegugugu/FramePick
- 当前本地版本：**v1.0.1（内部构建 65）**
- 平台：macOS 14+，Apple Silicon（arm64），SwiftPM / SwiftUI / AppKit / Metal / CoreImage / LibRaw
- 记录日期：2026-12-22

> 说明：GitHub 已发布的 v1.0.1 是 build 65；本记录编写时，工作区里还包含之后完成的 UI 设计收敛（P0/P1/P2 与一致性收尾）本地改动，尚未 commit / push / 上传。因此“已发布内容”和“本地最新验证内容”在文中分开标注。

---

## 1. 当前结论

FramePick 的本地自用版结构已完成并可构建、测试、打包：

- Swift 版本、27+ XCTest、selftest、UI 截图回归脚本、DMG 打包脚本和发布说明均具备；
- 当前本地测试结果：`swift test` **28 tests, 0 failures**；
- `swift build -c release`、`./scripts/build_app.sh` 通过；
- 最新本地 UI 收敛后的截图回归：已归档的 P0/P1/P2 用例全部 PASS（旧 4 个 `/tmp` fixture 缺失时显式 skip）；
- 公开发布包仍是 **ad-hoc 签名、未公证**；支持 macOS 14+ Apple Silicon，不含 Intel 通用二进制；
- 核心数据安全原则成立：**不改写 RAW/JPEG 原文件，评分/旗标/颜色只写同名 XMP sidecar，移动/删除有确认，未知 XMP 字段保留**；
- 已知长项：线性 DNG 最终纹理较慢（Apple 引擎路径），Nikon AF 近似网格、Fuji 面框、非 Sony 竖拍等仍缺实机校准；物理鼠标点击/拖拽类 UI 操作没有自动化 XCUITest 覆盖。

---

## 2. 制作过程时间线

### 2.1 初始公开版（原 v0.40.0 → 现 v1.0.0）

- 完成 SwiftPM 工程、SwiftUI 主界面、AppKit 画布、Metal / CoreImage 显示管线、LibRaw C 封装；
- 自带 LibRaw / libomp / libjpeg-turbo / lcms2 与 ExifTool 13.55，打包时自动内置并改写 `@rpath`；
- 支持 Sony / Canon / Nikon / Fujifilm / OM System / Panasonic 等相机 RAW；支持 JPEG / HEIC / DNG；
- 实现目录树、胶片条、EXIF 浮层、RGB 直方图、对焦点、缩放、星级 / 旗标 / 颜色选片、XMP sidecar 写入与冲突处理、文件管理、撤销；
- 此版本后来保留并重命名为 **v1.0.0** 作为首个公开版（原 DMG 资产未变）。

### 2.2 v0.41.0：DxO PureRAW 交接

- 缩略图右键 / 照片菜单增加“发送到 DxO PureRAW”；
- 支持“原文件”或“副本（原片不动）”两种交接；
- 副本写入 `~/Pictures/FramePick Handoff/handoff-<时间>-<ID>/`，只复制 RAW，不复制 XMP，可用配置自定义根目录；
- 支持当前照片或所有 Pick 照片；自动查找 PureRAW 6+；PureRAW 不支持的文件 / XMP 自动跳过；
- PureRAW 没有公开 CLI，FramePick 只负责把文件列表交给它，用户需在 PureRAW 窗口确认并开始处理。

### 2.3 v0.42.0–v0.42.4：按需维护增量

- **可信连拍分组**：按 EXIF 时间 + 相机 + 画面相似度分组；人工勾选保留张并二次确认后，仅把其余照片标为 XMP Reject，可撤销；不删除、不移动、不改星级 / 颜色；默认 **关闭（opt-in）**；
- **界面设置持久化 / 恢复默认**、**GitHub 更新检查**；
- **Canon 文件夹打开卡顿缓解**：缩略图并发降低、LibRaw 预览字节 LRU 缓存，减少与主图解码竞争；尚未用真实 CR3 实测；
- **连拍检测校准**：真实 OM-1MarkII 样片测试，默认相似度阈值定为 **0.75**，默认最大分组 **500 张**，支持长连拍；
- **v0.42.3 / 0.42.4**：ImageIO 64px 快速并行指纹；连拍分组默认关闭（避免误认为自动执行）；
- 后来用户决定精简 GitHub 版本：v0.41 / v0.42.0–v0.42.4 的 Release 与标签已删除并合并。

### 2.4 v1.0.1：大版本整合

- GitHub 只保留大版本：`v1.0.0`（首个公开版）与 `v1.0.1`（当前整合版）；
- 中间曾在一次发布中误标为 v2.0.0，后按用户要求重命名为 **v1.0.1** 并替换资产；
- 该版本累积了：
  - DxO PureRAW 交接；
  - 可选连拍分组（默认关闭，500 张 / 0.75 / 人工确认+撤销）；
  - UI 设置持久化与恢复默认；
  - GitHub 更新检查（启动默认开启，不静默替换 app）；
  - RAF 高质量优先直出、相邻预取、Bayer 稳定 zoom 直出 full、空闲 full 预取；
  - 放大切图跟随对焦点、无延迟跳动；
  - 对比模式按原图像素缩放、100% 按钮、鼠标/双指平移修复；
  - EV/对比按钮大命中区与边界反馈；
  - 新建文件夹自动聚焦；
  - 新快捷键与 `⌘/` 应用内快捷键说明；
- v1.0.1 第一次发布为 build 64；之后按用户要求“仍保持 1.0.1”重新上传为 **build 65**，主要改动是 `autoCheckUpdates` 默认改为开启；
- 当前 GitHub 最新 Release 为 v1.0.1（build 65）。

### 2.5 本地 UI 设计收敛（尚未上传）

在 v1.0.1 build 65 之后，按照“最小改动、分批落地”的方式完成了本地 UI 降噪与组件收口：

- **P0 纯视觉降噪**：Theme Token、`RatingView`（缩略图单星+数字、底栏 5 星）、`StatusBadge`、`SelectionBadge`；取消默认绿色就绪状态点；当前图/对比选中/多选/键盘焦点四层状态分离；目录选中改 raised + 中性亮边；近似网格标签改中性胶囊 + warning 图标；小字亮度 / 字号提高；
- **P1 组件一致性**：`FrameButtonStyle`（28px、6px 圆角、图标 28×28 命中区）、`ZoomSegmentedControl`（raised 底 + 1px hairline + 内部分隔）、`OverlayCard`（12px padding、6px radius、hairline、raised、轻阴影）、`FocusOverlayLayout`；对焦框改白 1.5px + 深 3px 外描边，默认 0.75 opacity，hover / F 提升至 1.0，120ms 淡回；EXIF / 直方图 / Compare / Burst / XMP / Shortcuts / FileManagement / ColorPolicyView 卡片迁移统一风格；底栏 −/+ 改 28×28 命中区；顶栏仅“退出对比”使用浅灰 primary；
- **P2 画布与 toast**：`CanvasGeometry` 抽出安全边距（`clamp(窗口宽×1.5%,12,20)` px），`fitRatio` / `updateImageLayer` / `fitImageRect` / `fullImageRect` / `focusPointOverlay` 共用 availableRect；`FrameToast` 固定顶栏下方安全区（最大 480px、避开 EXIF/直方图、info/success 3.2s、error 6s+关闭）；文档明确 RustDesk / 系统悬浮标签属于 macOS 外部提示，不属于 FramePick toast；
- **最后一轮一致性收尾**：`ratingEmpty #4A5260` 空星统一灰，只有已评星 / 数字使用 `#E5B04C`；CompareView 删除文本星改用只读 `RatingView(.footer)`；弹窗 primary 统一 `#DDE3EC` + 深字，取消 / 关闭 / 上级 / 切换目录 / 新建文件夹改中性 secondary；`folderIcon #7F9BB6` 仅限文件夹 glyph；清理普通按钮 / 链接 / 选中的亮蓝；弹窗辅助文字 ≥10.5px、`textSecondary` 高对比；
- **当前验证**：`swift test` **28 tests, 0 failures**；新截图与 Pillow 颜色抽检通过；详见本文件第 7 节。

---

## 3. 已完成功能清单

### 浏览与渲染

- 支持 RAW：Sony ARW、Canon CR3（未实机充分验证）、Nikon NEF、Fujifilm RAF、OM System ORF、Panasonic RW2、DNG 等；
- Bayer RAW 走 Metal GPU 管线，快速切图跳过过期渲染；
- 非 Bayer RAW（RAF / 线性 DNG）预览先行，后台升级 Apple RAW 最终纹理；
- 100% / 适应窗口、滚轮 / 捏合缩放、放大拖动平移、Z 键切换、双击画面切换；
- 高质量优先设置（默认开启）：RAF fit/zoom 直出最终 Apple RAW、相邻预取；Bayer 稳定 zoom 直出 full；空闲时内存允许（≥16GB）才预取下一张 full；
- 显示辅助：EV（±3.00）、对比度（−5…+5）、USM、对焦点、焦点峰值、RGB 直方图、高光/暗部剪切；
- 对焦点读取：Sony / Canon / Nikon / Fujifilm / OM System / Panasonic 横拍样本；Nikon AFPointsUsed 为近似网格并有 UI 标注、首次提醒、配置可关闭；
- 对焦框支持放大切图跟随：缓存焦点 / 预取后在首帧居中；未缓存时以图像中心，不迟到跳动；配置可关闭。

### 选片与数据

- 星级 0–5、旗标 P/X/U、颜色 R/Y/G/B/V；组合筛选；
- 只写同名 `.xmp` sidecar；`xmp:Rating` / `xmp:Label` / `xmpDM:pick`；
- 保留未知 XMP 字段；串行合并写队列（250ms debounce），退出 flush；冲突需二次确认；
- 移动 / 重命名 / 废纸篓操作确认、`⌘Z` 撤销、原路径占用/废纸篓不可达明确提示，不覆盖；
- 应用内 XMP 同步助手（读回 / 写入）、文件管理面板、独立工作目录、拖拽复制/移动确认、进度取消；
- 连拍对比：自动 6 张或手动多选（最多 9 张）；同步缩放/平移、按原图像素比例、100% 按钮；鼠标拖动任意 pane 全部跟随；双指滚动平移；`+/-/Z` 对比键不作用到背景大图；
- 连拍分组审阅：人工选保留 + 确认 + 撤销，仅改 XMP 旗标；默认关闭；
- DxO PureRAW 原文件 / 副本交接；
- 新建文件夹自动聚焦；
- 快捷键：方向键 / Space、Z、+/-、0–5、P/X/U、R/Y/G/B/V、[ ] 曝光、, . 对比、M/I/H/F/L/T/C、⌘A、⌘O、⌘Z、⌘/ 快捷键说明等。

### 工程与体验

- GitHub 更新检查（启动默认开启；提示打开下载页，不自动下载/静默替换；可关闭）；
- 界面设置持久化与恢复默认；
- 可导出/导入 JSON 配置；内存缓存 / 全局缓存 / 项目缓存策略；
- 快捷键说明窗口（分类、鼠标、面板说明）；
- 内存/性能考虑：缩略图并发、预览 LRU、相邻预取、过期任务取消、全屏纹理显存保护等；
- 设计 Token 与基础组件统一（`AppTheme`、`RatingView`、`StatusBadge`、`SelectionBadge`、`FrameButtonStyle`、`ZoomSegmentedControl`、`OverlayCard`、`FrameToast`、`FocusOverlayLayout`、`CanvasGeometry`）。

---

## 4. 主要问题、原因与处理记录

| 问题 | 原因 | 处理 / 结果 | 状态 |
|---|---|---|---|
| RAF 初始 JPEG 占位切换最终 RAW 时闪烁、体验不像 FRV | 非 Bayer 需要 Apple RAW 最终纹理，原来的占位/低清中间图先显示再替换 | 高质量优先模式：RAF fit/zoom 直出最终 Apple RAW；邻居预取；`preferFinalNonBayer` 默认开启 | 已处理；RAF full 仍有 0.9–5.3s 波动 |
| 线性 DNG 最终纹理慢，约 4.5–5.2s | Apple 线性 DNG 引擎路径开销；不是死锁 | 保留约 110–150ms 的预览占位，期间可继续操作；不假装修好 | 已知限制 |
| Bayer 放大切图先显示预览再变清 | 快速翻页时为 2560 预览，停了后再 full | 停稳 500ms 后内存允许（≥16GB）预取相邻 full；稳定 zoom 直接 full GPU；快速翻页保持预览 | 已处理；未单独系统性测时 |
| 切图时焦点“跳一下”才到对焦点 | 切图先清空 focusPoint，约 100ms 后 ExifTool 异步读到焦点再次居中 | 切图前读 FocusService 缓存；对焦点和像素同帧发布；缓存不命中则 viewport 居中图像中心，焦点后到也不二次移动；停稳后预取邻居焦点 | 已处理 |
| 对比视图 `+/-` 作用到背后大图 | CompareOverlay 叠加在 PhotoNSView 上，背景 key monitor 抢了缩放键 | compareActive 时背景不处理缩放键；CompareOverlay 本地键盘监听 `+/-/Z`，只有对比缩放改变 | 已处理 |
| 对比视图百分比 596% / 初始 45300% | 596% 是 1.25^8 且上限 800%；45300% 是首次渲染时原图尺寸尚未加载，用 1×1 fallback 计算 fitRatio | 上限改 400%；以原图像素为 100% 语义并加 100% 按钮；图像尺寸未到时显示 “—”，不显示假比例 | 已处理；对照 v1.0.1 后续本地改动 |
| 对比视图拖动 / 双指平移不生效 | 外层 ScrollView 吞掉拖拽与 scrollWheel；手势附着位置不对 | 移除 ScrollView；每格 highPriorityGesture DragGesture；共享 pan；新增 scrollWheel local monitor 让双指滚动平移；pan 边界按单格宽高计算；拖动 / 捏合后 clamp | 已处理 |
| 缩略图成排“微缩红绿灯” | 蓝选中框 + 绿点 + 黄星标 + 黄对比角标同时竞争语义 | P0：单星+数字、状态默认不显示绿点、当前图亮白边、对比选中深色底白✓、多选细边、键盘焦点才蓝；用户 XMP 绿色颜色标签仍保留（数据） | 已处理（本地 UI 收敛） |
| 蓝色过载、按钮主次不分 | 导航、选中、主按钮、链接都使用 accentColor；弹窗使用 `.borderedProminent` | 蓝色只给键盘焦点 / 当前工作区小标识；普通主操作统一浅灰 `#DDE3EC` + 深字；弹窗取消/关闭/切换目录/新建文件夹中性 secondary；`folderIcon #7F9BB6` 只给文件夹 glyph | 已处理（本地 UI 收敛） |
| 空星误显示琥珀色 / 与底栏星级两套 | CompareView 原来用文本 `★/☆` 并整行琥珀色；RatingView 空星用低透明 textSecondary | `ratingEmpty #4A5260`；Compare 改只读 `RatingView(.footer, starSize:10)` 并允许 `allowsHitTesting(false)`；底栏/Compare 同源 `state.rating(for:)`；Pillow 抽检通过 | 已处理（本地） |
| 弹窗说明字太小太暗 | 旧字体 9–10pt、white.opacity 0.3–0.55 | 文件管理 / 文件夹选择器路径、底部说明改 `Fonts.hint`(≥10.5) + `textSecondary`；EXIF 标签 / 底栏快捷键同样增大变亮 | 已处理（本地） |
| 直方图 / EXIF 卡片贴边 | 内边距偏小，直方图绘图区 7px、字号 7–8px | `OverlayCard` 12px padding、6px radius、hairline、轻阴影；直方图绘图区 inset 10px、字号 9px；外部尺寸 200×108；剪切标签不贴边；长文件名单行中间截断 + tooltip | 已处理（本地） |
| 顶栏 / 缩放组控件像散落按钮 | 按钮高度、圆角、内边距不统一，缩放控件没有分组边界 | `FrameButtonStyle` 28px/6px；`ZoomSegmentedControl` 共用 raised 底+1px hairline+内部分隔；普通模式无常驻 primary；对比模式仅“退出对比”浅灰 primary | 已处理（本地） |
| 对焦框黄色和星标/提示语义冲突 | 对焦框用琥珀黄，近似网格标签暖黄胶囊 | 对焦框白 1.5px + 深 3px 外描边；默认 opacity 0.75，画布 hover / F / 进入焦点区 1.0，120ms 淡回；近似标签中性胶囊+warning 图标；无 AF 不绘制 | 已处理（本地） |
| 焦点框和 fit 安全边距后可能错位 | 画布几何和 overlay 各自计算 | 抽 `CanvasGeometry` 与 `FocusOverlayLayout`；`fitRatio`/origin/availableRect 共用；fit/zoom 映射和无 AF 单测；`PhotoCanvasView` 的 fit/zoom 公式未改 | 已处理（本地，28 tests） |
| 系统浮层像 FramePick toast、压住照片 | RustDesk 等系统通知属于 macOS 外部提示；应用自身 toast 也压在顶部 | 文档明确外部提示边界；`FrameToast` 固定顶栏下安全区，最大宽 480，左右避让 EXIF/直方图；info/success 3.2s，error 6s+手动关闭 | 已处理（本地） |
| 更新提示别人看不到 | v1.0.1 初始 build 的 `autoCheckUpdates` 默认关闭；旧 v1.0.0 无更新检查 | 默认开启（新安装/缺字段配置）；仍需用户显式关闭才不发请求；旧用户需升级到新 build | 已处理（build 65 重传） |
| XMP 误写 / 覆盖 / 删除风险 | 原片与 sidecar 必须分离，未知字段不能丢 | 串行写队列、只改受管字段、未知字段保留、冲突二次确认、删除/移动确认、撤销；从不写 RAW / JPEG | 已通过测试与自检；日常仍建议备份 |
| Gatekeeper 拦截、签名 | 公开 DMG 为 ad-hoc 签名，未用 Developer ID 公证 | 文档说明右键打开 / 隐私与安全性仍要打开；构建脚本支持 `FRAMEPICK_CODESIGN_IDENTITY` / `FRAMEPICK_NOTARY_PROFILE` | 未解决（需用户 Apple 开发者账号） |
| 物理 UI 点击自动化无法做 | 当前环境辅助功能/模拟点击不可用，不绕过系统权限 | 采用动作级 selftest + UI 外观截图基线 + `scripts/ui_click_manual_checklist.md`；不宣称有 XCUITest 覆盖 | 长期边界 |
| Canon CR3 性能优化没实机验证 | 没有可用的 Canon CR3 样片 | 只做了 ThumbnailService 并发 3→2 + 预览字节 LRU；不宣称彻底解决 | 待真机样本 |
| Nikon AF 近似网格 / Fuji 面框 / 非 Sony 竖拍缺样本 | 这些相机元数据 / 机型网格未进行实拍校准 | UI 明确显示“近似网格 · 未实拍校准”与 `焦点≈`；首次提醒；配置可关闭；不伪造通过 | 待实拍校准 |
| PureRAW 真实 RAW / copy 模式 live 导入未充分验证 | 目前只验证过 original 路径（placeholder invalid ARW）；DxO 无 CLI | 保留功能；文档说明只传递文件列表、不自动开始处理；副本目录不自动清理 | 待实机验证 |
| 旧截图 fixture 缺失 | `/tmp/yuze_fm`、`/tmp/yuze_marks`、`/tmp/yuze_fast6` 不在 | 脚本显式 skip，不伪造 PASS；2T 素材用例已成功采集 | 正常跳过 |

---

## 5. UI 设计收敛记录

设计目标：保留专业暗房/摄影工具气质，照片优先，低饱和控件，不做 AI SaaS 模板；不改核心工作流。

### 5.1 最终 Token / 组件

- `AppTheme.swift`：中性 6 阶（canvas `#0B0D10`、app `#111419`、raised `#171B22`、hairline `#2A303A`、textSecondary `#9AA4B2`、textPrimary `#E7EBF0`）；rating `#E5B04C`；ratingEmpty `#4A5260`；focusFrame `#F2F5F8` / focusFrameUnder `#080A0D`；folderIcon `#7F9BB6`；primary `#DDE3EC` / hover `#EEF2F7` / pressed `#C8D0DB`；warning、danger、success 等；
- 字号三档：主 13/18 Semibold、次 11.5/16 Medium、提示 10.5/14 Regular；数字 `monospacedDigit()`；
- 圆角 4/6/8；卡片 12px padding；紧凑间距 6–8；阴影只用于浮层（轻阴影，不用大范围模糊/玻璃）；
- 组件：`RatingView`（compact 单星+数字 / footer 5 星）、`StatusBadge`（默认不显示就绪点）、`SelectionBadge`（深底+白✓）、`FrameButtonStyle`、`ZoomSegmentedControl`、`OverlayCard`、`FrameToast`、`FocusOverlayLayout`、`CanvasGeometry`。

### 5.2 四层状态

- 当前图：1.5px 亮白边 + raised 表面，不加蓝底边；
- 对比选中：右上深色底托 + 白✓（16×16，不额外整圈亮边）；
- 多选：1px 中性亮边；
- 键盘焦点：2px `#4C8DFF` 蓝环 + offset，仅键盘导航 / 当前工作区小标识使用蓝色；
- 普通按钮、目录选中、缩略图、弹窗链接均不再使用高饱和蓝。

---

## 6. 工程结构与关键文件

```text
Sources/FramePick/
  AppState*.swift            应用状态、接口持久化、自检、更新、PureRAW
  ContentView*.swift         主界面、顶栏、侧栏、胶片条、底栏
  CompareView.swift          对比网格、缩放/平移、键盘
  PhotoCanvasView.swift      AppKit 画布、fit/zoom 几何、焦点/叠加
  DecodeService.swift        RAW/JPEG 解码、缓存、任务调度
  AppleRawRenderer.swift     Apple RAW 回退管线
  GPURawRenderer.swift       Bayer Metal GPU 管线
  FocusService.swift         相机 AF 元数据 + 缓存
  XMP*.swift                 XMP 读取/写入/同步/冲突
  DxOPureRawHandoff.swift    DxO PureRAW 文件交接
  FrameToast.swift / AppTheme.swift / RatingView.swift / ...
  CanvasGeometry.swift       画布安全边距与共享 fitRatio
  FocusOverlayLayout.swift   归一化焦点的纯映射
Resources/                   Info.plist、内置 ExifTool、图标
Tests/FramePickTests/        XCTest（当前 28 项）
scripts/                     构建、打包、回归、性能、检查脚本
docs/                        使用说明、开发说明、UI 设计收敛、UI 基线与历史
```

常用脚本：

- `scripts/build_app.sh` — 构建自包含 `build/FramePick.app`，拷贝 native 库并 ad-hoc 签名；
- `scripts/package_release.sh` — 生成 `dist/FramePick-<版本>-arm64.dmg` + `.sha256`；
- `scripts/ci_regression.sh` / `ui_regression.sh` / `ui_click_regression.sh` — 回归；
- `scripts/perf_nonbayer.sh` / `perf_10k_scan.sh` — 性能抽样；
- `scripts/check_compare_rating.py` — Compare 星级颜色 Pillow 抽检。

---

## 7. 验证记录

### 7.1 单元测试与构建

```bash
cd "…/02_编程/mac-bird-cull"
swift build -c release
swift test
./scripts/build_app.sh
```

当前结果：

- `swift build -c release`：通过；
- `swift test`：**28 tests, 0 failures**；
- `./scripts/build_app.sh`：通过；
- 新增测试覆盖：
  - CanvasGeometry 1024×700 / 1280×800 / 1440×900 的 availableRect、fitRatio、fit rect 安全区；
  - FocusOverlayLayout fit/zoom 归一化映射、tiny clamp、无 AF（nil）、`CGRect.zero` 返回 nil；
  - 原有配置、连拍、XMP、CompareLayout、焦点跟随等 27 项全部保留通过。

### 7.2 截图回归（2T 固态素材）

素材路径（不在仓库中分发，私人照片）：

- `/Volumes/2T固态/2025.5.1贵州`
- `/Volumes/2T固态/2026.9.6观鸟/1`
- `/Volumes/2T固态/2026.11.5观鸟/1`

已采集并归档的 P1/P2 基线：

- `docs/ui-baseline/p1-cards-exif-histogram-1280x800.png`
- `docs/ui-baseline/p1-cards-exif-histogram-1024x700.png`
- `docs/ui-baseline/p1-topbar-normal.png`
- `docs/ui-baseline/p1-topbar-compare.png`
- `docs/ui-baseline/p1-focus-frame-light.png`
- `docs/ui-baseline/p1-focus-frame-dark.png`
- `docs/ui-baseline/p2-canvas-safe-fit.png`
- `docs/ui-baseline/p2-toast-info.png`
- `docs/ui-baseline/p2-toast-error.png`
- `docs/ui-baseline/p1-compare-rating-states.png`
- `docs/ui-baseline/p1-folderpicker-neutral.png`
- `docs/ui-baseline/p1-filemanager-neutral.png`
- `docs/ui-baseline/p1-focus-align-fit.png`
- `docs/ui-baseline/p1-focus-align-zoom.png`

另保留旧基线：`filemanager.png`、`folderpicker.png`、`xmpsync.png`、`compare6.png`；旧 `p1-topbar-compare` 存档于 `docs/ui-baseline-archive/p1-topbar-compare-pre-rating-gray.png`。

回归结果：

- 最近一次 `FRAMEPICK_UI_OUT=/tmp/framepick-ui-final-verify bash scripts/ui_regression.sh`：**rc=0**；14 个已归档截图全部 PASS；
- 旧 4 个 fixture `/tmp/yuze_fm`、`/tmp/yuze_marks`、`/tmp/yuze_fast6` 缺失，脚本显式 skip，不伪造通过；
- 对比评分 Pillow 抽检：card0 `amber_px=0, gray_px=574 PASS`；card1–5 逐张存在 amber 且空星灰存在；整体 `compare rating colors PASS`；
- `p1-focus-align-zoom.png` 为 100% 裁切状态，截图中该视野没有焦点框；fit/zoom 归一化对齐由单测覆盖，fit 截图可见对焦框。

### 7.3 已验证的自检 / 功能回归

已有脚本化 selftest 环境变量包括：

- `YUZE_AUTOTEST_BURST=1`、`YUZE_AUTOTEST_BURST_DETAIL=1`、`YUZE_BURST_MIN_SIM`、`YUZE_BURST_MAX_GAP`；
- `YUZE_AUTOTEST_FULLRAW=1`、`YUZE_AUTOTEST_ZOOM=1`、`YUZE_AUTOTEST_ZOOM_ONLY=1`；
- `YUZE_AUTOTEST_FOCUS=1` / `YUZE_FOCUS_NO_SYSTEM=1`；
- `YUZE_AUTOTEST_REVISIT=1`、`YUZE_AUTOTEST_XMP_CONFLICT=1`、`YUZE_AUTOTEST_PURERAW=original`；
- `YUZE_TEST_TOAST=1|error`（截图测试钩子，不设置时无行为）；
- `YUZE_START_COMPARE=1` / `YUZE_START_COMPARE_INDICES`、`YUZE_ZOOM_START=actual` 等调试 / 截图钩子。

---

## 8. 版本与发布状态

### 8.1 GitHub

- 仓库：https://github.com/qigegugugu/FramePick
- 目前只保留两个 Release：
  - **v1.0.0** — 首个公开版（原 v0.40.0 构建，资产保持原样；SHA256 `8f1fbafe0b668d360f00a3b02d2283670a77389f6cb6e8d53ff80eaf14f376c0`）
  - **v1.0.1** — 当前整合版（内部 build 65；Latest；SHA256 `cefb953fd746f5af2efce8bc46e734090a9c9d6f1b5ecff9469b80fb23f2addb`）
- 已删除中间 Release / 标签：v0.41.0、v0.42.0–v0.42.4 及旧 v0.40.0 标签。
- 版本规则（用户约定）：
  - 平时小调整只在本地累计，可递增内部 `CFBundleVersion`（build），不随机上传；
  - 用户明确要求上传时，通常在当前外部版本末尾 +0.0.1；若用户指定保持版本，则以指示为准；
  - 外部版本保持简洁，GitHub 只保留有明确价值的大/小版本，不再逐次小修刷版本号；
  - 当前外部版本 1.0.1 / build 65；本次 UI 设计收敛本地改动尚未上传，所以下次如按要求上传，将按约定成为下一版本（除非用户指定仍用 1.0.1）。

### 8.2 资产与验证缺口

- 本次本地 UI 收敛后的 28 tests / 截图 / 新组件未 commit / push / 上传 GitHub；
- 仓库 `main` 可能在早于本轮 UI 改动的提交上；本地工作区有未提交改动；
- 发布时仍需 `scripts/package_release.sh` 重新构建 DMG 并替换 GitHub Release 资产；
- DMG 为 ad-hoc 签名、未公证，首次打开可能需系统“仍要打开”。

---

## 9. 已知限制 / 未完成

- **Developer ID 签名 / 公证**：需要用户 Apple 开发者账号；当前只支持 ad-hoc。
- **平台**：macOS 14+、Apple Silicon arm64；Universal / Intel 未验证。
- **线性 DNG**：最终纹理约 4.5–5.2s（Apple 引擎限制）；RAF full 实测波动 0.9–5.3s；
- **相机校准缺口**：Nikon AFPointsUsed 为近似网格；Fuji 面框、非 Sony 竖拍缺实拍样本；Canon CR3 文件夹打开卡顿缓解未用真 CR3 实测；
- **PureRAW**：真实 RAW 原路径验证有限，copy 模式 live 导入未充分验证；不自动触发处理；副本不会自动清理；
- **UI 点击自动化**：物理点击 / 拖拽类流程没有 XCUITest；靠 selftest + 截图基线 + 手动 checklist；系统权限不允许时不绕过；
- **旧截图 fixture**：旧 4 张 `/tmp` fixture 缺失时跳过；完整旧基线回归需准备对应样片；
- **性能基准**：真实 10k 缩略图吞吐基准、部分冷热缓存性能仍有波动，不能承诺统一速度；
- **本地 UI 收敛未发布**：需要下次上传时决定是否纳入外部版本并重新截图/打包；
- **系统通知**：RustDesk / macOS 系统悬浮标签是外部提示（假设），FramePick 不拦截不改造；普通使用中可能仍遮挡画面，需由用户在系统层关闭。

---

## 10. 数据安全边界

1. **从不写 RAW / JPEG / HEIC 原文件**；
2. 评级 / 旗标 / 颜色 / XMP 只写同目录同名 `.xmp` sidecar；
3. 未知 XMP 字段保留，写入串行合并队列，退出 flush；冲突必须用户二次确认；
4. 移动 / 重命名 / 移入废纸篓都要确认，可撤销；不覆盖已有文件；
5. 缓存可只内存 / 全局缓存 / 项目 `.framepick-cache`，不自动写照片目录（除非用户选项目缓存）；
6. 外部系统通知不伪装成 FramePick 自身 toast；FramePick toast 固定顶栏下安全区。

---

## 11. 相关文档

- [README.md](../README.md) — 项目主页、功能、安装、构建、已知限制
- [docs/FramePick-使用说明.md](FramePick-使用说明.md) — 操作说明、快捷键、数据安全
- [docs/FramePick-开发情况说明.md](FramePick-开发情况说明.md) — 长期开发记录与版本历史（§16–§19）
- [docs/UI-设计收敛-v2.0.md](UI-设计收敛-v2.0.md) — 四决策、验收清单、P0/P1/P2 规范与施工记录
- [docs/分发工程化.md](分发工程化.md) — 构建与发布脚本
- [NOTES.md](../NOTES.md) — 本地逐次构建、自检与问题日志
- [docs/ui-baseline/](ui-baseline/) — UI 截图基线
- [scripts/check_compare_rating.py](../scripts/check_compare_rating.py) — Compare 星级颜色 Pillow 抽检
