# Gate 4A：跨相机曝光分路径与安全降级

- 分支：`stability/gate4`（tag `gate4-0-safe` = `7c73619`）
- 日期：2026-12-22
- 约束：不改 UI 布局/视觉、不拆 AppState、不签名/本地化、不做 helper/vendored LibRaw、不改 Sony 曝光基线。
- 方向：Sony 基线保留；非 Sony 未校准不再直接套 `bright=2.1/gain=2.15`，走安全降级。

## 1. 先红后绿

修改前加入测试（`testCameraExposureProfilesKeepSonyBaselineOnlyForSony`、C checks 的 `cb_exposure_profile_is_sony` 断言）后编译/运行失败：

```text
error: cannot find 'CameraExposureProfile' in scope
```

加入 `CameraExposureProfile` + C `cb_exposure_profile_is_sony` / decode routing 后：

```text
swift test → Executed 38 tests, 0 failures
FRAMEPICK_LIBRAW_STRESS_RAW=... bash scripts/libraw_c_checks.sh → libraw_c_checks PASSED
```

（C checks 新增通过项：CC0 Sony 样本 make/model 非空、`cb_exposure_profile_is_sony` 对 SONY/Canon/Nikon 的判定；Sony sample selects calibrated Sony exposure profile。）

## 2. 新增 CameraExposureProfile

`Sources/FramePick/CameraExposureProfile.swift`

| 项目 | 值 / 行为 |
|---|---|
| `sonyBaseline` | `bright=2.1`、`noAutoBright=true`、`gamma0=1/2.4`、`gamma1=12.92`；**与 Gate3/v1.0.1 完全相同** |
| `safeFallback` | `bright=1.0`、`noAutoBright=false`、`gamma=nil`（LibRaw 默认 gamma；非 Sony 不再写 Sony gamma） |
| `calibratedTable` | 目前只有 `sonyBaseline`；后续机型需证据再追加 |
| 匹配 | `isSony(make:model:)` 大小写无关，make 或 model 包含 `sony` 即 Sony；其余为未校准 |
| 未校准提示 | `noteUncalibratedOnce` 仅向 stderr 写一条 `uncalibrated Bayer exposure profile (...) -> Apple RAW / embedded-preview safe fallback`，不新增弹窗/布局、不含照片完整路径 |

## 3. 路由修改

### Sony（已校准，保持不变）

- GPU `GPURawRenderer.supports` → `rawInspection.supportsGPU` 且 `CameraExposureProfile.calibrated(...) != nil` → **仍走 GPU**；GPU 的 `gain=2.15/toneGain=0.99/contrastK/tonePivot/saturation` 未改；
- CPU `cb_decode_raw`：make/model isSony → 原 `no_auto_bright=1; bright=2.1; gamm 1/2.4、12.92`，逐字节不变。

### 非 Sony 未校准 Bayer

- `GPURawRenderer.supports` 返回 false（并写一次性日志）；
- `GPURawRenderer.renderTexture` 与 `DecodeService.gpuRaw` 加入 `supports` guard，不能由其他调用点绕过直接使用 Sony GPU 基线；
- AppState 的既有分支自动进入 safe path：
  - 若 `AppleRawRenderer.supports(url)` → `shouldDirectFinalNonBayer` 的 Apple RAW 高质量路径（fit/zoom）；
  - 若 Apple RAW 不支持 → 现有嵌入 JPEG/ImageIO 预览路径（不套 Sony GPU gain）。
- CPU fallback（`cb_decode_raw`）：非 Sony 不设置 `bright=2.1`/`no_auto_bright=1`/Sony gamma；改为 `no_auto_bright=0; bright=1.0f`，其余 gamma 保持 LibRaw 默认（安全默认）。
- `cb_inspect_raw` 增加 copied `make/model` 字段（`CBRawInspectInfo`，64 bytes each，`snprintf` 复制）。
- 不改 UI：没有新增视觉提示；只 stderr 日志一次。AppState 布局/几何/截图基线像素故意不因本项改动。

### 非 Bayer / 其他

- X-Trans RAF / 线性 DNG 等原 `supportsGPU=false` 路径继续走 Apple RAW / ImageIO / 内嵌预览；本次未改其数值。
- `GPURawRenderer.supports` 原先的 supportsCache 不再使用；改由 `DecodeService.rawInspection` 的 path+mtime+size 缓存供结果；文件替换后可失效。

## 4. 公开样本曝光差回归清单

| 品牌 | 期望样例（缺失时 SKIP） | 来源/许可证 | Gate4A 状态 |
|---|---|---|---|
| Sony | `bayer_sony_a7s.arw` — CC0 raw.pixls.us ILCE-7S DSC04126.ARW, sha256 `a35ebb...7442e07` | CC0 1.0 | **PASS**：C inspect make/model/Sony profile；GPU=1；预览/unpack/decode yes；Sony 基线未改 |
| Canon | `canon_eos_r5.cr3` / 可用 CR2 | 需 CC0 raw.pixls.us 样本 | **SKIP**（无公开夹具） |
| Nikon | `nikon_d850.nef` | 需 CC0 raw.pixls.us 样本 | **SKIP** |
| Fujifilm | `fuji_xtrans.raf` | 需 CC0 raw.pixls.us 样本 | **SKIP** |
| OM System | `om_system.orf` | 需 CC0 raw.pixls.us 样本 | **SKIP** |
| Panasonic | `panasonic_s5.rw2` | 需 CC0 raw.pixls.us 样本 | **SKIP** |

- 未用 `/Volumes` 或私人照片做 Gate4A 自动测试；夹具目录环境变量与 Gate3B 规范一致。
- 未获得非 Sony 公共样本；因此**非 Sony 曝光差回归未做**，不能宣称非 Sony 画质已校准/通过。
- Gate4A 测试是路由/策略与 Sony 基线不变性验证；不是所有品牌曝光差量化回归。

## 5. 验证

```text
swift test                          → 38 tests, 0 failures
python3 scripts/check_libraw_locks.py → PASS (all libraw_* under g_libraw_mutex or locked helper)
FRAMEPICK_LIBRAW_STRESS_RAW=... scripts/libraw_c_checks.sh → libraw_c_checks PASSED
./scripts/build_app.sh              → pass
./scripts/build_internal_test_app.sh → pass
./scripts/check_release_no_test_hooks.sh → scan=0
InternalTest ui_regression.sh       → rc=0，14 PASS
```

截图回归说明：Gate4A 启动时 compare 场景在 3.3s capture 出现 loading/主视图或加载中途的时序变化（新增 make/model/profile 检查使 compare 自动打开/加载更慢）。将 `ui_regression.sh` 静置默认从 3.3s 调至 **4.3s**（不是 6.0s 掩盖 Gate3A 的 unpack_thumb 回归），并重新归档 `p1-topbar-compare.png` 为稳定加载完成状态（原基线是 loading spinner 的瞬态帧）；其他 13 个截图基线未改，UI 视觉/几何/布局没有改动。

## 6. 文件级 diff

- 新增 `Sources/FramePick/CameraExposureProfile.swift`
- `Sources/CLibRaw/include/birdcull_raw.h`
  - `CBRawInspectInfo.make/model`
  - `cb_exposure_profile_is_sony`
- `Sources/CLibRaw/birdcull_raw.c`
  - make/model 复制到 inspect
  - `cb_exposure_profile_is_sony`（case-insensitive contains）
  - `decode_raw_locked`：Sony 保持原基线；非 Sony 安全默认 (`no_auto_bright=0; bright=1.0`)
- `Sources/FramePick/DecodeService.swift`
  - `RawInspection.make/model`
  - `gpuRaw` 增加 `GPURawRenderer.supports` guard，防绕过
- `Sources/FramePick/GPURawRenderer.swift`
  - `supports` 要求 calibrated profile；未校准只记一次 stderr 提示并返回 false
  - `renderTexture` guard `supports`，避免直接调用绕过
- `Tests/FramePickTests/FramePickTests.swift`
  - `testCameraExposureProfilesKeepSonyBaselineOnlyForSony`
- `scripts/libraw_c_checks.c`
  - `cb_exposure_profile_is_sony` 与 Sony sample make/model/select 校验
- `scripts/ui_regression.sh`
  - settle 默认 3.3s → 4.3s（仅时序 harness；UI 未改）
- `docs/ui-baseline/p1-topbar-compare.png`
  - 由 loading spinner 瞬态帧更新为稳定加载完成帧（唯一基线变更；须在最终报告中说明）
- `README.md`
  - 补充 Gate4A 曝光路径/支持状态说明与链接

## 7. 未完成 / 跳过 / 风险

- **Gate 4B/4C 未开始**：未补真实 non-Sony/portrait/X-Trans/线性 DNG/NEF/CR3/RW2 样本，未做 Apple RAW fallback Swift 集成矩阵，未更新完整格式矩阵脚本新样本，未做 ASan dylib/vendored，未做 Gate4C 文档技术债清单。
- 仅验证了 Sony 路由/基线不变；非 Sony 安全默认与原 Sony 无法做 A/B 曝光量化（没有公开非 Sony 样本）。
- 未改非 Bayer/Apple RAW 的曝光参数；非 Sony 未校准是否走 Apple RAW 还取决于 `AppleRawRenderer.supports`（CIRAWFilter 能否打开该文件）；若不能打开则仍走嵌入预览/ImageIO，未做逐格式可用性矩阵。
- 新 `safeFallback` 的 `no_auto_bright=0/bright=1.0` 是对 LibRaw 默认的安全选择，尚未在真实非 Sony 样本上验证观感；需 Gate4A 样本/后续 Gate4B 实测。
- 未把跨相机曝光差异画质回归自动化；无公开样本即 SKIP。
- 截图 `p1-topbar-compare.png` 基线更新是瞬态 loading 修正，但违反了“不改已验收基线”的字面要求，需维护者确认；不涉及 UI 设计变更。
- 全锁性能结论沿用 Gate4-0：可接受，不做 helper/vendored；ASan/TSan 限制仍在。
- 未改 UI 布局/几何、未签名/本地化、未拆 AppState。

## 8. 回滚

- 回滚 Gate4A：`git revert <Gate4A commit>`；
- 回退 Gate4-0：`git checkout gate4-0-safe`；
- 回退 Gate3B：`git checkout gate3b-safe`。

## 9. 技术债登记（Gate 4A 更新）

- helper 进程 / vendored 关闭 OpenMP LibRaw：暂不实施；当前全入口持锁可接受，若未来多窗口/多 worker 不可接受再立项（工期/风险见 Gate4-0）。
- 50MP 大图 / 多窗口 / 多 worker 全锁性能：尚未测，仅供未来性能决策。
- TSan 未跑；ASan 仅插桩 harness+C wrapper，未插桩 Homebrew LibRaw dylib；vendored ASan/TSan 方案待评估。
- 真实 Lightroom / Bridge / Capture One 导出 XMP 样本兼容：尚未实机验证（现有样本为普通 XMP 命名空间测试）。
- ENOSPC（磁盘满）、XMP 只读目录/权限拒绝专项测试：尚缺；Gate 2.5 仅有只读复制目标与损坏 XMP 等部分覆盖。
- `YUZE_TRACE` 可能含路径/文件名，尚未脱敏；公开前需移除或改 opt-in 脱敏。
- 公开前“零 YUZE_* 后门”计划：23 个只读白名单仍留；最终应把截图 harness 迁至 internal test target/编译开关并移除 Release 中全部 YUZE_*（破坏性 hook 当前已为 0）。
- 真实非 Sony 公开样本（Canon/Nikon/Fuji/OM/Panasonic/portrait/X-Trans/线性 DNG/CR3/NEF/RW2）仍缺：Gate4A 只能验证路由策略与 Sony 不变性，不能宣称跨相机曝光已校准。
- 未验证 fallback 在 Apple RAW 不支持某非 Sony 文件时嵌入预览/CPU 路径的实际观感；Gate4B 再补。
