# Gate 6A-2：未校准 Bayer 安全路由 + Apple RAW 色调/边界量化

- 分支：`stability/p1-generality`
- 日期：2026-12-23
- 未改 UI/AppState/几何；未改已验收截图基线；未做 Gate6A-3 性能大改。

## 1. 边界差异结论（X-T4 / iPhone）

新增/扩展 optional 测试 `testAppleRawOrientationForXTransAndIPhoneOptional`（env `FRAMEPICK_GATE6A_APPLE_DIR`）：

```text
APPLE_ORIENT fuji_xt4.raf flip=0 dims=6246x4170
  fit=512x342 zoom=2560x1707 full=6240x4160
  fitPixel=6240x4168 fullPixel=6240x4160

APPLE_ORIENT apple_iphone12pro.dng flip=6 dims=4032x3024
  fit=384x512 zoom=1920x2560 full=3024x4032
  fitPixel=3024x4032 fullPixel=3024x4032
```

结论：

- `inspect` 的 6246×4170 是 LibRaw `sizes`；Apple RAW 最终来自 `CIRAWFilter.outputImage.extent`，full=6240×4160。6×10 是 **Apple RAW 输出边界/去马赛克边缘裁切**，不是应用缩放映射放大/缩小图像；比例同为 3:2。
- 额外发现（只记录，本轮不盲修）：**X-T4 fit 的 `pixelSize` 为 6240×4168，而 full 为 6240×4160（高度差 8px）**。`AppleRawRenderer.renderTexture` 用 `outExtent / requestedScale` 反推 `fullW/fullH`，fit 的缩放 extent 342 导致舍入偏差。这是映射层的 8px 不一致，不是 X-T4 6×10 边界的主因；可能影响 fit→full 的对焦框/几何切换。iPhone flip=6 的 fitPixel 与 fullPixel 一致（3024×4032），无此问题。
- 对焦框变换走归一化坐标 + flip；当前未见误用 inspect 全幅 dims 的代码路径；但 X-T4 fit 8px pixelSize 差异建议 Gate6A-3 前/后修复并测一次 fit→100% 对焦框。**本轮只记录。**

## 2. Apple RAW 色调/色差量化（512px，X-T4 / iPhone）

读取 AppleRawRenderer fit texture 像素（RGBA）与旋转后的嵌入 JPEG 预览统计：

| 样本 / 路径 | Apple mean / p5 / p50 / p95 / RGB | preview mean / p5 / p95 / RGB | Δmean / ΔRGB |
|---|---|---|---:|
| X-T4 RAF（X-Trans，Apple RAW） | 83.9 / 17.8 / 83.4 / 165.8 / 72.7,90.1,56.2 | 78.7 / 14.6 / 158.5 / 67.8,84.3,55.9 | **+5.2** / +4.9,+5.8,+0.3 |
| iPhone 12 Pro DNG（flip=6，Apple RAW） | 128.8 / 45.9 / 128.3 / 205.6 / 120.9,130.0,140.0 | 125.8 / 35.8 / 208.2 / 112.5,128.3,140.8 | **+2.9** / +8.4,+1.7,-0.8 |

- Apple RAW 在 X-T4 与 iPhone 上与预览平均亮度差仅 +5.2/+2.9，无现代 Bayer neutral 的 -40~-50 偏暗；通道差较小但仍有残余（iPhone R +8.4）。未观察到洋红/黑屏（尺寸、非 nil、方向与测试均通过）；这是 512px 统计，不是全尺寸/多光照校准。
- iPhone 的 Apple texture 已按 flip=6 输出 portrait 3024×4032；preview 需旋转；方向一致。

## 3. 策略修改（Gate6A-2 最小安全方案）

**停止让未校准现代 Bayer 继续输出偏暗的 neutral GPU 作为最终图。**

修改 `GPURawRenderer.supports`：

- 已校准/已列 profile 的机型继续 GPU（Sony、旧 Canon EOS R/R6、Nikon D70s、Olympus E-10、Panasonic DMC-LX7）；
- 现代未校准 Bayer（如 OM-1、Canon M200/R6 Mark III、Nikon Z6/Z fc、Panasonic G9/GH7/S1M2、Canon 5D4 等没有 gpuProfile key）返回 false；
- 现有 AppState 的 preview-first → Apple RAW 高质量路径自动接管最终图；**不新增 UI/AppState 代码**；Apple RAW 支持这些样本（Gate6A-1/0 全部 PASS）。
- 这是“停稳/zoom 切 Apple RAW 高质量”的取舍：preview 依旧来自嵌入 JPEG（快速首屏），最终质量不再使用未校准 neutral 暗图；代价是未校准现代机型的 zoom/full 会慢（Apple RAW 路径；Gate4.5 Canon EOS R 实测 Apple zoom 417ms/full 835ms，而 GPU 15ms/101ms），Gate6A-3 再测当前机型；不换 helper/vendored。
- 已校准型号 profile 未删除/未改数值；未再新增单样本 mean gain 拟合；旧 table 只作旧样本的小补偿，未校准现代机型不进入 GPU neutral。
- CPU fallback 当前仍为非 Sony 安全默认（`no_auto_bright=0, bright=1.0`），**尚未实现与 Apple RAW 完全一致的 CPU 色调策略**；这是 Gap（未宣称 CPU/GPU 已统一）。若 CPU fallback 被触发，可能与 Apple/GPU 有色调差，需 Gate6A-3 继续。
- X-Trans/线性 DNG/iPhone flip=6 仍走 Apple RAW；通用线性 DNG（非 Apple ProRAW）仍 SKIP；Apple ProRAW 仅此 iPhone 样本验证。
- Sony a7III 本次现测 Sony 曲线 Δmean -1.2，EOS R 新样本 -18.7（旧 gain 2.02）；不带把旧 profile 外推为新样本已验证；现代 Sony ILCE-7M5 仍 Sony 曲线 -10.2，需后续具体型号 profile；本轮无新数值拟合。

## 4. 校准前后数据（策略改变的实际效果口径）

| 样本（现代未校准） | 旧 neutral GPU Δmean（偏暗） | 新策略 Apple RAW 512px Δmean |
|---|---:|---:|
| OM-1 ORF | -44.5 | 待测（Apple supports PASS）；预计走 Apple RAW |
| Panasonic G9 RW2 | -43.9 | 待测 |
| Canon 5D4 CR2 | -52.9 | 待测 |
| Nikon Z6 NEF | -38.6 | 待测 |
| Canon EOS M200 | -44.9 | 待测 |
| Panasonic GH7 | -26.9 | 待测 |
| Nikon Z fc | -30.0 | 待测 |
| — X-T4 X-Trans (已测) | GPU nil（非 Bayer） | **+5.2** |
| — iPhone flip=6 (已测) | GPU nil（非 Bayer） | **+2.9** |

*“待测”仅说明路径已改为 Apple RAW，本步没有把新策略的每个机型实际 512px 结果全部采集；不伪造。*

## 5. 文件级 diff

- `Sources/FramePick/GPURawRenderer.swift`：`supports` 对 `gpuProfile == nil` 的未校准 Bayer 返回 false（走现有 Apple RAW 最终路径）；不再用 neutral 暗图做最终图；未改 AppState/UI。
- `Tests/FramePickTests/FramePickTests.swift`：扩展可选 Apple RAW 测试打印 fit/full `pixelSize`、读出 Apple 纹理统计（mean/p5/p50/p95/RGB）；新增 `testGate6A2ModernUncalibratedBayerDoesNotUseGPUTable`（现代未校准 profile nil，Sony/EOS R 保留）。
- 本报告。

## 6. 验证

```text
swift test（无 env） → 50 tests, 6 skipped, 0 failures
python3 scripts/check_libraw_locks.py → PASS（17 functions）
./scripts/build_app.sh → pass
./scripts/check_release_no_test_hooks.sh → scan=0
./scripts/build_internal_test_app.sh → pass
InternalTest ui_regression.sh → rc=0，14 PASS
```

可选测试（env 指定本地样本）：`FRAMEPICK_GATE6A_APPLE_DIR=/tmp/gate6-revelraw swift test --filter testAppleRawOrientationForXTransAndIPhoneOptional` → passed。

## 7. 未完成 / 风险

- 现代未校准机型的新 Apple RAW 512px 统计未逐个采集（只测 X-T4/iPhone 色调；旧 neutral Δ 表为旧数据）；不能宣称已校准。
- X-T4 fit/full `pixelSize` 8px 不一致已发现但未修（本步只记录）；需测 fit→100% 对焦框。
- 通用未校准 GPU 曝光/色调曲线未实现；选择安全路由 Apple RAW 而非 percentile GPU tone，属于有据的安全取舍；CPU fallback 未与 Apple RAW 一致。
- 旧 Canon EOS R/R6 等单样本 mean gain 仍保留为已校准 key，新 EOS R 样本仍偏暗 -18.7；跨光照/ISO 未校准，不宣称已完整校准。
- 50MP+/96MP/多窗口/9 图/全锁性能与新 Apple RAW 实际延迟未测（Gate6A-3）。
- 缺失：独立 flip=5、非 Apple 线性 DNG、非 JPEG 预览、缺失预览、非标准 pitch、Canon 双像素专项。
- 回滚：`git revert <Gate6A-2 commit>`；上一步 Gate6A-1 为 `6628896`。
