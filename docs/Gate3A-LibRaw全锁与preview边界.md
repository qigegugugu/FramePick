# Gate 3A：LibRaw 全入口持锁、inspect 合并、preview flip、旧 Burst 清理

- 分支：`stability/gate3`（从 `gate3-0-safe` / `7fa35e1` 继续）
- 日期：2026-12-22
- 约束：未改 UI、未跨相机曝光、未拆 AppState、未签名/本地化；未进入 Gate 3B。
- 曝光基线：`bright=2.1` / `no_auto_bright=1` / `gamm` / GPU `gain/toneGain/...` 均未修改。

## 1. 先红后绿

### Gate 3A 开始前的静态锁扫描（已红）

新增 `scripts/check_libraw_locks.py`，扫描 `birdcull_raw.c` 每个顶层函数里的
`libraw_init/open_file/unpack/unpack_thumb/dcraw_process/dcraw_make_mem_image/close`，
要求直接持 `g_libraw_mutex` 或调用所有 caller 都持锁的 `*_locked` helper：

```text
FAIL: unprotected LibRaw entry/helper(s):
  unpack_raw_locked: locked helper but caller does not hold mutex: cb_unpack_raw
  cb_free_bayer: calls libraw_* without g_libraw_mutex lock/unlock
initial_rc=1
```

修复后：

```text
PASS: every libraw_* call is under g_libraw_mutex or a verified *_locked helper (14 functions audited)
```

## 2. C 层修改（birdcull_raw.c / .h）

- **全入口持锁**：
  - `cb_unpack_raw`：`pthread_mutex_lock(&g_libraw_mutex)` 包住 `unpack_raw_locked`（init/open/unpack + rawMax 遍历）全程，之后 unlock；
  - `cb_free_bayer`：在锁内 `libraw_close`；
  - 已有 `cb_extract_preview`、`cb_decode_raw` 保持全锁；
  - `cb_raw_supports_gpu` / `cb_raw_flip` 改为调用 `cb_inspect_raw` 的薄包装，不再各自 lock/open。
- **`cb_inspect_raw(path)`**：一次持锁 open，返回 `ok/supportsGPU/flip/width/height/hasPreview/previewWidth/previewHeight/previewFormat/previewBytes/errorCode/error`；内部会 `libraw_unpack_thumb` 取预览信息（这是首屏加载变慢/压测吞吐变化的来源之一）。旧 `cb_raw_supports_gpu/cb_raw_flip` 保留 ABI 兼容。
- **错误码**：`CBRawPreview`、`CBRawImage`、`CBRawBayer`、`CBRawInspectInfo` 增加 `errorCode`（init=1、open=2、unpack/process=3、output=4、unsupported/non-JPEG=5、malloc/overflow=6、empty/invalid args=7 等），错误文本仍复制到 struct 的 `char error[256]`，没有返回静态 LibRaw 指针。
- **长度/溢出安全**：decode 路径在 `malloc(width*height*4)` 前检查宽高为正、乘法不溢出；unpack 无效/不支持 CFA 返回 errorCode=5；`snprintf` 全部带长度上限。
- **orientation**：`CBRawPreview` 增加 `flip`，`extract_preview_locked` 在 open 后复制 `raw->sizes.flip`（gate 状态下通过 cb_extract_preview 返回，不再要求 caller 再 open）。
- **不改变**：`bright=2.1/no_auto_bright/gamm/output_color/use_camera_wb` 与 GPU 曝光/色调常数完全未动。

## 3. Swift 调用点修改

- `DecodeService`：
  - 新增 `RawInspection` 缓存 `rawInspection(url)`，统一调用 `cb_inspect_raw`（一次 open，缓存路径）；
  - `rawFlip(for:)` 改为 `rawInspection(url)?.flip ?? 0`（不再调用 `cb_raw_flip`）；
  - 新增 `ExtractedPreview { data, pixelSize, flip }`；`extractPreview(url)` 返回该结构，flip 来自 `CBRawPreview.flip`；
  - `decodeFastFit` 使用 `preview.flip` 旋转，不再调用 `rawFlip`；删除了未使用的 `tinyFallback` 变量；
  - `makeBundle` 从 `ExtractedPreview` 拿 `flip`，不再二次 open；
- `ThumbnailService.syncThumbnail`：使用 `DecodeService.extractPreview(url)` 的 `flip`；不再各自 `rawFlip`；
- `GPURawRenderer.supports(url)`：改为 `DecodeService.rawInspection(url)?.supportsGPU`，减少重复 open；Bayer 上传路径使用本地 `bayer` 的 `defer { cb_free_bayer(&bayer) }`，未改上传/缓存逻辑；
- `AppState` 里三处 `DecodeService.rawFlip(for:)` 仅用于对焦元数据坐标映射（不是 preview/thumbnail），经 `rawInspection` 命中缓存后仍返回同一个 flip。

### CBRawBayer 生命周期审计

- `GPURawRenderer.renderTexture`：`cb_unpack_raw` → 检查字段 → `tex.replace(withBytes: bayer.data)` 同步复制字节到 Metal texture → scope 结束时 `defer cb_free_bayer`。**上传在 free 之前完成**；没有把 `CBRawBayer/handle/raw data pointer` 缓存或跨 Task 共享；`storeBayer` 只缓存复制后的 `MTLTexture` 和数值字段。
- `cb_extract_preview` / `cb_decode_raw`：返回 malloc 缓冲区，Swift 立即复制成 `Data` 后在 `defer` 中释放；无指针逃逸。
- `cb_inspect_raw`：无 LibRaw 指针返回，全部字段复制；`error` 为 struct 内 `snprintf` 字符串。
- 结论：**没有发现提前 free 或跨任务共享 raw handle 的现有路径**；`cb_free_bayer` 现在还会在锁内 close。未额外增加 C 侧生命周期测试（只做审计与现有 Swift 调用的并发压测）。

## 4. 旧 Burst 死代码清理

- 删除整个 `Sources/FramePick/BurstGrouper.swift`；
- 删除 `AppState.swift` 的旧 `burstGroup / keepOnlyInBurst / trashOtherBurstPeers`；
- 删除 `ContentView+TopBar.swift` 未被调用的 `confirmTrashBurstPeers`；
- 新 `BurstCoordinator` / `BurstDetector` 保持唯一入口；
- 将旧 mtime 测试替换为 `testLegacyBurstGrouperAPIWasRemoved()`：扫描 `Sources/FramePick/*.swift` 断言不存在 `BurstGrouper`、`keepOnlyInBurst`、`trashOtherBurstPeers`、`confirmTrashBurstPeers`、`func burstGroup(`，并断言 BurstCoordinator/BurstDetector 文件存在。

## 5. 测试与验证

### Swift 测试

```text
swift test
Executed 36 tests, 0 failures
```

### C 检查（CC0 夹具，不读私人目录）

```text
FRAMEPICK_LIBRAW_STRESS_RAW=/tmp/framepick-raw-stress/arw-sony-a7s.arw bash scripts/libraw_c_checks.sh
PASS: cb_inspect_raw opens a valid sample
PASS: cb_inspect_raw copies dimensions
PASS: cb_inspect_raw copies flip
PASS: valid inspect has errorCode 0
PASS: invalid path gets copied error + errorCode 2
PASS: valid preview extraction
PASS: preview flip matches cb_inspect_raw flip
INFO: sample flip=0 (not portrait; no rotation path exercised)
PASS: invalid preview path returns errorCode + copied message
PASS: invalid unpack path returns errorCode + copied message
PASS: invalid decode path returns errorCode + copied message
libraw_c_checks PASSED
```

静态锁扫描 PASS（14 functions audited）；`check_release_no_test_hooks.sh` PASS（scan=0）。

### Gate 3A 压测（同一 CC0 Sony ILCE-7S ARW，4 线程 ×1000 轮，decode every 100）

```text
FRAMEPICK_LIBRAW_STRESS_RAW=/tmp/framepick-raw-stress/arw-sony-a7s.arw \
FRAMEPICK_LIBRAW_STRESS_THREADS=4 \
FRAMEPICK_LIBRAW_STRESS_ITERATIONS=1000 \
FRAMEPICK_LIBRAW_STRESS_DECODE_EVERY=100 \
bash scripts/libraw_stress.sh
```

| 版本 / 模式 | 总轮数 | 耗时 | 吞吐 | preview | unpack | decode | 失败 | 峰值 RSS（ru_maxrss 原始值） |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Gate3-0 无锁（对照） | 4000 | 15.57 s | 256.8 iter/s | 4000/4000 | 4000/4000 | 40/40 | 0 | 67,977,216 |
| Gate3-0 全串行 harness（对照） | 4000 | 53.49 s | 74.8 iter/s | 4000/4000 | 4000/4000 | 40/40 | 0 | 51,429,376 |
| **Gate3A 全入口持锁** | 4000 | **52.89 s** | **75.6 iter/s** | 4000/4000 | 4000/4000 | 40/40 | 0 | 50,987,008 |
| Gate3A 外层全串行（冗余对照） | 4000 | 53.25 s | 75.1 iter/s | 4000/4000 | 4000/4000 | 40/40 | 0 | 51,150,848 |

结论：全入口锁后吞吐约 **75.6 iter/s**，与 Gate3-0 全串行对照一致，约为无锁的 29%；没有崩溃/错误。全锁 >3× 成本，但当前以正确性优先；如后续不可接受，按 Gate3-0 报告的 helper 进程/vendored LibRaw（关闭 OpenMP）方案再评估，未在本轮改架构。

### 截图回归

- 由于 `cb_inspect_raw` 在同一 open 中额外 `libraw_unpack_thumb`，首屏比之前慢，`ui_regression.sh` 的静置等待从 3.3s 调到 6.0s（只改 harness 等待，不改 UI/视觉）。
- `build_internal_test_app.sh` 重新构建 InternalTest；
- `FRAMEPICK_UI_OUT=/tmp/framepick-ui-gate3a-final bash scripts/ui_regression.sh`：**rc=0，14 个已归档 P1/P2 用例全部 PASS**（包括 `p2-toast-info/error` 与 compare/rating/focus）。
- 旧 4 个 `/tmp/yuze_*` fixture 缺失仍显式 skip。

## 6. 文件级 diff

- `Sources/CLibRaw/birdcull_raw.c`：全入口锁、cb_inspect_raw、preview flip、errorCode、溢出检查
- `Sources/CLibRaw/include/birdcull_raw.h`：CBRawPreview.flip/errorCode、CBRawInspectInfo、错误字段
- `Sources/FramePick/DecodeService.swift`：RawInspection cache、ExtractedPreview、preview flip 使用、tinyFallback 删除
- `Sources/FramePick/ThumbnailService.swift`：preview flip 使用，不再 rawFlip
- `Sources/FramePick/GPURawRenderer.swift`：supports 使用 rawInspection
- `Sources/FramePick/AppState.swift`：删除旧 burst API
- `Sources/FramePick/BurstGrouper.swift`：删除
- `Sources/FramePick/ContentView+TopBar.swift`：删除 confirmTrashBurstPeers
- `Tests/FramePickTests/FramePickTests.swift`：旧 Burst 测试替换为不存在断言
- `scripts/check_libraw_locks.py`（新增）：C 静态锁扫描
- `scripts/libraw_c_checks.c` / `scripts/libraw_c_checks.sh`（新增）：C 错误/长度/预览 flip 检查
- `scripts/libraw_stress.c`：模式标签更新
- `scripts/ui_regression.sh`：截图静置等待 6.0s

## 7. 未完成 / 跳过 / 风险

- **未进入 Gate 3B**：没有新增格式矩阵 fixture（Bayer/X-Trans/线性 DNG/非 JPEG 预览/缺失预览/非标准 pitch）；现有格式 fallback 的尺寸/方向/错误矩阵测试待做。
- 未跑 TSan；ASan Gate3A 后未重跑（Gate3-0 ASan 小规模未复现问题）；压力测试只用一个 CC0 Sony ARW 夹具，不能证明对所有格式线程安全。
- `cb_inspect_raw` 为了返回预览信息会 `libraw_unpack_thumb`，导致支持检查/翻页首次打开比旧路径多一次 thumbnail unpack；首屏等待调整说明可见。未把预览信息改为懒加载（如后续性能不可接受再优化）。
- 压力测试无崩溃不等于安全证明；吞吐全锁约 75.6 iter/s（Gate3-0 无锁 256.8）；helper/vendored 方案未做。
- `cb_free_preview`/`cb_free_image` 本身只 free malloc 缓冲区，不调用 LibRaw，无锁合理；`cb_libraw_version` 不持锁（只读静态版本字符串）。
- 本轮未改 UI、曝光、签名/本地化；未拆 AppState。
- 回滚：`git revert <Gate3A commit>`；回退到 Gate3-0：`git checkout gate3-0-safe`。
