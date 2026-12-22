# Gate 3-0：LibRaw 并发安全只读审计与压力测试

- 日期：2026-12-22
- 分支：`stability/gate3`（来自 `e8dbd1c Gate 2.5`，tag `gate2.5-safe`）
- 原则：只读审计 + 独立测试；**未修改 `Sources/CLibRaw/birdcull_raw.c` 及任何生产代码**；未进入 Gate 3A。

## 1. 所有 `libraw_*` 调用与 `g_libraw_mutex` 覆盖

`Sources/CLibRaw/birdcull_raw.c` 中只有一个 `static pthread_mutex_t g_libraw_mutex`（line 13）。

| 导出函数 | 内部 helper / libraw 调用 | 锁范围 | 结论 |
|---|---|---|---|
| `cb_extract_preview` | `extract_preview_locked`: `libraw_init/open_file/unpack_thumb/close` | 94-99 行 `pthread_mutex_lock`，包住 helper 全程，之后 unlock | **全锁** |
| `cb_free_preview` | 只 `free(preview->data)`，不调用 LibRaw | 无 | 安全（纯 malloc 缓冲区） |
| `cb_decode_raw` | `decode_raw_locked`: `libraw_init/open_file/unpack/dcraw_process/dcraw_make_mem_image/.../close` | 183-187 行全锁 | **全锁**（`dcraw_process` 的 OpenMP 路径在锁内） |
| `cb_free_image` | 只 `free(image->data)` | 无 | 安全（纯 malloc 缓冲区） |
| `cb_unpack_raw` | `unpack_raw_locked`: `libraw_init/open_file/unpack`，并遍历 `rawdata.raw_image` 求 max、填写 Bayer/白平衡/flip | **无锁**（300-308 行直接调用 helper） | **风险：与其它持锁/无锁 LibRaw 入口并发** |
| `cb_free_bayer` | `libraw_close((libraw_data_t *)bayer->handle)` | **无锁**（310-315 行） | **风险：与其它 LibRaw 入口并发 close** |
| `cb_raw_supports_gpu` | `libraw_init/open_file/close` | 317-329 行全锁 | **全锁**，但仅读取颜色/filters；每次重新 open |
| `cb_raw_flip` | `libraw_init/open_file/close` | 332-341 行全锁 | **全锁**，但每次重新 open |
| `cb_libraw_version` | `libraw_version()`，无实例 | 无 | 只读版本字符串，假定安全（未在锁内） |

### 1.1 无锁并发路径

- `cb_unpack_raw` 被 Swift `GPURawRenderer.unpackBayer`（`Task.detached`、多个 GPU unpack 并发）调用；`cb_free_bayer` 在 Metal 上传完成后调用。
- 两者可以与下列持锁入口真正并发：
  - `cb_extract_preview`（LibRaw 预览提取，`g_libraw_mutex` 内）；
  - `cb_decode_raw`（LibRaw CPU AHD 全尺寸 fallback，`dcraw_process` 在锁内）；
  - `cb_raw_supports_gpu` / `cb_raw_flip`（各持锁 open/close）；
  - 以及其他线程的 `cb_unpack_raw`、`cb_free_bayer`（彼此也无锁）。
- `g_libraw_mutex` 只序列化“主动持锁”的入口，对无锁 `cb_unpack_raw/cb_free_bayer` 没有排他性。源文件顶部的注释写“Serialize all LibRaw entry points with one mutex”，与实际实现不一致。
- 注释给出的无锁理由只有经验测速（4 线程 unpack+max-scan 59 files/s warm vs 21 files/s single-thread），没有并发压力/官方保证。**在证明安全前不能继续扩大无锁范围。**
- 额外边界：`cb_unpack_raw` 把 `rawdata.raw_image` 指针交给 Swift，`cb_free_bayer` 之后 Swift 不能再读取；如果 Swift 侧存在 UAF（上传与 free 竞态）不是 C 锁能覆盖，应保持现有生命周期审查；本轮未发现该问题的证据，但也未做专门 UAF 压测。

## 2. 压力测试（测试专用，不修改生产代码）

### 2.1 文件

- `scripts/libraw_stress.c` — 独立 C harness，调用公开 C API：`cb_extract_preview/cb_free_preview`、`cb_unpack_raw/cb_free_bayer`、`cb_decode_raw/cb_free_image`、`cb_raw_supports_gpu`、`cb_raw_flip`。
- `scripts/libraw_stress.sh` — 编译并运行 harness，**不默认读 `/Volumes/2T固态` 或任何私人目录**；只有 `FRAMEPICK_LIBRAW_STRESS_RAW` 指向有效文件才运行，否则明确 SKIP。
- `FRAMEPICK_LIBRAW_STRESS_SANITIZER=address|thread` 可选 sanitizer；`FRAMEPICK_LIBRAW_STRESS_THREADS/ITERATIONS/DECODE_EVERY` 控制强度。
- 夹具：**CC0 1.0 Public Domain**，raw.pixls.us：`https://raw.pixls.us/data/Sony/ILCE-7S/DSC04126.ARW`
  - 文件：`/tmp/framepick-raw-stress/arw-sony-a7s.arw`（仅本地下载，**未提交进仓库**）
  - SHA256：`a35ebb2fbec929daa5beb20d1ce5c15a8aac7b1a7a231455387f3df8a7442e07`
  - 来源清单：`radenkovic/extract-raw-preview` fixtures.yaml；raw.pixls.us 的新样本为 CC0（部分旧样本为更严格许可，此文件在清单中注明 CC0 1.0）。
- 模式：
  - `current-unlocked-unpack`：直接调用生产 API（当前无锁 `cb_unpack_raw/cb_free_bayer`）；
  - `all-serialized`：harness 外部全局互斥锁包住每个 API 调用，模拟“所有入口统一串行”的吞吐/稳定性对照；不修改生产源。
- 每线程每轮：preview → free → unpack → free → supports → flip；每 `decode_every` 轮调用 `cb_decode_raw(halfSize=1, quality=0)` 一次（half-size linear，避免 1000 次全尺寸 CPU 解码耗时爆炸）。

### 2.2 结果（当前构建，未修改生产源）

命令：

```bash
FRAMEPICK_LIBRAW_STRESS_RAW=/tmp/framepick-raw-stress/arw-sony-a7s.arw \
FRAMEPICK_LIBRAW_STRESS_THREADS=4 \
FRAMEPICK_LIBRAW_STRESS_ITERATIONS=1000 \
FRAMEPICK_LIBRAW_STRESS_DECODE_EVERY=100 \
bash scripts/libraw_stress.sh
```

| 模式 | 线程 | 每线程轮数 | 总轮数 | decode 次数 | 耗时 | 吞吐 | preview | unpack | decode | supports/flip | 失败 | 峰值 RSS（getrusage） |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| current-unlocked-unpack | 4 | 1000 | 4000 | 40 | **15.57 s** | **256.8 iter/s** | 4000/4000 | 4000/4000 | 40/40 | 4000/4000 | 0 | 67,977,216（macOS `ru_maxrss` 原始值，约 68 MB） |
| all-serialized | 4 | 1000 | 4000 | 40 | **53.49 s** | **74.8 iter/s** | 4000/4000 | 4000/4000 | 40/40 | 4000/4000 | 0 | 51,429,376（约 51 MB） |

- 两次运行都**没有崩溃、没有 error code、没有 preview/unpack/decode 失败**，`current` 约 **3.43×** all-serialized 吞吐。
- **注意**：一轮 4000 次无崩溃**不等于证明线程安全**；缺少 TSan 全量覆盖、不同文件/负载、长时间循环、低内存压力。`ru_maxrss` 是峰值 RSS，不是泄漏斜率；未做逐轮内存曲线。
- ASan（只对 harness+CLibRaw wrapper 插桩；Homebrew LibRaw dylib 本身未插桩）小规模 100×4 轮、decode every 25：current 2.04s / 64.5×? 全串行 6.20s、400/400、16/16、0 失败。**无错误不能排除 libomp/LibRaw 内部竞态**。
- TSan 未跑（Homebrew libomp + TSan 常见不兼容，且本次夹具/时间有限）；脚本保留 `FRAMEPICK_LIBRAW_STRESS_SANITIZER=thread` 选项，后续可评估。

## 3. 方案报告（Gate 3-0 决策建议）

### 3.1 复现结论

- 在本机、本 CC0 Sony ILCE-7S ARW、4 线程 ×1000 轮（含 40 次 CPU half decode）下，**没有复现崩溃/错误码**；但这不是安全证明。
- 静态审计明确：`cb_unpack_raw/cb_free_bayer` 绕过了文件自己声明的“所有 LibRaw 入口持有同一互斥锁”不变量；它们与锁内入口并发时没有互斥保护。
- 无锁带来的收益是实测 ~3.4× 吞吐（仅本负载：preview/unpack/supports/flip + 稀疏 half decode）。

### 3.2 决策：Gate 3A 先采用“全部入口统一持锁”的最小修复

理由：

1. 当前没有足够证据证明 Homebrew OpenMP LibRaw 的 unlocked `libraw_open_file/unpack/libraw_close` 可与 `dcraw_process`/预览提取并发安全；
2. 源文件顶部注释已明确说明 OpenMP LibRaw 多实例并发不安全，现在的例外与自身不变量矛盾；
3. 3.4× 是 current 对 **harness 人为全局串行** 的粗测，不等同于最终真实场景性能；先保证正确性；
4. Gate 3A 中应把 `g_libraw_mutex` 包到 `cb_unpack_raw`/`cb_free_bayer`（另可在 C 层为 `cb_raw_supports_gpu`+`cb_raw_flip` 做一次 inspect 合并，减少重复 open）；
5. 加 C 层错误码化、长度/指针安全与超时（保持 C API 兼容或加新版本 API），但**不要同时改曝光基线**（Gate 4 再做）。

### 3.3 如果全锁吞吐不可接受（备选，尚未实施）

| 方案 | 大致工期（估计） | 风险 / 说明 |
|---|---:|---|
| 全入口统一持锁（首选，最小修复） | 0.5 天（含基准/压力与错误码） | 吞吐下降（本压力测 74.8 vs 256.8 iter/s）；无并发崩溃风险，改动最小 |
| vendored/static LibRaw，关闭 OpenMP 后验证线程安全 | 1–2 天（工具链/依赖/签名/构建验证） | 需要维护第三方源码/静态库许可与构建，需重新做真实格式/内存/速度回归；不保证解除所有全局状态 |
| helper 进程/XPC 隔离 LibRaw（进程内串行或单 worker） | 2–4 天 | 崩溃隔离、并发更清晰；需要 IPC/超时/取消/子进程生命周期/错误桥接；增加内存/启动成本；需改更多 Swift 文件，不能 Gate 3A 直接大改 |
| 保持现状 unlocked（不推荐） | 0 | 证据不足；不符合自身不变量；不继续扩大无锁范围 |

**Gate 3-0 只做审计/测试/harness，未改生产 C 代码。请确认上述决策（首选全锁）后，再进入 Gate 3A。**

## 4. 未完成 / 跳过

- 未跑 TSan（libomp 兼容性/时间），ASan 仅小规模、只插桩 wrapper；Homebrew LibRaw dylib not instrumented。
- 只用一个 CC0 样本（Sony ILCE-7S ARW）；未覆盖 RAF/X-Trans/DNG/CR3/NEF/RW2 各格式并发压力。
- 未做逐轮内存泄漏曲线/长时间（小时级）稳定性；只记录峰值 RSS。
- 未修改 `birdcull_raw.c`、未做 Gate 3A/3B。
- 压力测试夹具未提交（CC0 可再分发，但当前按“fixture 不入仓库”的做法；脚本明确提示 URL/SHA256、缺失时 skip）。
