# Gate 4B：公开样本补全、Apple RAW/ImageIO fallback Swift 集成

- 分支：`stability/gate4`（tag `gate4a-safe` = `5bfd211`）
- 日期：2026-12-22
- 约束：不改 UI 布局/视觉、不拆 AppState、不签名/本地化、不做 helper/vendored；未进入 Gate 4C 文档技术债收口。
- 只使用公开/可分发/合成样本；缺失显式 SKIP，不用 `/Volumes` 或私人目录。

## 1. 公开样本下载 attempts / 当前 fixture 清单

工作目录：`/tmp/framepick-format-matrix/`（不提交仓库，不默认扫描私人目录）。

| 文件名 | 目标品牌/格式 | 来源 / 许可证 | 结果 |
|---|---|---|---|
| `bayer_sony_a7s.arw` | Sony ILCE-7S ARW (Bayer) | CC0 1.0, raw.pixls.us `DSC04126.ARW`, sha256 `a35ebb...7442e07` | **PASS**：inspect gpu=1 flip=0, dims 2784×1872, preview 1616×1080, decode yes |
| `canon.cr3` | Canon EOS R6 CR3 | CC0 1.0, raw.pixls.us `Canon_EOS_R6_CRAW_ISO_100_crop_nodual.CR3` (5273174 B), sha256 `74abb0a1...27778` | 下载超时，仅得到 2.9M 不完整文件，**已删除并 SKIP** |
| `nikon.nef` | Nikon D70s NEF | CC0 1.0 raw.pixls.us `RAW_NIKON_D70S.NEF` | 下载超时，**SKIP** |
| `xtrans.raf` | Fuji RAF（FinePix S5000 样本，不是已确认 X-Trans；X-Trans 仍需样本） | CC0 1.0 raw.pixls.us `2007_0912Image0022.RAF` | 下载超时，**SKIP** |
| `om.orf` | Olympus E-10 ORF | CC0 1.0 raw.pixls.us `P7198607.ORF` | 下载超时，**SKIP** |
| `panasonic.rw2` | Panasonic DMC-LX7 RW2 | CC0 1.0 raw.pixls.us `P1020372.RW2` | 下载超时，**SKIP** |
| `linear.dng` | Adobe DNG Converter Canon 5D3 DNG（非已确认线性 DNG） | CC0 1.0 raw.pixls.us `5G4A9394-compressed-lossy.DNG` | 下载前已超时/未获取，**SKIP** |
| `portrait_flip56.arw` | portrait flip=5/6 RAW | 需 CC0 定向样本 | 未获取，**SKIP** |
| `nonjpeg_preview.raw` / `missing_preview.raw` / `nonstandard_pitch.raw` | 非 JPEG 预览/缺失预览/非标准 pitch | 需 CC0 或合成 RAW | 未获取，**SKIP** |

> 网络尝试：raw.pixls.us 连接很慢，Canon CR3 两次 120s curl timeout（4,223,981 / 2,631,981 of 5,273,174 bytes）；其余未完成。未把不完整文件当成 fixture，已删除。

格式矩阵脚本已把 `om.orf` 加入 cases：`scripts/libraw_format_matrix.sh`；缺失时明确 SKIP。

## 2. Swift 层 Apple RAW / ImageIO fallback 集成

新增 XCTest（`Tests/FramePickTests/FramePickTests.swift`）：

1. `testImageIOFallbackReadsGeneratedJPEGAndDownscales`（**无外部依赖，PASS**）
   - 合成 64×32 JPEG → `DecodeService.decodeImageFile` 非 nil、64×32；
   - `decodeImageFileDownscaled(maxPixel: 32)` 非 nil，最长边 ≤32。
   - 证明 ImageIO fallback/downscale 路径可用，不只测 C 层。
2. `testAppleRawFallbackIntegrationWithOptionalPublicFixture`（**opt-in；env 未设置时 XCTSkip**）
   - 通过 `FRAMEPICK_APPLE_RAW_FALLBACK_FILE` 指定公开/CC0 RAW；
   - 断言 `AppleRawRenderer.shared.supports(url)==true`；
   - `renderTexture(url, maxPixel:512, exposureEV:0, usmEnabled:false, contrastGrade:0)` 非 nil，宽高 >0 且 ≤514，`pixelSize` >0；
   - 不存在路径必须返回 `supports==false`，不崩溃。

运行（使用 CC0 Sony ARW 作为公开测试输入）：

```text
FRAMEPICK_APPLE_RAW_FALLBACK_FILE=/tmp/framepick-raw-stress/arw-sony-a7s.arw \
swift test --filter testAppleRawFallbackIntegrationWithOptionalPublicFixture
Executed 1 test, with 0 failures
```

普通 `swift test` 结果：

```text
Executed 40 tests, with 1 test skipped and 0 failures
```

（1 skip 即 optional Apple RAW fixture test；未设置 env 时显式 skip。）

### 覆盖边界

- 已通过 Swift 层：ImageIO 读生成 JPEG + downscale；Apple RAW `supports` + `renderTexture(maxPixel:512)` + 错误降级（不存在路径）。
- **未**通过公开样本验证：非 Sony CR3/NEF/RW2/RAF 的 CIRAWFilter 支持与输出；portrait flip=5/6 的真实 RAW preview/Apple RAW/GPU/CPU 方向；非 JPEG/缺失 preview 的 Swift fallback；线性 DNG 线性路径；非标准 pitch。
- `CBRawPreview.flip` C 字段与 CGImage 旋转单测已在前序阶段存在；Gate4B 未改变其生产行为。

## 3. 样本矩阵 / 支持矩阵结论

| 类别 | Gate4B 状态 |
|---|---|
| Sony CC0 ARW：C inspect/preview/unpack/decode | **PASS** |
| Sony CC0 ARW：Swift AppleRawRenderer supports + renderTexture | **PASS**（Gate4B 新测试） |
| 生成 JPEG：Swift ImageIO full/downscale fallback | **PASS** |
| Canon CR3、Nikon NEF、OM ORF、Panasonic RW2、Fuji RAF（含 X-Trans） | **SKIP**（下载超时/无样本，不宣称） |
| 线性 DNG / 非 JPEG 预览 / 缺失预览 / 非标准 pitch | **SKIP**（无公开/合成样本） |
| portrait flip=5/6 真实 RAW | **SKIP**；仅 CGImage rotation 单测，不宣称 RAW 方向已验证 |
| 非 Sony 未校准曝光观感差回归 | **SKIP**（无非 Sony 样本；不宣称校准） |

README/使用说明继续声明 Gate4A 安全路由策略，不把上述 SKIP 当作已验证。

## 4. 基线归档说明

- Gate4A 曾因 `p1-topbar-compare.png` 原来是 loading-spinner 瞬态帧，更新为稳定加载完成帧；Gate4B 要求归档旧基线。
- 已归档旧基线（来自 `gate3b-safe` 提交）：
  - `docs/ui-baseline-archive/p1-topbar-compare-loading-spinner.png`
- 当前 `docs/ui-baseline/p1-topbar-compare.png` 是稳定加载完成帧；其余基线未改。
- 原因：加载时序瞬态，不是 UI 设计变更；Gate4A 将 harness 静置默认设为 4.3s，Gate4B 沿用。

## 5. 文件级 diff

- `Tests/FramePickTests/FramePickTests.swift`
  - 新增 `testImageIOFallbackReadsGeneratedJPEGAndDownscales`
  - 新增 optional `testAppleRawFallbackIntegrationWithOptionalPublicFixture`（XCTSkip without env）
- `scripts/libraw_format_matrix.sh`
  - 新增 `om.orf` expected case
- `docs/ui-baseline-archive/p1-topbar-compare-loading-spinner.png`（新归档）
- `docs/Gate4B-公开样本与AppleRAW回退矩阵.md`（本报告）
- `README.md`
  - 指向 Gate4B 报告并明确 SKIP 格式未验证（不扩大已验证声明）
- `docs/FramePick-使用说明.md`
  - 补充 Gate4B fallback 验证边界

## 6. 未完成 / 跳过 / 风险 + 技术债

- 下载超时导致 Canon/Nikon/Fuji/OM/Panasonic/DNG 样本均未落盘；CI 仍无法做多品牌矩阵。测试脚本会将缺失文件显式 SKIP；不伪造 PASS。
- X-Trans、线性 DNG、非 JPEG/缺失预览、非标准 pitch、portrait flip=5/6 RAW、非 Sony 曝光差全部未验证。
- 网络下载尝试文件已清理（`canon.cr3` 不完整被删除）；未修改私人照片目录。
- 技术债继续登记：ASan dylib / TSan、helper/vendored LibRaw、真实 Lightroom/Bridge XMP 样本、ENOSPC/XMP 只读、`YUZE_TRACE` 脱敏、公开前零 YUZE 后门、50MP/多窗口全锁性能、Gate4C 文档收口。
- Gate4B 未改生产代码、未进入 Gate4C、未改签名/本地化/UI 视觉。

## 7. 验证汇总

```text
swift test → 40 tests, 1 skipped, 0 failures
FRAMEPICK_APPLE_RAW_FALLBACK_FILE=<CC0 Sony ARW> swift test --filter ... → 1 test, 0 failures
python3 scripts/check_libraw_locks.py → PASS
FRAMEPICK_LIBRAW_STRESS_RAW=<CC0> bash scripts/libraw_c_checks.sh → PASSED
FRAMEPICK_FORMAT_MATRIX_DIR=/tmp/framepick-format-matrix bash scripts/libraw_format_matrix.sh
  → Bayer PASS；其余全部 SKIP（fixture missing）
./scripts/check_release_no_test_hooks.sh → scan=0（Gate4A 构建，无生产代码变化）
InternalTest ui_regression.sh → rc=0（Gate4A 最终构建，14 PASS；基线/等待未再改）
```

## 8. 回滚

- 回滚 Gate 4B：`git revert <Gate4B commit>`
- 回退 Gate 4A：`git checkout gate4a-safe`
- 回退 Gate 4-0：`git checkout gate4-0-safe`

