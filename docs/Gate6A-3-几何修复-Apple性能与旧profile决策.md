# Gate 6A-3：Apple RAW pixelSize 统一、性能/色调补采、旧 profile 决策

- 分支：`stability/p1-generality`
- 日期：2026-12-23
- 未改 UI/AppState/几何；未进入 Gate6B/P2 重构。

## 1. X-T4 8px 几何修复

根因：`AppleRawRenderer` 在 fit 时把 `CIRAWFilter` 缩放后的 `outExtent` 除以 `requestedScale` 反推全尺寸：X-T4 native `CIRAWFilter.nativeSize=(6240,4160)`，但 fit scale 得到 extent 512×342，反推高度 4168；full 直接给 4160。修复：全路径 pixelSize 改用 **`filter.nativeSize`**（并保持与 outputImage 方向一致，flip=6 时 swap），不再从缩放 extent 反推。

修复前后：

| 样本 | 修复前 fitPixel/fullPixel | 修复后 |
|---|---|---|
| X-T4 | 6240×4168 / 6240×4160 | fit/zoom/full 全部 **6240×4160** |
| iPhone flip=6 | 3024×4032 / 3024×4032（已一致） | 3024×4032（不变） |

- inspect LibRaw sizes（X-T4 6246×4170）与 Apple 实际输出边界（6240×4160）**未改**；6×10 仍是 Apple RAW 边界裁切事实，不把它改成 inspect 尺寸。
- 可选测试新增 fit/zoom/full `pixelSize` 全等断言，并执行 `FocusService.transform`（归一化 focus + flip）断言存在。
- 重测 `APPLE_ORIENT fuji_xt4.raf ... fitPixel=6240.0x4160.0 fullPixel=6240.0x4160.0`；iPhone仍然 fitPixel=3024×4032=fullPixel。

## 2. Apple RAW 性能测量（InternalTest selftest；Apple RAW 最终路径）

| 样本 | 首屏/最终 status | zoom | full |
|---|---|---|---:|
| OM-1 ORF（5184×3888 Apple 输出） | SELFTEST first `5184×3888 · RAW 色彩 · Apple RAW` | 370 ms，2560×1920 | 633 ms，5184×3888 |
| Panasonic DC-S1M2 96MP（12000×8000 Apple 输出） | SELFTEST first `12000×8000 · RAW 色彩 · Apple RAW` | **1617 ms**，2560×1707 | **9244 ms**，12000×8000 |

结论：现代未校准 Bayer 的 Apple RAW fit/zoom 可工作，但 96MP full 9.24s、zoom 1.62s 对快速切图/100% 不理想；OM-1 约 0.6s full 可接受但比 GPU 慢。**不建议本轮大改**；后续建议（记录）：未校准机型保留嵌入预览首屏；对 50MP+ 做代理图/预取/按需 decodable，或回到 P2 helper/vendored 评估。全尺寸 Apple RAW 不应阻塞 UI：当前渲染在任务/DecodeService 线程；selftest 能完成，未出现卡死，但 96MP full 用户感知仍慢。
- **9 图对比、多窗口、全锁下 9 图/多窗口切换未测**（本轮未做，不伪造）；50MP+ 样张仅 S1M2 96MP。
- 与 Gate4.0 旧数据对比：Sony/Canon GPU fit/zoom/full 约数十~百 ms；Apple 96MP full 9.2s 是明确代价。

## 3. 现代 Bayer Apple RAW 色调补采（512px，fit texture）

Apple RAW 与嵌入 JPEG 的 mean/P50/P5/P95/RGB：

| 样本 | Apple mean / p5 / p50 / p95 / RGB | preview mean / p5 / p95 / RGB | Δmean / ΔRGB |
|---|---|---|---:|
| OM-1 ORF | 153.7 / 71.5 / 148.2 / 247.3 / 159.9,153.8,134.2 | 149.4 / 67.0 / 239.9 / 154.2,149.5,134.9 | +4.2 / +5.7,+4.2,-0.7 |
| Nikon Z6 NEF | 120.5 / 36.0 / 131.9 / 213.8 / 145.0,116.3,89.2 | 119.0 / 30.6 / 217.7 / 142.9,114.2,95.7 | +1.5 / +2.1,+2.1,-6.4 |
| Panasonic G9 RW2 | 109.4 / 34.4 / 120.8 / 195.9 / 123.6,107.0,91.2 | 114.2 / 37.1 / 203.3 / 125.5,112.4,99.0 | -4.8 / -1.9,-5.4,-7.8 |
| Canon 5D Mark IV CR2 | 112.3 / 20.6 / 103.1 / 227.8 / 104.6,113.4,124.5 | 126.0 / 25.9 / 225.2 / 114.9,127.7,141.5 | -13.7 / -10.3,-14.4,-16.9 |
| Ricoh GR III DNG | 91.5 / 25.4 / 85.5 / 161.0 / 86.8,92.7,93.7 | 103.6 / 32.5 / 171.6 / 99.8,104.6,104.9 | -12.1 / -13.0,-11.9,-11.2 |
| DJI Mavic 3 Pro DNG | 82.2 / 7.3 / 29.7 / 252.4 / 67.1,86.0,88.5 | 95.3 / 26.1 / 223.1 / 75.4,100.4,103.4 | -13.2 / -8.3,-14.5,-15.0 |
| Canon EOS R CR3 | 166.9 / 61.6 / 175.4 / 238.0 / 157.8,171.4,149.0 | 168.9 / 61.2 / 240.4 / 161.4,172.7,153.9 | -2.0 / -3.7,-1.3,-4.9 |
| Canon EOS M200 / R6 Mark III RAW/CRAW | **本次 Apple renderTexture 512 返回 nil（NOT_RENDERED）** | 未能统计 | 不宣称通过 |
| X-T4 X-Trans（Gate6A-2） | 83.9 / 17.8 / 83.4 / 165.8 / 72.7,90.1,56.2 | 78.7 / 14.6 / 158.5 / 67.8,84.3,55.9 | +5.2 / +4.9,+5.8,+0.3 |
| iPhone flip=6（Gate6A-2） | 128.8 / 45.9 / 128.3 / 205.6 / 120.9,130.0,140.0 | 125.8 / 35.8 / 208.2 / 112.5,128.3,140.8 | +2.9 / +8.4,+1.7,-0.8 |

- 结果：Apple RAW 比 neutral 明显改善，但不等于完全一致：5D4 -13.7、GR3 -12.1、DJI -13.2 仍偏暗，G9 小偏暗 -4.8；不能宣称现代 Bayer 全部校准。需要后续按机型 profile/算法，不用单样本 mean gain。
- **更正（Gate6B）**：当时所谓 M200/R6 Mark III `renderTexture(512)` nil 是测试 env 目录指错（这些文件实际在 `/tmp/gate6-modern`，Gate6A-3 tone 测试用 `/tmp/gate6-revelraw`，测试按缺失 SKIP/NOT_RENDERED）。Gate6B 用 `/tmp/gate6-modern` 复测：三文件 × 512/1024/full × 3 次 = 27/27 全部非 nil，无间歇失败。该“间歇 nil”不成立；补测 Apple 色调见 Gate6B 报告。
- 512px 仅是 fit；没有把 512px 数据外推为全尺寸/所有 ISO。

## 4. CPU fallback 与 EOS R 旧 profile 决策

- 决定：**取消所有非 Sony 单样本 mean-gain 强制 GPU profile**，`gpuProfileTable` 清零；所有非 Sony Bayer 都走 Apple RAW 最终路径（Sony 原基线仍由 `calibrated()` 保留；现代/旧非 Sony 都按未校准 Apple RAW）。已移除旧 Canon EOS R/R6、Nikon D70s、Olympus E-10、Panasonic LX7 的强制 GPU 表项；`CameraExposureProfile` 常量保留历史定义但不再作为 gpuProfile 使用。
- 原因：EOS R 新样本仍 -18.7，现代 Bayer neutral -40~-50；单样本 mean gain 不稳健，不再保留“已校准”强制 GPU 的误导。
- 测试更新：Canon EOS R `gpuProfile=nil`、`GPURawRenderer.supports=false`，Canon optional 改用 AppleRawRenderer；现代未校准路由测试更新；Sony `gpuProfile` 仍非 nil（Sony 曲线保留）。
- **CPU fallback**：C `cb_decode_raw` 非 Sony 仍为安全默认 `no_auto_bright=0; bright=1.0`；未实现与 Apple RAW 相同归一化。因此现在非 Sony CPU fallback 与 Apple RAW/GPU **色调可能不一致**；定位为“不支持 Apple RAW 时的安全 CPU 回退，不是校准路径”，需文档标注；未伪造已经统一。CPU fallback 的切换/实际触发测例未新增。
- Sony 原基线未改；Sony UHD/新样本（ILCE-7M5 -10.2）仍需后续型号 profile，不在本轮外推。

## 5. 文件级 diff

- `Sources/FramePick/AppleRawRenderer.swift`：用 `filter.nativeSize`（按 outputImage 方向）作为 full pixelSize；不再从 rounded scaled extent 反推；不改 Apple 输出 crop/inspect dims。
- `Sources/FramePick/CameraExposureProfile.swift`：`gpuProfileTable` 清空（所有非 Sony 单样本 gain profile 停用）；Sony 基线保留。
- `Tests/FramePickTests/FramePickTests.swift`
  - Apple 可选测试新增 pixelSize 一致断言/FocusService.transform；
  - 新增 `testGate6A3AppleRawToneForModernBayerOptional`（env，打印 MODERN_APPLE_TONE；512px Apple texture 统计）；
  - Canon/现代路由测试更新为 Apple RAW。
- 本报告。
- README：Gate6A-3 决策/边界（见下）。

## 6. 验证

```text
swift test（无 env）                    → 51 tests, 7 skipped, 0 failures
python3 scripts/check_libraw_locks.py   → PASS（17 functions）
./scripts/build_app.sh                  → pass
./scripts/check_release_no_test_hooks.sh → scan=0
./scripts/build_internal_test_app.sh    → pass
InternalTest ui_regression.sh           → rc=0，14 PASS
```

可选测试：`FRAMEPICK_GATE6A_APPLE_DIR=/tmp/gate6-revelraw swift test --filter testAppleRawOrientationForXTransAndIPhoneOptional`（passed，pixelSize一致）；`...--filter testGate6A3AppleRawToneForModernBayerOptional`（passed，打印上表；3 个 NOT_RENDERED 不伪造）。

## 7. 未完成 / 风险 / 回滚

- **M200 / R6 Mark III Apple RAW renderTexture 512 间歇 nil**：未定性/未修复；Apple supports 曾 PASS，需要复现；当前会阻止“这些机型 Apple 色调已通过”的说法。
- 5D4/GR3/DJI Apple RAW 仍偏暗 -12~-14；Apple RAW 不是完全统一曝光；需后续 profile/通用算法。
- **9 图对比、多窗口、全锁多窗口未测**；仅 OM-1/S1M2 单窗口 selftest 性能。S1M2 96MP full 9.24s 不可接受于快速切图；仅记录建议（代理图/预取/后续 P2 helper/vendored），未本轮改架构。
- CPU fallback 未与 Apple RAW 统一；未核对实际 UI 状态文案（本轮未改 UI/AppState）。
- X-T4 8px 修复完成；聚焦框的视觉手工图像未做，仅有 pixelSize/focus-transform 自动断言。
- `gpuProfileTable` 清空会改变 Canon/Nikon/Olympus/Panasonic 旧样本路径为 Apple RAW；旧 Gate4.6 校准表数据保留作历史，不声称现代全品牌校准。
- 缺失样本仍 SKIP：独立 flip=5、非 Apple 线性 DNG、非 JPEG 预览、缺失预览、非标准 pitch、Canon 双像素。
- 回滚：`git revert <Gate6A-3 commit>`；上一步 `eabc23c`。
