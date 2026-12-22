# Gate 4D：Fujifilm S5000 快速降级、CPU 回退状态与主窗口截图

- 日期：2026-12-22
- 分支：`stability/gate4`
- 范围：Fuji S5000 回退问题；不改 UI 布局/视觉、不拆 AppState、不扩功能。

## 1. 诊断

Fujifilm S5000 RAF 的路径（本地公开 CC0 样本 `xtrans.raf`，不入库）：

- `cb_inspect_raw`：ok=1 gpu=1 flip=0 2500×2499，make=Fujifilm model=S5000；但 `gpuBlockedTable` 命中 → `GPURawRenderer.supports=false`；
- `AppleRawRenderer.supports=false`（本地 Swift optional test 实测，CIRAWFilter 不支持该旧 RAF）；
- 嵌入 JPEG 预览：1280×960，首屏约 179–202ms（`SELFTEST first ... 预览`）；
- `DecodeService.rawHalf` 的 **CPU LibRaw half fallback**：成功，2012×1520/1521 → 这就是 Gate4.6 中“2012×1521 RAW 色彩”状态的来源；
- `zoomraw ok=false`：`gpuTextureZoom` 在 GPU/Apple 都 unsupported 时返回 nil，正确；
- **`fullraw applied=false ms=30086` 来自 `YUZE_AUTOTEST_FULLRAW` 自测脚本的等待循环**：它先等 10s 的“Apple RAW”状态，再等最多 30s 的 `currentGPUImage != nil`；对永不存在的 GPU/Apple 纹理，这是测试 harness 的固定等待，不是生产重试 30 次。生产 settle 只做一次 GPU→Apple→CPU 顺序路径，没有 30s 重试逻辑。
- 旧状态“2012×1521 · RAW 色彩”虽然来自真实 CPU 图像，但没有说明是 CPU 回退；属于措辞误导。

## 2. 修改

- `AppState+SelfTest.swift`：`YUZE_AUTOTEST_FULLRAW` 对 `!GPU && !Apple` 的非标准 RAW **快速退出**：
  - 只 probe 一次 `gpuTextureZoom`（返回 nil，实测 43ms）；
  - 输出 `reason=no-gpu-apple-raw`，`fullraw applied=false ms=0`；
  - 不再等 10s + 30s；总 wall 从 44.7s → **3.2s**。
- `AppState.swift`：CPU rawHalf/full fallback 状态改由 `cpuFallbackLabel(url)` 生成：
  - `gpuBlocked && !AppleRaw` → `2012 × 1520 · CPU 回退 · 非标准 RAW`；
  - 其余仍为 `RAW 色彩`（Sony/Canon/Nikon 等已校准或普通路径不变）。
  - 不新增弹窗、不改布局；仅状态文字更准确。
- `scripts/window_id.swift`：按窗口面积降序输出，主窗口优先；避免把 tooltip（458×40）当主窗口抓图。
  - 已抓取 Fuji S5000 主窗口稳定截图：`docs/evidence/gate4d-fuji-s5000-main-window.png`（1280×800 InternalTest 窗口；状态栏 `CPU 回退 · 非标准 RAW`，图像颜色正常、无黑屏）。
- `scripts/ui_image_diff.py` + `ui_regression.sh`：
  - mean abs RGB 阈值 18 → **15**；新增 per-channel max 阈值 **22**（实测当前最大 pass channel ~18.3），输出 `max_channel_diff`；
  - 继续保留状态稳定轮询 + 人工基线确认；未改已有基线。
- `Tests/FramePickTests/FramePickTests.swift`：`testFujiS5000FallbackPathOptionalLocalFixture` 增补：
  - GPU 必须 blocked、AppleRawRenderer.supports 本次为 false → 嵌入预览 1280×960、flip 一致；
  - CPU half fallback 非 nil、宽度 >1000、耗时 <10s（实际 0.19s 测试内完成；无 30s 等待）；
  - env 缺失 XCTSkip。

## 3. 验证

```text
swift test（无 env） → 44 tests, 4 skipped, 0 failures
FRAMEPICK_FUJI_S5000_FILE=... --filter FujiS5000 → 1 passed
python3 scripts/check_libraw_locks.py → PASS (17 functions)
./scripts/build_app.sh → pass
./scripts/build_internal_test_app.sh → pass
./scripts/check_release_no_test_hooks.sh → scan=0
InternalTest ui_regression.sh → rc=0，14 PASS（mean≤15 且 channel≤22）
Sony/Canon profile 未改；既有 Canon/Sony 测试保持通过
```

## 4. 文件级 diff

- `Sources/FramePick/AppState+SelfTest.swift`：不支持 GPU+Apple 的 FULLRAW selftest 快速失败；
- `Sources/FramePick/AppState.swift`：CPU fallback 状态标签；
- `Tests/FramePickTests/FramePickTests.swift`：Fuji optional 测试扩展 CPU half/无 30s 断言；
- `scripts/window_id.swift`：主窗口面积降序；
- `scripts/ui_image_diff.py`、`scripts/ui_regression.sh`：阈值 15 + channel 22 与输出；
- `docs/evidence/gate4d-fuji-s5000-main-window.png`（新证据，公开样本截图）；
- `docs/Gate4D-不支持RAW快速降级与截图稳定.md`（本报告）。

## 5. 未完成 / 跳过 / 风险

- 本样本实际仍有 CPU half fallback（非纯 preview-only）；S5000 全尺寸 CPU fallback 未验证/可能很慢；当前只保证 half fallback 和无 30s selftest 等待。
- Apple RAW 不支持 S5000，已记录；不黑屏由嵌入预览证据确认。主窗口截图是本地 InternalTest 状态，未替换任何 UI 基线。
- 真正 X-Trans、portrait、线性 DNG 等仍未验证；Gate4.6 的样本级 gain 校准措辞继续沿用。
- Gate 5 发布准备尚未开始（见后续 commit）。

## 6. 回滚

`git revert <Gate4D commit>`；Gate4.6 closeout 为 `f55776f`。
