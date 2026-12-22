# Gate 6A-1：诊断扩展、iPhone DNG 类型、X-T4 与 iPhone flip=6 验证

- 分支：`stability/p1-generality`
- 日期：2026-12-23
- **本步只做诊断/测试，不改 CameraExposureProfile/gain 生产策略。**
- 样本仅 `/tmp/gate6-*` symlink，来自用户明确给出的 Downloads 样本；未提交。
- 变更文件只有 `Tests/FramePickTests/FramePickTests.swift` 和本报告。

## 1. 诊断扩展名补齐

`testCrossBrandNeutralGPUvsEmbeddedExposureDiagnostic` 的扩展名过滤现在包含 `.crw`、`.nrw`、`.sr2`、`.srf`，补齐 512px mean/RGB/P5/P95：

| 样本 | prev mean / p5 / p95 / RGB | GPU mean / p5 / p95 / RGB | Δmean / ΔRGB |
|---|---|---|---:|
| Canon EOS D60 CRW | 115.4 / 36.0 / 194.9 / 108.2,119.6,95.0 | 105.3 / 44.6 / 168.3 / 100.9,108.0,90.7 | -10.1 / -7.3,-11.6,-4.2 |
| Nikon Coolpix P1000 NRW | 90.6 / 33.8 / 117.1 / 133.8,78.8,80.6 | 86.1 / 53.2 / 100.8 / 112.4,78.8,80.6 | -4.6 / -21.4,-0.1,0.0 |
| Sony DSC-R1 SR2 | 94.5 / 40.4 / 167.3 / 97.7,98.1,49.1 | 109.7 / 50.0 / 196.5 / 110.5,114.3,62.8 | +15.2 / +12.8,+16.1,+13.7 |
| Sony DSC-F828 SRF | 93.99 prevMean（GPU nil 非 Bayer） | — | — |

- 4 个文件 C inspect 均 `ok=1`、decode=yes、preview JPEG 可读、Apple RAW supports PASS；
- CRW/NRW/SR2 均为 Bayer GPU；F828 SRF `bayer=no`、GPU=0 → Apple RAW；
- SR2 的 Sony 曲线在旧样样本上偏亮 Δ+15.2；不是只有偏暗问题。

## 2. iPhone 12 Pro DNG 类型

ExifTool（bundled 13.55）读取 `/tmp/gate6-revelraw/apple_iphone12pro.dng`：

```text
DNGVersion: 1.4.0.0
SubIFD SubfileType: Full-resolution image
SubIFD PhotometricInterpretation: Linear Raw
LinearizationTable: binary data, 24297 bytes
SubIFD1 SubfileType: Semantic Mask
```

结论：这是 **Apple iPhone 12 Pro 的 linear raw DNG（ProRAW 类，带 linearization table）**，`bayer=no`、GPU=0、flip=6、dims 4032×3024、preview 4032×3024 flip=6、Apple RAW supports PASS。**只能说不等于通用线性 DNG 已全面验证**；这是一个 Apple 线性 DNG 样本，其他厂商/压缩线性 DNG 仍缺。

## 3. X-T4 真 X-Trans 与 iPhone flip=6 的 Apple RAW 尺寸/方向

新增可选测试 `testAppleRawOrientationForXTransAndIPhoneOptional`（env `FRAMEPICK_GATE6A_APPLE_DIR`；缺失 XCTSkip）：

```text
FRAMEPICK_GATE6A_APPLE_DIR=/tmp/gate6-revelraw \
  swift test --filter testAppleRawOrientationForXTransAndIPhoneOptional
→ 1 passed

APPLE_ORIENT fuji_xt4.raf flip=0 dims=6246x4170 fit=512x342 zoom=2560x1707 full=6240x4160
APPLE_ORIENT apple_iphone12pro.dng flip=6 dims=4032x3024 fit=384x512 zoom=1920x2560 full=3024x4032
```

- X-T4：GPU `supportsGPU=0/bayer=no`，Apple supports PASS；fit/zoom/full 全部非 nil，横向保持（width>height）；full 6240×4160 与 inspect/preview 的 6246×4170（Apple 输出略有尺寸差，方向/比例一致；6×10 差异是 Apple 输出边界，需在 Gate6A-2 关注 crop）；
- iPhone flip=6：Apple fit=384×512，zoom=1920×2560，full=3024×4032，**全部为 portrait**（width<height），与 preview 4032×3024 + flip=6 旋转后 3024×4032 一致；没有旋转错；
- 两个 Apple RAW fit/zoom/full 均非 nil，未出现黑屏；测试只验证尺寸/方向/非 nil；**Apple RAW 输出 512px 色调/通道差尚未量化**，不把“未见洋红”写成已量化验证。Gate6A-2 补颜色统计/视觉抽检。
- preview 与最终的方向一致：X-T4 flip=0 横图；iPhone flip=6 预览需旋转为 portrait，Apple 全尺寸也是 portrait；未发现 flip 错。

## 4. 其他新样本当前诊断（延续 Gate6-0 追加）

- 14 个 revelraw 样本全部 Apple supports PASS；C inspect 1、preview JPEG、decode 1。
- 现代 Bayer 未校准 neutral 偏暗：5D4 -52.9、OM-1 -44.5、G9 -43.9、Z6 -38.6、Z fc -30、M200 -44.9、GH7 -26.9、S1M2 -26.3/-25.2、R6M3 -12/-20、GR3 -17.8、DJI -15.9；EOS R 新样本 gradient 2.02 仍 -18.7；a7III -1.2；ILCE-7M5 -10.2。
- X-Trans（X-T4/X-E5/X-T30 III）GPU=0/Apple；SRF/F828 GPU=0/Apple；CRAW R6M3 GPU=1/decode=1。
- **缺失仍 SKIP**：独立 flip=5 RAW（已有 flip=6 iPhone）、确认的非 Apple 线性 DNG、非 JPEG 预览、缺失预览、非标准 pitch、Canon 双像素专项；样本未获取，不伪造。

## 5. 文件级 diff / 测试

- `Tests/FramePickTests/FramePickTests.swift`
  - 诊断扩展名加入 crw/nrw/sr2/srf
  - 新增 optional `testAppleRawOrientationForXTransAndIPhoneOptional`
- 新增本报告
- **未改生产源码/UI/profile**。
- 验证：`swift test` → 49 tests, 5 skipped, 0 failures（普通无 env）；`check_libraw_locks` PASS；`check_release_no_test_hooks` scan=0；将 Gate6A-1 测试/报告 commit 后保持无其它 dirty。

## 6. 未完成 / 风险

- Apple RAW 色调/色差未量化；只验证 fit/zoom/full 尺寸/方向/非 nil。
- X-T4 full 6240×4160 vs inspect 6246×4170 的小裁切差仍需确认可接受。
- 通用曝光/色调策略、CPU/GPU 一致性、未校准机型最终路由决策属于 Gate6A-2，**本步未做**（未把单样本 gain 继续外推）。
- 50MP+/多窗口/9 图性能属于 Gate6A-3，未做。
- 缺失样本见上；不可宣称全品牌或线性 DNG 已验证。

## 7. 回滚

`git revert <Gate6A-1 commit>`；Gate6-0 addendum 为 `a5d13a2`。
