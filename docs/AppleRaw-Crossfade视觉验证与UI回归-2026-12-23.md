# Apple RAW crossfade 视觉验证 + 硬盘挂载后 UI 回归（2026-12-23）

## 1. Metal crossfade 60fps 视觉证据

- 录制：`/tmp/crossfade-test.mov`，3420×2214，60fps，4.978s，282 frames；使用 InternalTest `YUZE_FOLDER=/Volumes/2T固态/2026.9.6观鸟/1 YUZE_AUTOTEST=0 YUZE_AUTOTEST_ZOOM=1 YUZE_RESIZE_WINDOW=1280x800`。
- 帧证据：`docs/evidence/apple-raw-crossfade-frames-112-129.jpg`（第112–129帧 contact sheet）；/tmp 原始逐帧 `/tmp/crossframes/f001..`.
- 中间帧（截图 856px 缩略、中央图像 crop）与前后帧 alpha 拟合：

| frame | alpha（0=旧,1=新） | mean |
|---|---:|---:|
|117|0.000|85.08|
|118|0.057|84.19|
|119|0.168|82.41|
|120|0.331|79.79|
|121|0.536|76.45|
|122|0.721|73.41|
|123|0.886|70.70|
|124|1.000|68.75|

- 单调 0→1 渐入，约 6–7 个 60fps 帧，对应约 100–120ms 可见部分（实现动画 160ms，录制帧间隔/缩略取整可能有差）；不是单帧硬切，支持旧/新 texture 同时存在并 alpha 混合。
- 旧 texture `transitionOldGPUTexture` 强引用至 0.18s 完成，代码层面防 LRU 驱逐；画面 frame 117–124 无清屏、未重置 pan/zoom（该段为 zoom 100% 的图像内容、UI 布局保持不变）。
- 证据不是像素级证明“旧 texture 不被释放”的内存监控；强引用由代码保证。`oldMetalLayer` 与 `metalLayer` 双 texture 由实现路径使用。

## 2. 硬盘挂载后 UI 截图回归

执行 `FRAMEPICK_UI_OUT=/tmp/framepick-ui-mounted bash scripts/ui_regression.sh` → `ui_rc=0`：

- **PASS 14**：p1-cards-exif-histogram-1024x700 / 1280x800、p1-compare-rating-states、p1-filemanager-neutral、p1-focus-align-fit、p1-focus-align-zoom、p1-focus-frame-dark / light、p1-folderpicker-neutral、p1-topbar-compare、p1-topbar-normal、p2-canvas-safe-fit、p2-toast-error、p2-toast-info。
- **skip 4**：filemanager / folderpicker（`/tmp/yuze_fm` 缺失）、xmpsync（`/tmp/yuze_marks` 缺失）、compare6（`/tmp/yuze_fast6` 缺失）。这些是旧 synthetic /tmp fixture，不是 2T 硬盘场景。
- 所有可用的 2T 关键场景（topbar / compare / rating / focus / cards / toast / fit）均通过；未改已验收 UI/基线。

## 3. 未完成项

- 旧 full 晚到/gate 取消端到端自动化仍未新增。
- 4 个旧 synthetic fixture 未跑（缺 fixture）；全 18 用例未达成 18/18；发布前可补合成 fixture。
- focus anchor 的真实鼠标截图未单独做（数学单测已有；UI focus fit/zoom PASS）。
- 96MP 新 crossfade 视觉帧未做（本次是 Canon/96MP DNG 区域 8640×5760 的 DNG 样本，状态为 DNG；录像来自 zoom 操作）。
- `swift test` 58 tests, 8 skipped, 0 failures；build/scan 状态沿用本轮最新构建。

## 4. 回滚

- 本报告/证据 commit 只加文档/图片；代码回滚见 `raw-faithful-pre-transition` → `42c2a71`。
