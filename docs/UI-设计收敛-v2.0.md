# FramePick UI 减法规范（v2.0 收敛）

本文件是后续 P0/P1/P2 施工的基线，不改核心工作流，不新建第二套视觉系统。

## 4 个决策定稿

1. **缩略图微缩评级**：单颗 SF Symbol `star.fill` + 等宽数字（如 ★ 3），不使用 emoji，默认始终可见；底栏用同一 SF Symbol 星形和同一评级色 `#E5B04C`，5 颗 footer 行。
2. **四层状态不混**：当前图 = 1.5px 亮白边 `#E7EBF0` + `bg.raised`，无蓝底边；对比选中 = 右上 16×16 深色底托 + 白 ✓，不额外整圈亮边；多选 = 1px `#B8C2CF` 细边；键盘焦点 = 2px 蓝环 `#4C8DFF` + offset，仅键盘导航。蓝色只给键盘焦点/当前工作区标识，普通按钮/目录选中/缩略图不用蓝。
3. **顶栏按钮**：primary 仅给唯一强操作（对比模式下的“退出对比”）：浅灰 `#DDE3EC` 填充 + 深字 `#111419`，高 28、圆角 6、padding 10–12、hover `#EEF2F7`、pressed `#C8D0DB`、disabled opacity 0.35；secondary 透明/中性底 + hover 8% 白；icon 28×28 命中区 + tooltip。普通模式不常驻强按钮。
4. **FramePick toast**：固定顶栏下方中央安全区，最大宽 480px，左右避开 EXIF/直方图；窄窗口不足 320px 时落到较高卡片下方 8px；success/info 3.2s，error 至少 6s 并带手动关闭。RustDesk 外部通知只写文档边界，不拦截/不改造。

## 验收清单（最终）

1. 缩略图默认态降噪：无绿色就绪点；微缩评级默认可见；同格最多一个主要状态强调。
2. 语义唯一：蓝 = 键盘焦点/当前工作区；黄 = 评分；近似网格 = 中性胶囊 + warning 图标；普通按钮/目录选中/缩略图无蓝。
3. 可读性：目录/EXIF 标签/底栏快捷键提示 ≥10.5px，可读正文对比度 ≥4.5:1，无可读 `opacity < 0.5` 正文。
4. 卡片呼吸：EXIF/直方图 padding ≥12px，直方图峰值离边 ≥8px。
5. 顶栏一致性：可点击控件 28px ±2、圆角 6；图标 28×28 命中区 + tooltip；缩放组为带分隔线的分段容器。
6. 对焦框不游离：默认白 1.5px + 深 3px 外描边、opacity 0.75；hover/F/焦点区提升至 1.0；无 AF 不绘制；近似标签中性 warning；不抢星标黄。
7. 星级语言一致：缩略图（单星+数字）与底栏（SF Symbol 5 星）共用 `RatingView` 和同一 rating 色，无 emoji/文本星。
8. toast 不压主体：应用内 toast 顶部中央安全区、最大宽 480、避开 EXIF/直方图；error 6s+关闭；RustDesk 外部通知边界已文档说明。
9. 画布自适应：fit 四周安全边距 clamp(窗口宽×1.5%,12,20)px，无双层黑边；`fitImageRect`/`fullImageRect`/`focusPointOverlay` 共用可用画布矩形并有单测/像素对齐回归。
10. 交互状态闭合：按钮/分段/缩略图具备 default/hover/active/disabled；EV ±3、对比 ±5、对比缩放上限有禁用反馈；同屏不出现两处竞争蓝色。

## 分批施工

- **P0（先做）**：AppTheme tokens + `RatingView` / `StatusBadge` / `SelectionBadge`；缩略图去掉绿点/emoji 星/黄角标，改用单星+数字、当前亮白边、对比选中深色白✓、多选细边；目录选中 raised + 中性亮边；近似网格中性胶囊 + warning；可读小字字号/亮度；顶栏颜色角色（primary 浅灰+深字，secondary 灰白，icon 28 命中）。保留全部选片/点击/拖拽/快捷键/XMP 行为；缩略图默认不显示文件名，仅 hover tooltip。
- **P1**：OverlayCard（EXIF/直方图 padding 12、直方图 inset 8–10）、顶栏 28px 与缩放分段容器、对焦框白描边/弱化 hover、按钮/星级完整组件；其他浮层卡片迁移 Theme。
- **P2**：画布安全边距（先抽 CanvasGeometry + 单测/像素对齐，再改 `PhotoCanvasView`/`ContentView`）、FrameToast 安全区、RustDesk 外部通知文档边界。

### P0 截图回归
- 保留 4 张基线：`filemanager.png`、`folderpicker.png`、`xmpsync.png`、`compare6.png`。
- 新增用例：`p0-filmstrip-rating.png`（1–5★混合、当前、对比选中、多选；默认单星+数字可见，无绿点/emoji/黄角标）、`p0-filmstrip-hover.png`（默认不显示文件名，hover 才显示）、`p0-tree-state.png`（选中 raised+中性边，蓝色仅键盘焦点）、`p0-approx-focus.png`（中性胶囊+warning）、`p0-topbar-roles.png`（唯一浅灰强按钮“退出对比”，其余中性）、`p0-readable-text.png`（1024×700 / 1280×800 小字）。
- 截图先输出临时目录人工确认，再更新 `docs/ui-baseline/`；检查区域像素（无绿色就绪点、无蓝色选中底边）而非只看平均色差。

## P1/P2 施工记录（本地）

### P1 已落
- 新组件：`FrameButtonStyle.swift`（28px/6px、icon 28×28、secondary hover 8%/active 12%、disabled 0.35、primary 浅灰+深字唯一强操作）、`ZoomSegmentedControl.swift`（raised 共用底、1px hairline、内部分隔、中性 active）、`OverlayCard.swift`（12px padding、6px radius、1px hairline、raised + 轻阴影）、`FocusOverlayLayout.swift`（纯归一化映射）。
- 顶栏：按钮使用 FrameButtonStyle；对比 active 中性状态；仅对比模式“退出对比”浅灰 primary；缩放组替换为 ZoomSegmentedControl；普通模式无常驻 primary。
- EXIF 卡片 `.overlayCard()`；HistogramCard `.overlayCard()`、绘图区 inset 10、字号 9、标签不贴边、200×108 外框；左下剪切标签截断 + tooltip。
- 对焦框：`#F2F5F8` 1.5px + `#080A0D` 3px 外描边；默认 0.75，画布 hover / F 800ms 脉冲 1.0，120ms ease-out 淡回；无 AF 不绘制；坐标走 FocusOverlayLayout，PhotoCanvasView 的 fit/zoom 公式未改。
- 近似网格：中性胶囊 + 1px hairline + warning 图标（P0 已完成）；黄色仅评级。
- CompareView：标题栏缩放迁 ZoomSegmentedControl、prev/next/close 迁 FrameButtonStyle、标题/frame/信息卡与 pane surface 迁 card token；图片格内距保持 6px 以保留 pane 几何/缩放。
- BurstReview/XMPSync/Shortcuts：卡片迁 OverlayCard；Burst 微缩评级迁 RatingView compact；警告卡保留 warning 边线但统一 6px radius/raised。
- 底栏 EV/对比 −/+：FrameButtonStyle icon 28×28；数值按钮高 28、等宽数字、边界 disabled 变暗/禁用。
- 测试：`FocusOverlayLayout` 归一化映射、tiny clamp、无有效矩形 nil。

### P2 已落
- 新增 `CanvasGeometry.swift`：安全边距 clamp(视口宽×1.5%,12,20)px；`availableRect` 与 `fitRatio` 共用；`PhotoNSView.fitRatio()` 和 `updateImageLayer` 的可用矩形中心均使用它；`fullImageRect` / `focusPointOverlay` 继续通过 ViewerController 的同一 rect 对齐。照片像素/缩放比例公式不重写。
- `FrameToast.swift`：raised/hairline/6px/阴影；AppState 增加 `transferNoticeIsError`，失败类提示 6s、其他 3.2s；错误带手动关闭；toast 固定在顶栏下方安全区（GeometryReader 扣除 EXIF 左侧 344 / 直方图右侧 228，窄窗自动下移），最大 480px。
- RustDesk 外部通知：FramePick 不拦截、不改造；按外部通知边界写入说明文档。
- 测试：`CanvasGeometry` 安全边距（720/1024/1280/1440）、共享 fitRatio、fit rect 在安全区内。

### P1/P2 验证
- `swift build -c release` 通过；`swift test` 27 tests 0 failures；`build_app.sh` 本地通过。
- 截图：`/tmp/p0-filmstrip.png`；P1/P2 预览 `scripts/ui_regression.sh` 既有 4 张与新增 p1/p2 用例待采，人工确认后更新 baseline。真实 Nikon AF/亮暗背景样本缺失时标注跳过，不伪造通过。

### 2T 素材实拍验收（最终补录）
- 使用 `/Volumes/2T固态/2025.5.1贵州` DNG/JPG、`/Volumes/2T固态/2026.9.6观鸟/1`、`/Volumes/2T固态/2026.11.5观鸟/1` 完成 P1/P2 实拍。
- 新基线已归档 `docs/ui-baseline/`：`p1-cards-exif-histogram-1280x800.png`、`p1-cards-exif-histogram-1024x700.png`、`p1-topbar-normal.png`、`p1-topbar-compare.png`、`p1-focus-frame-light.png`、`p1-focus-frame-dark.png`、`p2-canvas-safe-fit.png`、`p2-toast-info.png`、`p2-toast-error.png`（旧 4 个 /tmp fixture 未挂载仍跳过，不伪造）。
- `scripts/ui_regression.sh` 加入上述 P1/P2 用例与 `YUZE_TEST_TOAST` 测试钩子。发现并修复了 Compare 首帧尚未拿到原图尺寸时显示 45300% 的瞬时比例：现在未加载完成显示 `—`，加载后按原图像素显示（实际样例 7%）。
- 实拍确认：EXIF/直方图 12px padding/9px 标签不贴边；对焦框白+深描边在亮天空/晚霞可见；fit 安全边距生效；toast 顶部中央且避开左右卡片；`退出对比` 是唯一浅灰 primary。


### 最后一轮一致性收尾（已实施）
- `ratingEmpty = #4A5260`：`RatingView.starImage` 空星统一灰色，只有已评分星/数字用 `rating.amber #E5B04C`；CompareView 删除文本星，卡片右下角改为只读 `RatingView(.footer, starSize: 10, hitSize: 12×14)` + `allowsHitTesting(false)`，读取同一 `state.rating(for:)`，与底栏/XMP 一致。
- 弹窗按钮：主操作用 `FrameButtonStyle(kind:.primary)`（精确 #DDE3EC + 深字，hover #EEF2F7，pressed #C8D0DB）；取消/关闭/上级/切换目录/新建文件夹用中性 secondary；清除全部 `Color.accentColor` 在普通按钮/选中/图标中的使用。`folderIcon #7F9BB6` 仅限文件夹 glyph，不回流到按钮/链接/选中态；按钮/链接/选中不再有亮蓝。
- 弹窗辅助文字：FolderPicker 路径/提示、FileManager 底部说明/路径使用 `Fonts.hint` (≥10.5px) + `textSecondary` 全色值，不靠低 opacity 压暗。
- `CanvasGeometry` 参数化单测覆盖 1024×700、1280×800、1440×900 的 availableRect/fitRatio/fit rect 安全区；`FocusOverlayLayout` fit/zoom 归一化映射、无 AF（nil）与 CGRect.zero 返回 nil。PhotoCanvasView fit/zoom 公式未改。
- 新增基线（2T 实拍人工确认）：`p1-compare-rating-states.png`、`p1-folderpicker-neutral.png`、`p1-filemanager-neutral.png`、`p1-focus-align-fit.png`、`p1-focus-align-zoom.png`；`p1-topbar-compare.png` 因空星灰更新为新基线，旧版保存在 `docs/ui-baseline-archive/p1-topbar-compare-pre-rating-gray.png`；旧 4 个 /tmp fixture 缺失仍显式 skip。
- Pillow 抽检 `scripts/check_compare_rating.py`：card0 amber_px=0、gray_px=574 PASS；card1–5 逐张 amber>0 且 gray 存在；输出 `compare rating colors PASS`。
- 画布下方 RustDesk/系统悬浮标签属于 macOS/RustDesk 外部提示（假设），不属于 FramePick 自身 toast；FramePick 自身 toast 仍固定顶栏下安全区，不被本轮改动。
