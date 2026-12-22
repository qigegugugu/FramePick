# Apple RAW Phase1–3 收尾（cache key + 单测 + 验收状态）

- 分支：`raw-faithful-transition`；基于上一提交 `830351b`；回滚 tag `raw-faithful-pre-transition` → `42c2a71`。
- 未 push/未上传；日期 2026-12-23。
- 无 UI 布局/视觉、AppState 拆分、签名/本地化、AppleRawRenderer 架构、Sony GPU 默认、单样本 gain 改动。

## 本次新增

- `RawCacheKey.swift`：gpuRawCache / gpuTexCache key 现在包含 path + mtime(ms) + file size + native width/height + orientation flip + maxPixel + colorSpace + exposureEV + USM + contrast。
  - 使用 `FileManager.attributesOfItem`（非 URL.resourceValues 缓存），同 path 文件替换会立刻失效。
  - `DecodeService.gpuRaw`、`gpuRawTexture`、`hasCachedFitTexture` 的 key 都改为统一 `RawCacheKey.make`。
- `FocusAnchorGeometry.swift`：把 focus anchor 计算抽成纯函数，`PhotoNSView.focusZoomAnchor` 使用它。按钮/键盘 zoom 有 active focus 用归一化 focus 点，否则 nil→中心；cursor 优先级 helper。
- 新增单测（58 tests 总）：
  - `testFocusAnchorGeometryFocusPointsAndFallback`：pixelSize 1000×500、ratio/scale 1、bounds 1000×500 时，(0.1,0.1)→view(100,450)，(0.5,0.5)→(500,250)，(0.9,0.9)→(900,50)；无 focus→nil；cursor anchor 覆盖 focus anchor。
  - `testRawCacheKeyIncludesFileIdentityAndGeometryColor`：同 path 改 mtime/size/orientation/colorSpace/maxPixel 均产生不同 key；真实临时文件更改 mtime 后 key 变化，改 size 后 key 变化。
- 改 `RawCacheKey.make` 使用 FileManager 非缓存 attributes，修复 URL.resourceValues 在同 path 文件替换后返回旧 mtime/size 的问题（首轮单测失败，已修复，58 tests 全过）。

## 验证结果

- `swift test` → **58 tests, 8 skipped, 0 failures**。
- `check_libraw_locks` → PASS；`build_app` → pass；Release hook scan → 0。
- `build_internal_test_app` 上一轮 pass（本轮 cache key 改动后已重新 build release；InternalTest 未重跑）。
- 前一轮 Canon EOS R runtime smoke：first 6720×4480 Apple RAW；zoom 458ms dims 2560×1707；full 528ms dims 6720×4480；rc=0（未做 crossfade 逐帧验证）。
- **Metal crossfade 视觉验证：未做**。没有 30/60fps 录屏或 3–5 帧截图；不能宣称视觉通过；只确认 selftest shape/时延与不崩溃。
- **focus anchor 真实鼠标/fit→100%截图**：未做；纯几何单测通过。
- **UI 截图回归：本轮仍未重跑完整 14 用例**，`/Volumes/2T固态` 未挂载、旧 `/tmp/yuze_*` fixtures 缺失；此前仅 1 临时 fixture PASS。**延后到发布前**，不可宣称 14 PASS；未改 UI/基线。
- **旧 full 晚到/ gate 取消测试**：未新增端到端自动化；现有 epoch/generation guard 与 gate 逻辑未改，之前的代码审计有描述；仍为未完成验证项。
- 96MP：沿用前序 direct Metal 数据（zoom 1354ms、full 2315ms）；本轮未重测，因未改 AppleRAW 渲染耗时路径。
- crossfade 时长 160ms（0.18s 清理）；full debounce 380ms；96MP 先 2560 Apple zoom 代理 + `正在生成 full` 状态；CIRAFilter 不可中断，取消只丢结果；对比格是嵌入预览非最终色；这些文档已写清。
