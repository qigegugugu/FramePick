# Gate 4.6：跨品牌 RAW 诊断、通用 neutral pipeline 与样本级曝光增益校准

- 分支：`stability/gate4`（Gate4.5 c6199b1 之后）
- 日期：2026-12-22
- 约束：未改 UI 布局/视觉、未拆 AppState、未签名/本地化、未做 helper/vendored。
- 样本仅下载到 `/tmp/framepick-format-matrix/`，**不入库、不打包、不提交**；缺失格式显式 SKIP。
- 用户提及的 `~/Downloads/raw-brand-samples/` 两次检查不存在；按用户随后指示改用 https://raw.pixls.us/ （Canon EOS R 额外用 Photoprism 公共样本）。

## 1. 样本清单与来源/许可证

raw.pixls.us 下载均用 HTTP Range 并行恢复；hash 与 fixtures 清单核对一致，除另注明外为 **CC0 1.0**：

| 文件 | 实测 make/model | 尺寸/flip | gpu | 预览 | 来源 / sha256 |
|---|---|---|---:|---|---|
| `bayer_sony_a7s.arw` | Sony / ILCE-7S | 2784×1872 / 0 | 1 | JPEG 1616×1080 | raw.pixls.us CC0，sha256 `a35ebb...7442e07` |
| `canon.cr3` | Canon / EOS R | 6742×4498 / 0 | 1 | JPEG 6720×4480 | Photoprism 公共示例 `canon_eos_r_01.cr3`（27,521,978B），许可证未另行确认，仅本地使用 |
| `canon_r6.cr3` | Canon / EOS R6 | 3407×2271 / 0 | 1 | JPEG 3408×2272 | raw.pixls.us CC0，sha256 `74abb0a1...27778` |
| `nikon.nef` | Nikon / D70s | 3039×2014 / 0 | 1 | JPEG 3008×2000 | raw.pixls.us CC0，sha256 `6c46f985...e5692` |
| `xtrans.raf` | Fujifilm / S5000 | 2500×2499 / 0 | 1 | JPEG 1280×960 | raw.pixls.us CC0，sha256 `dabd5e74...6297`。**内容不是 X-Trans**：LibRaw filters 判为 Bayer 类，但输出严重偏洋红；按 nonstandard CFA 处理并 block GPU。真正 X-Trans RAF 仍缺。 |
| `om.orf` | Olympus / E-10 | 2256×1684 / 0 | 1 | JPEG 160×120（极小） | raw.pixls.us CC0，sha256 `2bfdade7...f4da` |
| `panasonic.rw2` | Panasonic / DMC-LX7 | 1384×1384 / 0 | 1 | JPEG 1920×1920 | raw.pixls.us CC0，sha256 `d142a23a...31b` |
| `linear.dng` | — | — | — | — | 下载差 4 bytes（6,193,902/6,193,906），**已删除，SKIP**；是否线性 DNG 未验证 |

缺失：`portrait_flip56.arw`、真正 X-Trans RAF、非 JPEG 预览、缺失预览、非标准 pitch、CR2/其他 Canon。`canon_r6.cr3` 是 CRAW 样本，但 LibRaw inspect 仍报告 bayer=1/decode=yes，未做 CRAW 变体专项。

## 2. 诊断矩阵（Gate4.6-0，当前 profile 校准前 neutral 路径）

C `cb_inspect_raw/preview` 全部 `ok=1`、`errorCode=0`、preview JPEG 可读；`cb_unpack_raw` 与 `cb_decode_raw` 全部成功；flip 全部为 0；没有黑屏/崩溃。实际路径：Gate4.5 后经典 Bayer 全部允许 **neutral GPU**（Sony 保留 Sony 曲线）；Fuji S5000 neutral GPU 输出错误。

512px GPU vs embedded JPEG（64×64 RGBA 采样均值；mean、p5、p95，0–255）校准前：

| 样本 | 嵌入 JPEG mean / p5 / p95 | neutral GPU mean | Δmean | 观察/分类 |
|---|---:|---:|---:|---|
| Sony ILCE-7S（Sony 曲线） | 146.3 / 24.3 / 221.2 | 154.2 | +7.8 | 原 Sony 基线，保持不变 |
| Canon EOS R | 62.9 / 1.1 / 204.9 | 45.6 | -17.3 | 曝光偏暗；RGB Δ -26.6/-15.2/-10.2 |
| Canon EOS R6 CRAW | 108.7 / 25.3 / 193.2 | 74.4 | -34.3 | 曝光偏暗；RGB Δ -54.5/-29.4/-23.2 |
| Nikon D70s | 133.5 / 21.0 / 179.1 | 119.4 | -14.1 | 轻微偏暗；RGB Δ -8.4/-15.7/-15.5 |
| Olympus E-10 | 119.4 / 27.9 / 183.7（仅 160×120 预览） | 112.2 | -7.2 | 轻微偏暗；RGB Δ +3.0/-11.0/+0.8；预览太小，指标噪声大 |
| Panasonic DMC-LX7 | 103.8 / 57.7 / 199.2 | 82.3 | -21.4 | 偏暗、对比偏窄；RGB Δ -23.0/-21.9/-12.2 |
| Fujifilm S5000 RAF | 89.4 / 13.6 / 217.1 | 141.9 | +52.4 | **严重洋红/曝光错误**（RGB Δ +104.9/+33.4/+86.9）；非标准 CFA，不是 X-Trans 验证 |

分类结论：不是 GPU/unpack 拒绝（除 F5000 需主动 block）；核心问题是 **非 Sony 通用 neutral GPU 的 gain 未匹配嵌入 JPEG，整体偏暗**；Fuji S5000 是 nonstandard CFA/color 错误；Sony 曲线沿用不变。

## 3. Gate4.6A/B 修改

> 术语澄清（Gate4.6 收尾）：本文所有“校准”均指**具体型号、单张公开样本的平均亮度 gain 校准**，不是完整色彩科学、不是逐 ISO、不是全型号保证。残余 RGB 通道差仍存在（见下表）。Olympus E-10 嵌入 JPEG 仅 160×120，证据弱；Nikon D70s/Panasonic LX7 是旧机型，不代表现代机型。Canon 仅 EOS R/R6 单样本；Fujifilm S5000 是旧 SuperCCD 非标准 CFA，回退 Apple RAW/嵌入预览，**不是 X-Trans 验证**。

- `GPUToneProfile` 已由 profile 驱动（Gate4.5 引入）；Gate4.6 增加样本校准的 GPU gain profiles：
  - Canon EOS R `gain=2.02`；Canon EOS R6 `2.31`；Nikon D70s `1.28`；Olympus E-10 `1.15`；Panasonic DMC-LX7 `1.67`；
  - toneGain=1.0、contrastK=0、tonePivot=0.5、saturation=1.0（不把 Sony S 曲线套到其他品牌）；
  - 继续使用 LibRaw 推导的 black/white/preMul/rgbCam，没有改 Sony 基线；
  - 表按 `make|model` 小写 key 扩展；未在表内的 Bayer 继续 neutral GPU + 一次性未校准日志；
  - `calibrated(forMake:model:)` 仍只对 Sony（CPU Sony 2.1 基线仅 Sony）；GPU 校准表与 CPU 校准分开，避免跨品牌 CPU 套值。
- `gpuBlockedTable`：`fujifilm|s5000` 禁止 GPU；supports=false → 现有 Apple RAW/嵌入预览 fallback，并记录日志。真正 X-Trans 未测试。
- 路由：经典 Bayer → GPU（校准或 neutral）；Fuji S5000 → Apple RAW/embed；非 Bayer、缺失 preview 等仍由现有 fallback，未发现新绕过。
- 性能：Canon EOS R Gate4.5：Apple RAW zoom 417ms/full 835ms → neutral GPU 15ms/101ms；Gate4.6 校准只改 gain 常数，不引入新 I/O。其他品牌未逐项测 fit/zoom/100% 时间，仅做 512px GPU/preview 对比；这是未完成项。

### 校准后 GPU vs 嵌入 JPEG（同 512px 采样）

| 样本 | prev mean | neutral GPU 前 | calibrated GPU 后 | Δmean 后 | RGB Δ 后 |
|---|---:|---:|---:|---:|---|
| Sony ILCE-7S | 146.3 | 154.2 | 154.2（不变） | +7.8 | +8.6/+7.7/+7.3 |
| Canon EOS R | 62.9 | 45.6 | **65.3** | +2.4 | -4.1/+3.9/+6.3 |
| Canon EOS R6 | 108.7 | 74.4 | **111.4** | +2.6 | -9.8/+5.8/+7.5 |
| Nikon D70s | 133.5 | 119.4 | **133.9** | +0.4 | +4.1/-0.9/+1.3 |
| Olympus E-10 | 119.4 | 112.2 | **119.8** | +0.4 | +10.0/-2.9/+5.3（预览仅 160×120） |
| Panasonic DMC-LX7 | 103.8 | 82.3 | **105.3** | +1.5 | +1.7/+0.9/+7.3 |
| Fujifilm S5000 | 89.4 | 141.9 | GPU blocked → Apple RAW/embedded | — | 不宣称校准 |

结论：5 个品牌有样本的 gain profile 把 mean 差从 -7…-34 降到约 ±3 内（Sony 原基线不参与此改动）；仍有约 ≤10/255 的通道偏色与 ±10–50 的 p5/p95 尾部差异，属于“样本级 exposure/gain 校准”，**不是完整色彩科学/逐 ISO 校准**。Olympus 预览仅 160×120，指标不稳定。

## 4. 测试与验证

新增可选环境测试（均无样本时 XCTSkip，不提交样本）：

```text
swift test（无 env） → 43 tests, 3 skipped, 0 failures
FRAMEPICK_CANON_CR3_FILE=<local canon.cr3> swift test --filter testCanonCR3OptionalLocalFixture → 1 passed
FRAMEPICK_RAW_DIAG_DIR=/tmp/framepick-format-matrix \
  swift test --filter testCrossBrandNeutralGPUvsEmbeddedExposureDiagnostic → DIAG 输出上表（Sony/Canon EOS R/EOS R6/Nikon/Olympus/Panasonic）
python3 scripts/check_libraw_locks.py → PASS（17 functions audited）
./scripts/build_app.sh → pass
./scripts/build_internal_test_app.sh → pass
./scripts/check_release_no_test_hooks.sh → scan=0
InternalTest ui_regression.sh → rc=0，14 PASS（状态稳定轮询）
```

- `scripts/ui_regression.sh` 不再用长固定 sleep 掩盖加载：默认初始 1.2s 后**轮询截图并与归档基线比较**，直到状态稳定或超时（`FRAMEPICK_UI_STABLE_TIMEOUT` 默认 18s）。新增 `scripts/ui_image_diff.py` 仅截图比较工具；不改 UI 布局/视觉。
- `testCanonCR3OptionalLocalFixture` 改为断言 Canon EOS R 的 gpuTone ≠ Sony（校准 profile），仍验证 supports、preview flip 一致、renderTexture(512) 非 nil。
- 未改曝光基线 Sony 数值；未改 UI、签名/本地化、AppState 拆分。

## 5. 文件级 diff

- `Sources/FramePick/CameraExposureProfile.swift`：`canonEOSR/R6`、`nikonD70s`、`olympusE10`、`panasonicLX7` GPU gain profiles；`gpuBlockedTable`/`isGPUBlocked`；注释和中性/校准表
- `Sources/FramePick/GPURawRenderer.swift`：blocked CFA 先拒绝；其他；profile 驱动 tone（Gate4.5 已有，Gate4.6 表驱动增益生效）
- `Tests/FramePickTests/FramePickTests.swift`
  - 新增 `testCrossBrandNeutralGPUvsEmbeddedExposureDiagnostic`（env `FRAMEPICK_RAW_DIAG_DIR`，opt-in，输出 DIAG 指标）
  - 更新 Canon optional 断言，新增 Fuji S5000 blocked、未校准模型 neutral 断言
- `scripts/ui_regression.sh`：状态轮询替代固定长等待；默认初始 settle 1.2s
- `scripts/ui_image_diff.py`（新）：截图与基线差异退出码 helper（只测试）
- `docs/Gate4.6-跨品牌RAW诊断与校准.md`（本报告）
- `README.md`、`docs/FramePick-使用说明.md`：更新跨品牌样本/校准/blocked 路由/support matrix（不宣称 X-Trans）

## 6. 支持矩阵（Gate4.6 实测）

| 品牌/格式 | 实测证据 | 结论 |
|---|---|---|
| Sony ARW（ILCE-7S） | C inspect/preview/unpack/decode + Swift diag | 已校准基线（原 Sony 曲线，保持） |
| Canon EOS R CR3 | C + GPU diag；mean 65.3 vs JPEG 62.9 | **样本级 GPU gain 校准**；非 Sony 曲线 |
| Canon EOS R6 CR3 | C + GPU diag；mean 111.4 vs 108.7 | **样本级 GPU gain 校准**；CRAW 样本仅此一例，未做变体专项 |
| Nikon D70s NEF | C + GPU diag；mean 133.9 vs 133.5 | **样本级 GPU gain 校准** |
| Olympus E-10 ORF | C + GPU diag；mean 119.8 vs 119.4 | **样本级 GPU gain 校准（预览仅 160×120，弱证据）** |
| Panasonic DMC-LX7 RW2 | C + GPU diag；mean 105.3 vs 103.8 | **样本级 GPU gain 校准** |
| Fujifilm S5000 RAF | neutral GPU 输出洋红；已 block GPU；本地实测 AppleRawRenderer.supports=false，实际显示嵌入 JPEG 预览 1280×960（首屏 179ms，预览 color mean 89.4，无黑屏） | **旧 SuperCCD 非标准 CFA → 嵌入预览 fallback；不是 X-Trans/Fujifilm RAF 已验证** |
| 真正 X-Trans RAF | 无样本 | **未验证 SKIP** |
| 线性 DNG | 下载不完整；SKIP | **未验证** |
| 非 JPEG 预览 / 缺失预览 / 非标准 pitch | 无样本 | **未验证 SKIP** |
| portrait flip=5/6 RAW | 无样本；仅 CGImage 单测 | **未验证 SKIP** |
| Canon/Nikon/Fuji/OM/Panasonic 其他型号 | 未测 | **未验证**；未校准模型 neutral GPU |

## 7. 未完成 / 风险 / 技术债

- 无 portrait RAW、真正 X-Trans RAF、线性 DNG、非 JPEG 缺失/非标准 pitch 样本；这五项仍未验证。
- 仅一个/品牌一个型号、单张样本、非逐 ISO；8-bit mean/gain 校准不等于完整色彩校准，残余通道偏色/尾部差异仍存；Olympus 预览过小。
- Fuji S5000 是 old SuperCCD RAF，非 X-Trans；`gpuBlockedTable` 只是该样本的安全处理，不构成 X-Trans 支持验证。
- 未测跨品牌 fit/zoom/100% 延迟（Canon 有 Gate4.5 数据，其他品牌未测）；未测切图跳色、无 XMP 曝光/白平衡联动。
- CPU LibRaw 非 Sony 仍为安全默认（`no_auto_bright=0/bright=1.0`），没有按品牌/ISO 的 CPU 校准；Apple RAW/ImageIO fallback 仍按既有路径。
- 技术债未收口：ASan dylib/TSan、helper/vendored、50MP/多窗口全锁、Lightroom/Bridge 样本、ENOSPC/XMP 只读、YUZE_TRACE 脱敏、公开前零 YUZE 后门（Gate4C）。
- 未改 UI 视觉/几何、未签名/本地化、未拆 AppState、未做 helper/vendored。样本未入库/未打包。

## 8. 回滚

- 回滚 Gate4.6：`git revert <Gate4.6 commit>`；
- 回退 Gate4.5：`git checkout c6199b1`；
- Gate4A safe：`git checkout gate4a-safe`。
