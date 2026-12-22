# Gate 3B：inspect 轻量化、格式矩阵与支持矩阵

- 分支：`stability/gate3`（tag `gate3a-safe` = `d05dbe3`）
- 日期：2026-12-22
- 约束：未改 UI/几何、未改跨相机曝光（bright/no_auto_bright/gamm/GPU gain 不变）、未拆 AppState、未签名/本地化。
- 仅使用公开/可分发样本；缺失格式明确 SKIP，不伪造通过。

## 1. cb_inspect_raw 性能回归修复

Gate 3A 的 `cb_inspect_raw` 在一次 open 中顺带 `libraw_unpack_thumb` 以填预览信息，导致首次 open/切图变重，截图 harness 不得不把静置等待从 3.3s 调到 6.0s。

Gate 3B：

- `cb_inspect_raw(path)`：**轻量** inspect，只 open 后读 `supportsGPU / flip / width / height`，**不调用 `libraw_unpack_thumb`**；`hasPreview/preview*` 字段为 0。
- 新增 `cb_inspect_raw_preview(path)`：按需 open + `libraw_unpack_thumb`，才填 `hasPreview/previewWidth/previewHeight/previewFormat/previewBytes`。真正需要预览时 `cb_extract_preview` 仍走独立预览提取路径。
- `DecodeService.rawInspection`：
  - 缓存 key 改为 **path + mtime(ms) + file size**（`fileCacheKey`），文件替换后自动失效；
  - previewCache 也改用同样的 key；
  - 当从 MainActor 调用时，真正的 `cb_inspect_raw` C 调用在 `Task.detached` worker 上执行，调用方通过信号量等待轻量结果（不把 LibRaw 调用放在 MainActor 线程上；不在此路径 unpack_thumb）。
- 其他 LibRaw 重入口（`extractPreview`、`decodeFastFit`、`decodeRawFull`、Bayer 上传/CPU decode）原本就在 detached / DecodeService 异步路径，未改回主线程。
- `ui_regression.sh` 静置等待从 6.0s **恢复到 3.3s**，截图回归 rc=0（14 PASS），说明不再依赖 6s 掩盖 inspect 退化。

### 延迟数据（C 级，同一 CC0 Sony ARW，100 次 warm 调用）

```text
INSPECT_BENCH n=100 lightweight_ms=19.91 (0.20 ms/call, ok=100) full_ms=17.17 (0.17 ms/call, ok=100)
```

- warm microbench 下差异不大（该样本 open 成本占主导、unpack_thumb 很轻；不能把 warm 数字当作首屏收益）；
- 关键变化是 **支持/翻转检查路径不再调用 unpack_thumb**；`rawInspection` 只做轻量 open + 缓存 key 失效；
- 首屏回归实测：去掉对 unpack_thumb 的依赖后，截图 harness 恢复到 3.3s 静置仍全部 PASS。

### Gate 3A/3B 压力吞吐对比（CC0 Sony ILCE-7S ARW，4 线程 ×1000 轮，decode every 100）

| 版本 | 模式 | 耗时 | 吞吐 | 失败 | 峰值 RSS（ru_maxrss 原始值） |
|---|---|---:|---:|---:|---:|
| Gate3-0 | 无锁 unpack（旧） | 15.57 s | 256.8 iter/s | 0 | 67,977,216 |
| Gate3A | 全入口持锁（含旧 inspect） | 52.89 s | 75.6 iter/s | 0 | 50,987,008 |
| Gate3B | 全入口持锁 + 轻量 inspect | 52.82 s | 75.7 iter/s | 0 | 51,150,848 |
| Gate3-0/3A 外层全串行对照 | harness all-serialized | 53.49/53.25 s | 74.8/75.1 iter/s | 0 | 51,429,376/51,150,848 |

- 压力主耗时是 `cb_unpack_raw/libraw_open_file` 与持锁，轻量 inspect 不是压力主瓶颈；吞吐基本不变（约 75.7 iter/s）。
- 全锁吞吐仍约为旧无锁 29%；不宣称线程安全已证明。若后续不能接受，可按 Gate3-0 报告评估 helper 进程 / vendored 关闭 OpenMP LibRaw。

## 2. C 层与方向测试

- `cb_inspect_raw` 轻量：`hasPreview == 0`，不 unpack_thumb；
- `cb_inspect_raw_preview` 按需：valid CC0 sample `hasPreview == 1, previewWidth == 1616, previewHeight == 1080`；
- `CBRawPreview.flip` 与 inspect flip 一致；
- invalid path：errorCode=2、error 文本已复制（非静态指针）；
- invalid preview/unpack/decode：返回 errorCode + copied message；
- Swift `DecodeService.rotateCGImage` 单测：flip=5 与 6 均把 20×10 测试图旋转为 10×20；flip=0 保持 20×10；
- 无单独 RAW flip=5/6 样本，因此 **RAW 端 portrait flip 仍未实测**（见未完成）。
- ASan 小规模（Gate3B 后，4×100 轮，decode every 25）：current all-locked 6.08s / 400/400 preview/unpack、16/16 decode、无 sanitizer 报错；ASan 只插桩 harness+C wrapper，未插桩 Homebrew LibRaw dylib。TSan 仍未跑（libomp/TSan 不兼容/时间限制）。

## 3. 格式矩阵 fixture 清单（全部缺失时 SKIP）

目录由 `FRAMEPICK_FORMAT_MATRIX_DIR` 指定，默认 `/tmp/framepick-format-matrix`；**不读 `/Volumes`**。

| 期望文件名 | 覆盖 | 来源 / 许可 | 当前状态 |
|---|---|---|---|
| `bayer_sony_a7s.arw` | Bayer / GPU / preview / CPU / flip=0 | CC0 1.0, raw.pixls.us: https://raw.pixls.us/data/Sony/ILCE-7S/DSC04126.ARW, sha256 `a35ebb2fbec929daa5beb20d1ce5c15a8aac7b1a7a231455387f3df8a7442e07` | **已测**：ok=1 gpu=1 flip=0 2784×1872 preview=1 1616×1080 734118B, previewData/bayer/decode 均 yes |
| `portrait_flip56.arw` | portrait flip 5/6 RAW 样本 | 待补 CC0 定向样本 | 缺失 SKIP；仅 Swift CGImage flip 5/6 单测 |
| `xtrans.raf` | X-Trans（GPU 拒绝、CPU/ImageIO 回退） | 待补 CC0 RAF（raw.pixls.us X-Trans 样本） | 缺失 SKIP |
| `linear.dng` | 线性 DNG | 待补 CC0 DNG | 缺失 SKIP |
| `nonjpeg_preview.raw` | 非 JPEG 预览错误码 | 待补 CC0 TIFF/DNG 等 | 缺失 SKIP；C errorCode=5 路径已有代码/copied error 设计，缺样本 |
| `missing_preview.raw` | 缺失预览 | 待补 CC0 RAW | 缺失 SKIP |
| `nonstandard_pitch.raw` | 非标准 pitch 拒绝 | 待补 CC0 RAW | 缺失 SKIP |
| `canon.cr3` / `nikon.nef` / `panasonic.rw2` | 其他品牌 Bayer/回退 | 待补 CC0 样本 | 缺失 SKIP |

格式矩阵脚本：`scripts/libraw_format_matrix.sh`（C runner `scripts/libraw_format_matrix.c`）。现有唯一已测样本输出：

```text
FMT bayer_sony_a7s.arw ok=1 gpu=1 flip=0 dims=2784x1872 preview=1/1616x1080/734118B err=0 | previewData=yes flipP=0 | bayer=yes | decode=yes
format_matrix PASSED (available fixtures)
```

### 支持矩阵（按当前真实证据）

| 相机 / 格式 | GPU Bayer | CPU LibRaw | Apple RAW / ImageIO fallback | 仅预览 | 验证状态 |
|---|---|---|---|---|---|
| Sony ARW Bayer（CC0 ILCE-7S） | 已验证 GPU=1 / preview / decode | 已验证 | 未用该样本单测 Apple RAW | — | **已验证（C API + 单测）** |
| 其他 Sony A1/A7C II ARW | Gate 3A 前有内部真实样本历史；Gate 3B 未重新格式矩阵 | 历史 | 历史 | — | **历史经验，不在 Gate3B fixture 矩阵内** |
| Canon CR3 / NEF / RW2 / OM ORF | 未在 Gate3B 验证 | 代码 fallback | 代码 fallback | — | **未验证（SKIP）** |
| Fuji RAF X-Trans | GPU 设计上拒绝（bayer_filters_ok 排除） | 代码 fallback | ImageIO fallback | — | **未在 Gate3B 验证（SKIP）** |
| 线性 DNG | GPU 不支持/回退 | 代码 fallback | Apple RAW 已知慢路径 | — | **未在 Gate3B 验证（SKIP）** |
| 非 JPEG 预览 / 缺失预览 / 非标准 pitch | — | errorCode/path 代码有检查 | — | — | **未用样本验证（SKIP）** |
| portrait flip=5/6 RAW | — | — | — | — | **仅 CGImage flip 单元测试；缺 RAW 样本** |
| JPEG / HEIC | 不适用 | ImageIO | — | — | 既有功能；Gate3B 未新增样本 |

> README 不宣称以上未验证格式已通过 Gate3B；原来的相机/格式支持说明仍按现有 UI/历史记录，但 Gate3B 支持矩阵以本文件为准。

## 4. 文件级 diff

- `Sources/CLibRaw/birdcull_raw.c`：`inspect_raw_locked(path, includePreview)`；`cb_inspect_raw` 轻量（不 unpack_thumb）；新增 `cb_inspect_raw_preview` 按需预览信息
- `Sources/CLibRaw/include/birdcull_raw.h`：声明 `cb_inspect_raw_preview` + 说明
- `Sources/FramePick/DecodeService.swift`：inspection/preview cache key = path+mtime+size；rawInspection 从 MainActor 以 worker 执行 C call；轻量 inspect 不改 unpack_thumb；preview cache key 同步
- `Tests/FramePickTests/FramePickTests.swift`：新增 `testPreviewOrientationFlip56SwapsDimensions`
- `scripts/libraw_c_checks.c`：新增轻量/按需 inspect 断言
- `scripts/libraw_format_matrix.c`、`scripts/libraw_format_matrix.sh`（新增）
- `scripts/libraw_inspect_bench.c`（新增 microbench）
- `scripts/ui_regression.sh`：静置等待恢复 6.0→3.3
- `README.md` 与 Gate3B 支持矩阵文档：明确未验证格式与实测范围

## 5. 未完成 / 跳过 / 风险

- 缺 portrait flip=5/6 RAW、X-Trans RAF、线性 DNG、非 JPEG 预览、缺失预览、非标准 pitch、CR3/NEF/RW2 CC0 样本：SKIP；没有用私人照片凑数。
- Gate3B 未新增 Apple RAW/ImageIO fallback 的 Swift 集成矩阵测试（C API 层面只覆盖 LibRaw 入口）。
- 未验证 `cb_inspect_raw` 在 MainActor 外的实际等待对 UI 的影响；warm microbench 无显著差异，首屏恢复到 3.3s 截图等待通过，但未做精确 frame latency 仪器。
- ASan 小规模通过但未插桩 LibRaw dylib；TSan 未跑；无多格式压力验证；不宣称线程安全已证明。
- 仍未进入 Gate 3B 之外的后续工作（未做签名/本地化/跨相机曝光）。
