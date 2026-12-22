# Gate 4-0：全锁场景性能评估与跨相机曝光只读审计

- 分支：`stability/gate4`（来自 `gate3b-safe` / `151d821`）
- 日期：2026-12-22
- 约束：**只读评估，未改生产代码**；未进入 Gate 4A/4B/4C；未改 UI/曝光数值/签名/本地化；未拆 AppState。
- 样本：CC0 1.0 Sony ILCE-7S ARW `https://raw.pixls.us/data/Sony/ILCE-7S/DSC04126.ARW`，SHA256 `a35ebb2fbec929daa5beb20d1ce5c15a8aac7b1a7a231455387f3df8a7442e07`。仅复制 12 份到 `/tmp/framepick-gate4-fixture/` 做本地测速，**不读 `/Volumes` 私人目录，不提交仓库**。

## 1. 真实使用场景测量

对比两个 **InternalTest 构建**：
- Gate3-0 无锁基线（`gate3-0-safe` / `7fa35e1`，独立 worktree 构建）
- Gate3B 全入口持锁 + 轻量 inspect（`151d821`）

同一输出/窗口环境，独立进程 selftest：

### 单张打开与连续翻页（`YUZE_AUTOTEST=5`，12 个 CC0 ARW）

| 指标 | Gate3-0 无锁 | Gate3B 全锁 | 差异 |
|---|---:|---:|---:|
| 首个状态/首屏（日志 `SELFTEST first … ms`） | 121 ms | 118 ms | 基本相同 |
| 连续翻页 5 次（`step total`） | 38, 30, 34, 37, 32 ms — 平均 **34.4 ms/帧** | 58, 33, 30, 45, 41 ms — 平均 **41.4 ms/帧** | 约 1.2× / 约 -7 fps |
| 换算页速（缓存/预取快路径） | 约 29 fps | 约 24 fps | 仍有连续浏览能力 |
| 状态 | 11 次 RAW 缓存命中 | 同左 | 无失败 |

> 12 份文件内容相同但路径不同；状态里的“缓存命中”是 app 按路径/预取/GPU 复用后的快路径，不是随机 50MP 原片冷缓存结果。数字用于相对比较，不是通用相机性能承诺。

### 快速连播（`YUZE_AUTOTEST_HOLD=2500`，`YUZE_HOLD_DELAY_MS=800`）

| 指标 | Gate3-0 无锁 | Gate3B 全锁 |
|---|---:|---:|
| 11 帧耗时 | 402 ms | 433 ms |
| 实测连续帧率 | **27.3 fps** | **25.4 fps** |
| 相对 | — | 约 -1.9 fps（约 -7%） |

### GPU unpack / full 延迟（`YUZE_AUTOTEST_FULLRAW=1`）

| 指标 | Gate3-0 无锁 | Gate3B 全锁 |
|---|---:|---:|
| `zoomraw`（半尺寸 GPU RAW 2560×1721） | 11 ms | 21 ms |
| `fullraw` applied | 107 ms | 104 ms |
| 首个状态 | 51 ms | 53 ms |

GPU 表面 unpack 读回结果基本同量级（fullraw 104 vs 107ms；zoomraw 单次 11→21ms 有波动）；首屏/全尺寸未出现数量级退化。

### 合成压力测试（Gate3-0 报告与 Gate3B 数据）

| 模式 | 吞吐 |
|---|---:|
| Gate3-0 无锁（旧） | 256.8 iter/s |
| Gate3-0 外层全串行对照 | 74.8 iter/s |
| Gate3A 全入口持锁 | 75.6 iter/s |
| Gate3B 全入口持锁 + 轻量 inspect | **75.7 iter/s** |

合成压力（4 线程 ×1000 轮，含大量 preview/unpack/supports/flip 与少量 CPU half decode）反映全锁对多线程 decode 的串行成本约 3.4×；真实单窗口快速翻页样本中实际只下降约 7%，首屏/全尺寸基本相同。

## 2. 全锁是否可接受（Gate 4-0 结论）

**结论：可接受，继续采用全入口持锁，不在 Gate 4 大改架构。**

理由：

1. 单窗口实际浏览：首屏 118 vs 121ms；连续翻页 24 vs 29 fps；fullraw 104 vs 107ms；实测快速连播 25.4 vs 27.3 fps（约 7% 下降），仍满足快速选片；
2. 全锁消除了 c 层静态不变量矛盾（所有 LibRaw 调用都在 `g_libraw_mutex` 下）；正确性收益高于当前实测的单窗口成本；
3. 3.4× 的最坏合成压力差异主要出现在高并发 CPU decode / 多 worker 场景，当前单窗口浏览的快路径主要由预取/GPU/缓存覆盖；
4. 不宣称线程安全已证明；仍应保留压力测试与无 TSan 的限制说明。

若未来多窗口/多 worker 场景吞吐不可接受，再评估（本轮不改）：

- helper 进程/XPC 隔离 LibRaw + 单 worker 串行：约 2–4 天，需 IPC/超时/取消/错误桥接，隔离崩溃但架构改动较大；
- vendored / 静态 LibRaw，关闭 OpenMP 后验证：约 1–2 天，需构建/许可/签名/全格式回归，不保证移除所有全局状态。

## 3. 跨相机曝光只读审计

### 当前实际路径（代码事实）

- `cb_decode_raw`：所有品牌共用 `raw->params.no_auto_bright = 1; bright = 2.1f; gamm[0]=1/2.4; gamm[1]=12.92; use_camera_wb=1`；注释明确说“for these Sony ARW samples”。
- GPU Bayer 路径（`GPURawRenderer`）：所有经典 2×2 Bayer 都走同一套固定增益：`gain=2.15`、`toneGain=0.99`、`contrastK=0.90+...`、`tonePivot=0.42`、`saturation=1.08`、`exposureGain`；注释校准样本是 Sony A1/A7C II。经典 Bayer 包括 Sony、Canon、Nikon、Fujifilm Bayer、OM System、Panasonic 等。
- 非 Bayer（Fujifilm X-Trans RAF、线性 DNG 等）由 `cb_raw_supports_gpu` 返回 false，走 Apple RAW 预览/渲染与 ImageIO/内嵌预览回退；CPU LibRaw 只作为回退，但仍使用同一 `bright=2.1` 基线。
- JPEG/HEIC：ImageIO，不套 RAW 曝光基线。
- 相机 JPEG 嵌预览仍可能是 fast-fit/first-frame 显示路径，其曝光由相机决定；但 GPU/CPU RAW 最终纹理使用上述固定基线。

### 影响（按品牌）

| 品牌/格式 | 当前典型路径 | 曝光/质量风险 |
|---|---|---|
| Sony Bayer ARW | GPU（+ CPU/Apple RAW fallback） | 基线校准样本来源；风险最低 |
| OM System ORF | GPU（经典 Bayer，若 filters 通过）+ CPU fallback | 共用 Sony `bright=2.1` / GPU gain，未按 ISO/型号校准；历史有真实 ORF 样本但不等于全机型曝光验证 |
| Canon CR3（Bayer） | 若可 GPU 则 GPU；CR3 元数据/预览走 LibRaw/ImageIO | 同上；**Gate3B 无公开 CR3 样本，未验证** |
| Nikon NEF（Bayer） | 若可 GPU 则 GPU；CPU fallback | 同上；未验证 |
| Fujifilm RAF（X-Trans） | Apple RAW / ImageIO / 内嵌预览；CPU fallback | 不套 GPU gain，但 CPU fallback 仍 bright=2.1；未验证 |
| Panasonic RW2（Bayer） | 若可 GPU 则 GPU；CPU fallback | 同上；未验证 |
| Fujifilm Bayer / 其他 Bayer DNG（线性/非 Bayer） | 由 `bayer_filters_ok` 判定；线性 DNG 通常非 Bayer → Apple RAW | 线性 DNG 走 Apple RAW 已知慢路径；未验证 |
| JPEG / HEIC | ImageIO | 无 RAW 固定基线风险 |

### Gate 4A 的降级建议（本轮未改）

1. **保留 Sony 基线不动**；按 camera Make/Model 表识别已校准型号；
2. 非 Sony Bayer 不再直接套 `bright=2.1/gain=2.15`，可选：
   - 每个已知型号/ISO 用嵌入 JPEG 采样估算增益/白平衡基线（离线校准，不修改用户文件）；
   - 无校准型号的 Bayer **明确走 Apple RAW 高质量路径**（若 ImageIO 支持该 RAW 且速度可接受），或走相机 JPEG/嵌入预览作为显示基准；
   - 仅把 CPU LibRaw fallback 的 `bright/no_auto_bright` 按型号表调整，未知型号使用 LibRaw 默认或按相机 JPEG 亮度匹配；不跨品牌共用 Sony 2.1。
3. UI 只在必要处加最小文本（如“未校准 RAW 路径，按嵌入预览/Apple RAW”），不改变布局/视觉；
4. Gate 4A 必须用公开/可分发 Sony/Canon/Nikon/Fuji/OM/Panasonic 样本做曝光差异回归；缺样本显式 SKIP，不伪造；无样本的机型不宣称已校准。
5. 不改 `bright=2.1` 全局数值（保持 Sony），先让非 Sony 分出路径；避免一个常量为所有品牌背锅。

## 4. 限制、未完成、风险

- 本轮**只读评估**，未改 C/Swift 生产代码，未改 UI，未改曝光基线；Gate 4A/4B/4C 未开始。
- 仅用单个 CC0 Sony ILCE-7S ARW（12 份同内容副本）测速；**不代表 50MP Sony ARW / Canon CR3 / NEF / RW2 / X-Trans / 线性 DNG 的真实冷启动性能**。
- 无多窗口/多 worker 并发场景测试；单窗口结论只是可接受，不是吞吐证明；
- 未做 TSan，ASan 仅 wrapper，不能证明线程安全；压力测试无崩溃不等于安全证明；
- 当前跨相机曝光未校准：非 Sony Bayer 的 GPU/CPU 固定基线是已知质量风险；Gate 4A 才处理；
- 未对 `YUZE_TRACE` 做路径脱敏（Gate 4C 待办）。

## 5. 文件

本轮仅新增本报告（未改生产代码）。相关历史：
- `docs/Gate3-0-LibRaw并发审计与压力测试.md`
- `docs/Gate3A-LibRaw全锁与preview边界.md`
- `docs/Gate3B-格式矩阵与支持矩阵.md`
- `scripts/libraw_stress.c` / `scripts/libraw_stress.sh`
- `scripts/libraw_inspect_bench.c`

回滚：本报告独立 commit，无生产回滚；Gate4A 之前可用 `git revert <Gate4-0 commit>`。
