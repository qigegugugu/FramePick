# Gate 4.5：Canon CR3 专项诊断与中性 GPU 修复

- 分支：`stability/gate4`（Gate4B c29f28c 之后）
- 日期：2026-12-22
- 范围：Canon CR3 诊断 + 通用 profile/中性 GPU 管线；不改 UI 布局/视觉、不拆 AppState、不签名/本地化、不做 helper/vendored。
- 样本：公网 Photoprism 示例 `https://dl.photoprism.app/samples/Formats/Raw/CR3/canon_eos_r_01.cr3`，27,521,978 bytes；仅放 `/tmp/framepick-format-matrix/canon.cr3` 与 `/tmp/framepick-canon-fixture/`，**不入库、不打包、不提交**。授权未另行核验，按公开测试样本本地使用；raw.pixls.us 的 Canon R6 CR3 下载多次超时，仅取得不完整文件并已删除。
- 诊断输入来自 `cb_inspect_raw` / `cb_inspect_raw_preview`、格式矩阵 C runner、InternalTest selftest 与本地截图（`/tmp/gate45-canon.png`，不提交）。

## 1. 诊断结果（修复前）

Canon CR3 C 层事实：

```text
FMT canon.cr3 ok=1 gpu=1 flip=0 dims=6742x4498
preview=1 / 6720x4480 / 2115752B err=0
previewData=yes flipP=0 | bayer=yes | decode=yes
make=Canon model=EOS R
```

- `cb_inspect_raw`：ok、supportsGPU=1、make=Canon、model=EOS R、6742×4498、flip=0、preview JPEG 6720×4480、errorCode=0；
- `cb_unpack_raw`：返回有效 Bayer handle，`raw_image` 非空、colors=3、经典 Bayer filters 通过；**不是 CR3 unpack 拒绝问题**；
- 不是 CRAW 非 Bayer 变体（此样本标准 Bayer CR3）。

修复前 Gate4A 路由后果：`CameraExposureProfile.calibrated(forMake:"Canon")` 为 nil，`GPURawRenderer.supports=false`，尽管 C 层 Bayer/GPU 支持且 unpack 成功，仍被强制禁 GPU，走 Apple RAW：

| 指标 | 修复前（Apple RAW fallback） |
|---|---|
| 首屏 | 6720×4482 · RAW 色彩 · Apple RAW |
| zoomraw | 417 ms，2560×1707 |
| fullraw applied | 835 ms，6720×4480 |
| 首屏/最终尺寸 | **6720×4482 vs 6720×4480 不一致（2px）** |
| 口径 | 未发现黑屏/崩溃；Apple RAW 可用但慢，且走 Apple 引擎而非 GPU 中性管线 |

结论：主要问题是 **Gate4A 把未校准 Canon 从 GPU 整条禁掉，改走 Apple RAW，导致 zoom/full 明显变慢并出现首屏/最终尺寸不一致**；不是 CR3 拒绝、CRAW 非 Bayer 或色彩校准已经完成。未发现 flip 非 0；本样本方向正常。

## 2. 修复

### 2.1 通用 GPS/GPU profile

- `CameraExposureProfile.swift` 新增 `GPUToneProfile`：
  - `.sony`：原 Sony 常量 `gain=2.15, toneGain=0.99, contrastK=0.90, tonePivot=0.42, saturation=1.08`，**完全不变**；
  - `.neutral`：`gain=1.0, toneGain=1.0, contrastK=0, tonePivot=0.5, saturation=1.0`，使用 LibRaw 推导的 black/white/preMul/rgbCam + sRGB gamma，不套 Sony 增益/S 曲线/饱和度；
- `CameraExposureProfile.gpuTone(forMake:model:)` 通用选择：已校准 profile 用对应曲线，其他 Bayer 用 neutral；新增可配置 `gpuProfileTable` 与 `canonEOSRNeutral`（Canon EOS R 中性 GPU，非曝光校准）；
- `GPURawRenderer.supports`：`info.supportsGPU` 的未校准 Bayer **不再被禁**；只写一次性 stderr 提示 `uncalibrated Bayer exposure profile (Canon|EOS R) -> neutral GPU tone / embedded-preview fallback` 后允许 GPU 中性路径；日志只含 make/model/策略，不含路径；
- `GPURawRenderer.renderTexture` 的 gain/toneGain/contrastK/tonePivot/saturation 改由 profile 驱动，不再硬编码 Sony；LibRaw 的 black/white/preMul/rgbCam 继续由 C unpack 提供；
- CPU fallback 保持 Gate4A 非 Sony 安全默认（`no_auto_bright=0, bright=1.0`），不回退 Sony 2.1；
- 结构通用：未来 Nikon/Fuji/OM/Panasonic 只需在 profile 表加已校准机型，未校准一律中性 GPU，不再对 Sony 硬编码特例。

### 2.2 修复后实测（同一 Canon CR3）

| 指标 | 修复前 Apple RAW | 修复后 neutral GPU |
|---|---:|---:|
| 首屏 | 6720×4482 · Apple RAW | **6742×4498 · RAW 色彩 · 111ms** |
| zoomraw | 417ms, 2560×1707 | **15ms, 2560×1708** |
| fullraw applied | 835ms, 6720×4480 | **101ms, 6742×4498** |
| 首屏/最终尺寸 | 不一致 2px | **一致 6742×4498** |
| path | Apple RAW fallback | GPU Bayer neutral（Black/white/preMul/rgbCam 来自 LibRaw） |

- flip=0，预览 flip=0，与 inspect 一致；没有黑屏，截图可见正常葡萄酒瓶场景（中性 GPU 截图 `/tmp/gate45-canon.png`，不提交）；
- 未做与相机嵌入 JPEG 的逐像素/平均亮度色差量化，不能声称 Canon 曝光/色调已校准；neutral 只是无 Sony 曲线、可工作的安全高质量 GPU 路径。
- 已新增可选 Canon XCTest：`FRAMEPICK_CANON_CR3_FILE=<local CR3>`（缺失 XCTSkip，样本不进仓库）；验证 inspect ok/supportsGPU=1、profile calibrated nil、gpuTone=.neutral、supports、preview flip 一致、renderTexture(512) 非 nil 且尺寸≤514。

## 3. 测试

```text
swift test（env 未设置） → 42 tests, 2 skipped, 0 failures
FRAMEPICK_CANON_CR3_FILE=/tmp/framepick-format-matrix/canon.cr3 \
  swift test --filter testCanonCR3OptionalLocalFixture → passed
swift test --filter testCanonEOSRUsesNeutralGPUNotSonyBaseline → passed
python3 scripts/check_libraw_locks.py → PASS (17 functions audited)
./scripts/build_app.sh → pass
./scripts/build_internal_test_app.sh → pass
./scripts/check_release_no_test_hooks.sh → scan=0
InternalTest ui_regression.sh (default settle 6.5s) → rc=0, 14 PASS
```

说明：Gate4.5 期间 `/tmp/yuze_fm /tmp/yuze_marks /tmp/yuze_fast6` 旧临时 fixture 缺失导致一次 11 PASS+skips；随后重建/重跑得到 14 PASS。compare 截图在 4.3/5.5s 有时仍是主视图，6.5s 稳定通过（这是 harness 时序，不改 UI 视觉；Gate4A 已把 p1-topbar-compare 从 loading spinner 基线修正为 loaded 状态并归档旧基线）。如长期需要可把截图 harness 改成显式等待状态而非固定 sleep。

## 4. 文件级 diff

- `Sources/FramePick/CameraExposureProfile.swift`
  - 新增 `GPUToneProfile`（Sony 原值 / neutral）
  - `gpuTone(forMake:model:)`、`gpuProfileTable`、`canonEOSRNeutral`（非校准）
  - 未校准日志改为 neutral GPU 提示（不含路径）
- `Sources/FramePick/GPURawRenderer.swift`
  - 未校准 Bayer 允许 GPU 中性路径（不再强制 false）
  - render 常量由 profile 驱动；Sony 值不变；neutral 不再套 Sony gain/S 曲线
- `Tests/FramePickTests/FramePickTests.swift`
  - `testCanonEOSRUsesNeutralGPUNotSonyBaseline`
  - optional `testCanonCR3OptionalLocalFixture`（env 缺失 skip）
- `scripts/ui_regression.sh`
  - 默认 settle 5.5→6.5（时序 harness；不改 UI）
- `docs/Gate4.5-Canon-CR3专项诊断与修复.md`（本报告）
- `README.md` / `docs/FramePick-使用说明.md`
  - Canon CR3 状态从“未测 SKIP”更新为“本地公开 CR3 诊断通过/中性 GPU 路由；曝光/色调未校准，非 Sony 多品牌仍 SKIP”

## 5. 不支持/未完成/风险

- 仅一个 Canon EOS R CR3 标准 Bayer 样本；Canon EOS R6/EOS R5、CRAW、双像素等变体未验证；未做曝光/色彩数值校准。
- neutral 路径可能偏暗/偏平，视觉仅截图检查；没有与嵌入 JPEG 的均值/色差统计，不能宣称 Canon 色调已验证。
- portrait flip=5/6 RAW、X-Trans、线性 DNG、非 JPEG/缺失 preview、非标准 pitch、Nikon/Fuji/OM/Panasonic 仍未验证（无样本 SKIP）。
- ASan/TSan、helper/vendored、全锁 50MP/多窗口、Lightroom/Bridge、ENOSPC/XMP 只读、YUZE_TRACE 脱敏、零 YUZE 仍为 Gate4C 技术债，未做。
- 未改曝光 Sony 基线、未改 UI、未改签名/本地化。

## 6. 回滚

- 回滚 Gate4.5：`git revert <Gate4.5 commit>`
- 回退 Gate4B：`git checkout c29f28c`
- Gate4A safe：`git checkout gate4a-safe`
