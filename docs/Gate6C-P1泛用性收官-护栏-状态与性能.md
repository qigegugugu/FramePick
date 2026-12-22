# Gate 6C：P1 泛用性收官 —— 测试护栏、状态映射、9图/多窗口性能与支持矩阵

- 分支：`stability/p1-generality`
- 日期：2026-12-23
- 不改 UI/几何/AppState 拆分、不签名/本地化、不做 P2 大重构。

## 1. 测试目录护栏

可选 Apple 测试现在明确区分：

- `GATE6C_STATUS ... SKIPPED_ENV_UNSET`：env 未设（XCTSkip）
- `GATE6C_STATUS ... ENV_DIR_MISSING <path>`：env 目录不存在（XCTSkip，不是 RENDER_NIL）
- `GATE6C_STATUS <name> fixture_missing`：文件缺失，继续其它文件
- `GATE6C_STATUS ... RENDER_NIL`：实际 AppleRawRenderer 返回 nil
- `APPLE_NIL_REPRO ... PASS` / `MODERN_APPLE_TONE ...`：成功

修改：`testAppleRawNilReproOptional`、`testGate6A3AppleRawToneForModernBayerOptional`、`testAppleRawOrientationForXTransAndIPhoneOptional` 的环境/目录/缺失文件分支。实测 env 指向不存在目录时输出：

```text
GATE6C_STATUS AppleRawNilRepro ENV_DIR_MISSING /tmp/nonexistent-dir-for-gate6c
... 1 test skipped, 0 failures
```

不再把 fixture 缺文件与 Apple Render NIL 混用。`testCrossBrandNeutral...` 等旧诊断仍是 env 缺失 skip；后续按需统一。

## 2. 状态文案纯函数与测试

新增 `Sources/FramePick/RawFallbackStatus.swift`：

```text
cpuLabel(calibrated:gpuBlocked:appleSupported:)
  calibrated=true -> "RAW 色彩"
  calibrated=false, not blocked -> "CPU 回退 · 未校准"
  gpuBlocked=true && appleSupported=false -> "CPU 回退 · 非标准 RAW"
previewOnlyLabel(width:height:appleSupported:)
  appleSupported=true -> "W × H · 仅嵌入预览 · Apple RAW 不可用"
  else -> "W × H · 仅嵌入预览 · 高质量 RAW 不可用"
```

- `AppState.cpuFallbackLabel` / `markPreviewOnlyAfterRawFailure` 改为调用纯函数，不改变 UI 布局。
- 新增 `testRawFallbackStatusMapping`：Sony `RAW 色彩`、非 Sony CPU `CPU 回退 · 未校准`、Fuji S5000 `CPU 回退 · 非标准 RAW`、预览降级两种文案全断言，测试 PASS。
- `markPreviewOnlyAfterRawFailure` 保持 `isRawApplied=false`、`isLoading=false`、`showLoadingBadge=false`、不启动 30s 重试（只由 settle 流程一次调用）。
- 注意：这是文案纯函数单测；没有 AppState 状态的端到端注入测试或新 GUI 手工验证，不宣称 UI 手工通过。

## 3. 性能补测（InternalTest；现代 Apple RAW 路径）

### 9 图对比

用 9 个现代 Bayer 样本（OM-1/Z6/G9/5D4/M200/R6 Mark III RAW+CRAW/GR3/DJI）在 `/tmp/gate6c-nine` 下，启动 InternalTest，`YUZE_START_COMPARE_INDICES=0,1,2,3,4,5,6,7,8`、`YUZE_GPU_TIMING=1`：

- 20s 观察：进程存活；**峰值 RSS 751,552 KB（约 734 MB）**；
- 日志只出现 3 条 AppleRender TIMING（5D4 328ms、M200 418ms、R6M3 CRAW 536ms）。
- **更正（P2-1 复查）**：3 条 AppleRender 是当前主图/预取触发，不是 9 格对比；`compareImage` 对非 Sony 调 `gpuRawFit` 时因 `GPURawRenderer.supports=false` 返回 nil，随后走 `fitPreview` 的嵌入 JPEG 预览，**本来就不会每格 Apple RAW/full**。P2-1 用同样 9 样本、6s 后截图（`/tmp/gate6c-nine-fast.png`）确认 **9 个格子全部已显示**；之前“20s 只完成 3/9”是误把 AppleRender 日志当全格进度，不是对比性能失败。
- 9 图内存峰仍约 734 MB（含主图/预取/缓存）；其可接受性仍受 96MP/多窗口限制约束。

### 两窗口

同一 9 样本目录启动两个 InternalTest 进程：

- 两进程均存活；合计峰值 RSS 858,080 KB（约 838 MB）；
- 内存/纹理峰值明显上升；未做长时间/更多窗口压力，不能宣称多窗口性能可接受。

### 已知数据

- 96MP S1M2 Apple full 9244ms、zoom 1617ms（Gate6A-3）；
- OM-1 Apple full 633ms、zoom 370ms；
- 9 图/多窗口数据表明当前 Apple RAW 全图缓存与 9 图并发负担高：**建议 P2（不本轮做）**：按需代理图/降低对比图尺寸、纹理预算与预取上限、对未校准 Apple RAW 延迟 full decode、必要时 helper/vendored；不改 AppleRawRenderer 架构。
- 未测所有窗口同屏 UI 阻塞的精确帧延迟（仅存活/RSS/日志）。

## 4. 支持矩阵（Gate6C 收官）

| 类别 | 状态 |
|---|---|
| Sony ILCE-7S 等 | Sony GPU 基线（v1.0.1 保持）；未改数值 |
| 现代 Sony（ILCE-7M5） | Sony 曲线，512px Δ-10.2，未单独校准 |
| 非 Sony Bayer（现代，无 gpuProfile） | **Apple RAW 最终；未逐型号校色**；亮度/色彩可能与相机 JPEG 不同（实测 5D4 -13.7、GR3 -12.1、DJI -13.2；M200 -8.2、R6M3 RAW -16.2/CRAW -10.5） |
| 旧 Canon EOS R/R6、Nikon D70s、Olympus E-10、Panasonic LX7 | 非 Sony 单样本 GPU profile 已全部停用，改 Apple RAW；不再强制 GPU |
| X-Trans（X-T4、X-E5、X-T30 III） | GPU=0，Apple RAW；X-T4/iPhone 已量化方向/尺寸/512px 色调 |
| Apple iPhone 12 Pro DNG（flip=6） | Apple ProRAW 线性 DNG 样本，Apple RAW；方向 3024×4032；不宣称通用线性 DNG |
| 线性 DNG（非 Apple ProRAW） | **SKIP 未验证** |
| Apple RAW 失败 + CPU 失败 | `仅嵌入预览 · Apple RAW 不可用` / `高质量 RAW 不可用`；不伪装 RAW 成功 |
| CPU fallback（非 Sony） | `CPU 回退 · 未校准`（非 Sony 安全默认 no_auto_bright=0/bright=1.0），未与 Apple RAW 统一 |
| Fuji S5000 | SuperCCD 非标准 CFA → `CPU 回退 · 非标准 RAW`（预览/CPU half，不是 X-Trans） |
| flip=5、非 JPEG 预览、缺失预览、非标准 pitch、Canon 双像素 | **SKIP 未验证** |
| 96MP/9图/多窗口 | 已知限制：96MP full 9.24s；9 图 20s 未全部加载、RSS~734MB；两窗口 RSS~838MB；不可宣称性能已通过 |

## 5. 文件级 diff

- 新增 `Sources/FramePick/RawFallbackStatus.swift`（纯状态映射）
- `Sources/FramePick/AppState.swift`：cpuFallbackLabel/markPreviewOnlyAfterRawFailure 调用纯映射
- `Tests/FramePickTests/FramePickTests.swift`
  - 新增 `testRawFallbackStatusMapping`
  - 可选 Apple 测试加 ENV/fixture/RENDER_NIL/PASS 分类护栏
- `docs/Gate6C-P1泛用性收官-护栏-状态与性能.md`（本报告）
- `README.md`：Gate6C 收尾/支持矩阵/性能限制补充
- 未改 UI/几何、未改 AppState 拆分、未签名/本地化；未改 AppleRawRenderer 架构。

## 6. 验证

```text
swift test（无 env）                    → 53 tests, 8 skipped, 0 failures
python3 scripts/check_libraw_locks.py   → PASS（17 functions）
./scripts/build_app.sh                  → pass
./scripts/check_release_no_test_hooks.sh → scan=0
./scripts/build_internal_test_app.sh    → pass
InternalTest ui_regression.sh           → rc=0，14 PASS
```

## 7. 未完成 / 风险 / 回滚

- 9 图对比全量加载延迟/帧率、多窗口 UI 阻塞的精确测量未完成；当前数据仅日志/RSS，不能宣称通过；
- 96MP full 9.24s 未优化，仅 P2 建议（代理图/预取上限/纹理预算/按需 decode/helper-vendored）；
- Apple RAW 偏暗 -8~-17 未逐型号校色，不回到单样本 gain；
- CPU fallback/Apple RAW 色调未统一；
- X-T4 对焦框视觉手工抽检仍未做；只做自动 pixelSize/focus transform；
- 缺失样本 flip=5/非 Apple 线性 DNG/非 JPEG/缺失预览/非标准 pitch/Canon 双像素仍 SKIP；
- state 文案纯函数测试通过，但 AppState 状态标志/清 loading 没有注入式测试或 GUI 验证；
- 回滚：`git revert <Gate6C commit>`；前一步 Gate6B `62f452a`。
