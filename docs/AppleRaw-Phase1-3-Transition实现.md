# Apple RAW transition Phase1–3（本轮已实现部分）

- 分支：`raw-faithful-transition`（从 `stability/raw-faithful` `42c2a71` 切出）
- 回滚点 tag：`raw-faithful-pre-transition` → `42c2a71`
- 日期：2026-12-23；未 push/未上传。
- 未改 UI 布局/视觉、AppState 拆分/签名/本地化；AppleRawRenderer 架构未重写（沿用直接 Metal 优化）；Sony GPU 默认仍为 legacy（`usesAppleRAWDefault=true`）。

## Phase 1：Metal texture crossfade（已实现）

- `PhotoCanvasView` 新增第二 `oldMetalLayer`。
- `setImage` 捕获旧 GPU display 并传给 `updateImageLayer`。
- GPU 路径升级（fit→zoom→full、legacy GPU 或 preview CGImage→Apple GPU）：
  - 旧 texture 显示在 `oldMetalLayer`，或旧 CGImage 放 `transitionLayer`；
  - 新 `metalLayer` 用 160ms CABasicAnimation opacity 淡入；
  - `transitionOldGPUTexture` 强引用旧 GPU texture 到 transition 完成（0.18s），LRU 驱逐不能 dealloc；
  - `transitionGeneration` 使过时回调不清理新 transition；`stopTransition` 清理两层并归还旧纹理引用；
  - `updateImageLayer` 不再在所有 GPU display 分支直接 stopTransition 硬切。
- 不清屏/不改变 `pixelSize`/不重新 fit；Phase 2 保持 manualRatio/center。
- CGImage crossfade 继续保留（0.20s）。
- **配置 gap**：`oldMetalLayer`/layer opacity 逻辑未做独立单元测试；只用 selftest smoke（Canon EOS R zoom/full）验证不崩溃，未做像素级 crossfade 截图验证。

## Phase 2：锚点与 followFocus（部分实现）

- `zoomIn/zoomOut/zoomToActual` 新增 `focusZoomAnchor()`：有 `focusPoint` 时用归一化 focus 中心对应 view 坐标作为 anchor；无 focus 时 anchor=nil → 屏幕/图像中心。
- 鼠标/触控板已有的 anchor 逻辑不变（cursor-anchored）；
- `followFocusWhenZoomed` 现有 selectionChanged 才定位一次的逻辑不变；晚到 focus 不自动重新居中（PhotoNSView selectionChanged guard），cachedFocus 仍 select 前 await；focus prefetch 250ms 三邻项已存在；未改。
- 同一张图的 full/zoom 到达不 resetToken/不 selectionChanged：center/manualRatio 保持（现有逻辑+Apple nativeSize 统一）。
- **手动验证缺**：未做鸟眼锚点 fit→100% 的真实鼠标截图/数值测量（仅代码；现有 selftest 没有 mouse anchor 场景）。

## Phase 3：full 按需/取消/缓存（部分实现）

- zoom 后 full 的 `scheduleRawSettle` delay 260→**380ms**，满足停稳 300–500ms 再发 full 的意图（代码改动；未做快速切图 10 张重复测量）。
- 已有 `AppleFullDecodeGate` 单并发/按需 gate、stale epoch acquire 后/render 后 release gate、`ensureFullRawForCurrent` 按需触发、96MP `正在生成 full` 状态（P2-1f），本步沿用未改。
- 96MP 先显示 Apple 2560 zoom 代理；full 到达通过 Metal crossfade。`applyZoomGPUTexture` 后 380ms 再 full。
- **未完成**：全量 `gpuTexCache/gpuRawCache` key 补 `mtime+size+nativeSize+orientation+maxPixel+colorSpace`（当前仍是 path+maxPixel 等旧 key）；非 key 预取/取消策略沿用 P2-1e/1f；未新测快速切图/旧 full 晚到/多窗口；未做 full 代理分辨率上限；不宣称全部 Phase3 完成。
- 对比格仍嵌入 JPEG 预览，最终色以主图/100% 为 Apple RAW；未改。

## 复现/实测本轮

- 修复前复现 logical：`updateImageLayer` 的 GPU 分支在 `lastPresentedTexture !== gpu` 时 `stopTransition()` 后立即 `metalPresenter.present`，无 fade；`zoomIn/zoomOut/zoomToActual` anchor:nil；`scheduleRawSettle` delay 260。
- 修复后 InternalTest smoke：Canon EOS R 单张 `YUZE_AUTOTEST_FULLRAW=1`：
  - first `6720 × 4480 · RAW 色彩 · Apple RAW`（TIMING appleRender 487ms，final 710ms）
  - zoomraw `ok=true ms=458 dims=2560x1707`
  - fullraw `applied=true ms=528 dims=6720×4480`
  - rc=0；未崩溃；这是 smoke 时延，不是完整 crossfade 视觉测量。
- `swift test` 56 tests, 8 skipped, 0 failures；check_libraw_locks PASS；Release hook scan=0；build_app/build_internal pass。
- **UI screenshot regression**：仍是 `/Volumes/2T固态` 未挂载 + 旧 /tmp fixtures 缺失，仅 1 PASS，不能宣称 14 PASS；未改截图基线/UI。
- 未测 96MP 新 transition 的像素级延时/截图；之前 Phase 0 数据：96MP zoom 1354ms/full 2315ms（direct metal, before crossfade code only visuals unaffected）。

## 文件级 diff

- `Sources/FramePick/PhotoCanvasView.swift`
  - 新 `oldMetalLayer`、`transitionOldGPUTexture`、`startMetalCrossfade`；
  - GPU `updateImageLayer` 在 texture 切换时交叉淡入而非硬切；
  - `stopTransition` 清理两个 layer/old texture；
  - `zoomIn/Out/Actual` 使用 `focusZoomAnchor`；
  - `setImage` 捕获旧 GPU display。
- `Sources/FramePick/AppState.swift`：`scheduleRawSettle` zoom full delay 260→380ms。
- 新增本报告。
- 未改 AppleRawRenderer 架构/Sony GPU 默认策略/单样本 gain/RawFallbackStatus/UI 布局。

## 未完成/风险

- Phase 3 缓存 key 完整化、旧 full 晚到/快速切 10 张/多窗口/96MP 新 transition 验证未做；
- crossfade 没有自动测试；只用 runtime smoke；
- focus anchor 的数学没有截图/数值验证，仅有代码；鼠标/触控板已有 anchor 未测；
- UI screenshot regression 不可完整执行（volume missing）；未确定基线；
- 继续按用户要求需要先确认可用 volume 再跑 14 PASS。
- 回滚：`git revert <this commit>`；回到 `raw-faithful-pre-transition` tag（`42c2a71`）可撤销整个 Phase1-3。
