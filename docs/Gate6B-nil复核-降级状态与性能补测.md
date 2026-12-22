# Gate 6B：Apple RAW nil 复核、诚实降级状态、性能/色调补测

- 分支：`stability/p1-generality`
- 日期：2026-12-23
- 未改 UI 布局/AppState 架构、未签名/本地化，未进入 Gate6C/P2。本次仅 AppState 的最小状态文案/失败标记和测试。

## 1. Apple RAW “间歇 nil”复核：不是 nil，是测试目录错误

Gate6A-3 报的 M200/R6 Mark III tone `NOT_RENDERED`：当时测试 env 指向 `/tmp/gate6-revelraw`（其中没有 M200/R6 MarkIII），而这三文件在 `/tmp/gate6-modern`。`testGate6A3...` 的 `fileExists` guard 走了 `SKIP/NOT_RENDERED`，被误读为 renderTexture nil。

Gate6B 新 optional test `testAppleRawNilReproOptional` 用正确目录 `/tmp/gate6-modern`：

```text
canon_m200.cr3        supports=true 512 ok=3 nil=0 | 1024 ok=3 nil=0 | full ok=3 nil=0
canon_r6m3_raw.cr3    supports=true 512 ok=3 nil=0 | 1024 ok=3 nil=0 | full ok=3 nil=0
canon_r6m3_craw.cr3   supports=true 512 ok=3 nil=0 | 1024 ok=3 nil=0 | full ok=3 nil=0
```

顺序单线程、9 种组合 × 3 次 = **27/27 非 nil**。没有复现 Apple RAW/CRAW 间歇 nil；AppleRawRenderer 的「`supports` 曾 PASS 但 render nil」假设不成立。**没有为此回退 AppleRawRenderer 架构或加无依据重试**。

> Gate6A-3 报告的“异常记录”已更正。CRAW 仍正常支持（3 次重复均非 nil）。

## 2. 诚实降级状态（最小 AppState 修改）

- `cpuFallbackLabel` 更新：
  - Sony -> `RAW 色彩`（原基线）；
  - non-Sony 未校准 CPU -> `CPU 回退 · 未校准`；
  - Fuji S5000 blocked + Apple 不支持 -> `CPU 回退 · 非标准 RAW`（保持 Gate4D）。
- `scheduleRawSettle`：
  - fit / full 路径若 Apple RAW/GPU 最终图失败且 `rawHalf`/`decodeRawFull` 也 nil，调用 `markPreviewOnlyAfterRawFailure`；
  - 状态改为 `W × H · 仅嵌入预览 · Apple RAW 不可用`（Apple 曾 support 但 final nil）或 `仅嵌入预览 · 高质量 RAW 不可用`；
  - 保持 `isRawApplied=false`、清 loading，不黑屏、不伪装 RAW 成功；
  - 未加无限/30s 重试循环；不新增加 UI 布局。
- 未专门为这两个失败状态写 AppState 级交互单测（AppState 私有无注入点）；新增的是状态路径代码与可选 Apple nil 复现测试。现有 CPU fallback 状态由 Gate5B 测试/渲染路径支持但未做 UI 文案截图。**不宣称这些状态已人工验证。**

## 3. 5D4 / GR3 / DJI Apple RAW 偏暗定性

Apple RAW 仍不是相机 JPEG 逐型号校色：512px 观测（Apple vs embedded JPEG mean）5D4 -13.7、GR3 -12.1、DJI -13.2；OM-1 +4.2、Z6 +1.5、G9 -4.8、EOS R -2.0。5D4/GR3/DJI 的偏暗主要是 Apple RAW 渲染风格/默认曲线与相机 JPEG 的差异；当前无多 ISO/多场景样本，无法区分“相机 JPEG 风格”与“Apple RAW 默认校准”。**不回到单样本 mean gain 硬调**；支持矩阵写“Apple RAW 路径，未逐型号校色，亮度/色彩可能与相机 JPEG 有差异”。

补测 M200 / R6 Mark III 在正确目录下的 Apple 512px：

| 样本 | Apple mean / P50 / P5 / P95 | preview mean / P5 / P95 | Δmean |
|---|---|---|---:|
| M200 | 105.2 / 105.0 / 12.6 / 190.2 | 113.3 / 15.5 / 200.7 | -8.2 |
| R6 Mark III RAW | 82.1 / 64.8 / 17.1 / 228.4 | 98.4 / 22.6 / 228.9 | -16.2 |
| R6 Mark III CRAW | 81.0 / 63.7 / 17.2 / 230.5 | 91.4 / 18.0 / 230.5 | -10.5 |

结论：Apple RAW 仍可偏暗（-8~-16），不是全部通过；不再将 neutral GPU 或单样本 gain 作为现代 Bayer 校准。

## 4. 性能补测（Gate6A-3 已有 + 补充结论）

- OM-1 ORF Apple final 5184×3888：zoom 370ms，full 633ms；
- Panasonic S1M2 96MP 12000×8000 Apple final：zoom 1617ms，full **9244ms**；首屏预览仍先出；
- 9 图对比、多窗口、全锁下多窗口切换 **仍未测**（本轮没有补到可靠 hook/时间），文档明确不伪造；建议后续做代理图/预取/按需 decode，必要时 P2 helper/vendored；本轮不改架构。
- 未校准现代 Bayer 最终 Apple RAW；初屏嵌入预览快；full 可能慢，96MP 尤其。

## 5. 文件级 diff

- `Sources/FramePick/AppState.swift`
  - `cpuFallbackLabel`: non-Sony 未校准 `CPU 回退 · 未校准`；
  - fit/full raw 失败 guard：`markPreviewOnlyAfterRawFailure` -> `仅嵌入预览 · Apple RAW 不可用 / 高质量 RAW 不可用`，不伪装 RAW 成功。
- `Tests/FramePickTests/FramePickTests.swift`
  - 新增 optional `testAppleRawNilReproOptional`（正确目录，三文件×三 maxPixel×三次：27/27）。
- `docs/Gate6A-3...md`、`README.md`：更正 Gate6A-3 nil 描述（测试目录错误，不是 Apple RAW 间歇失败）。
- 新本报告。

## 6. 验证

```text
swift test（无 env）                    → 52 tests, 8 skipped, 0 failures
FRAMEPICK_GATE6B_APPLE_DIR=/tmp/gate6-modern --filter AppleRawNilReproOptional → 27/27 非 nil
python3 scripts/check_libraw_locks.py   → PASS（17 functions）
./scripts/build_app.sh                  → pass
./scripts/check_release_no_test_hooks.sh → scan=0
./scripts/build_internal_test_app.sh    → pass
InternalTest ui_regression.sh           → rc=0，14 PASS
```

## 7. 未完成 / 风险

- 真实 UI 下的只读 XMP 提示、冲突二次确认、退出未落盘、对比/对焦手工仍未做（Gate5C/5D/5E 已记录）。
- X-T4 对焦框视觉手工抽检未做；仅 pixelSize/focus-transform 自动断言。
- 9 图/多窗口/全锁多窗口未测；96MP full 9.24s 未解决（仅记录）。
- CPU fallback 与 Apple RAW 未统一；新状态文案 Apex 级测试缺失，不能宣称 UI 手工通过。
- Apple RAW 5D4/GR3/DJI/M200/R6M3 仍可能比 JPEG 暗 -8~-17；无逐型号/逐 ISO 校色。
- 缺失样本：flip=5、非 Apple 线性 DNG、非 JPEG 预览、缺失预览、非标准 pitch、Canon 双像素仍 SKIP。
- 回滚：`git revert <Gate6B commit>`；前一步 Gate6A-3 `fe33f37`。
