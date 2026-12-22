# Gate 6-0：P1 泛用性样本盘点与只读诊断

- 分支：`stability/p1-generality`（从 `main` / v1.0.2 42ca5f1 切出）
- 日期：2026-12-22
- **只读盘点/诊断，未改生产代码。**
- 数据来源：
  - 用户本轮明确给出的 12 个 `~/Downloads/...` 测试文件（仅读取这些明确路径，未扫描其他私人目录）；
  - 既有 `/tmp/framepick-format-matrix/` 公开 CC0 样本（Sony ILCE-7S、Canon EOS R/R6、Nikon D70s、Fuji S5000、Olympus E-10、Panasonic DMC-LX7）。
  - 样本只在 `/tmp` 建立 symlink/夹具，不提交、不打包。
  - 用户路径 `Fujifilm - X-E5 - 14bit compressed (3_2).RAF` 实际文件名为 `Fujifilm - X-E5 - 14bit lossless compressed (3_2).RAF`；已按实际文件路径读取，未把之前的“inspect error”当作格式失败。

## 1. 找到清单（本轮新样本，主要现代机型）

| 别名（/tmp/gate6-modern） | Make / Model | 格式 | dims | flip | GPU | 预览 JPEG | Apple RAW 512px | 当前 GPU/512px mean vs JPEG mean |
|---|---|---|---:|---:|---:|---|---:|---:|
| `sony_ilce7m5.arw` | Sony ILCE-7M5 | ARW 14bit | 7168×5120 | 0 | 1 | 7008×4672 | PASS | Sony 曲线；115.4 vs 125.6（Δ**-10.2**） |
| `canon_m200.cr3` | Canon EOS M200 | CR3 RAW | 6024×4020 | 0 | 1 | 6000×4000 | PASS | neutral；68.4 vs 113.3（Δ**-44.9**） |
| `canon_r6m3_raw.cr3` | Canon EOS R6 Mark III | CR3 RAW | 6959×4639 | 0 | 1 | 6960×4640 | PASS | neutral；78.0 vs 98.4（Δ**-20.4**） |
| `canon_r6m3_craw.cr3` | Canon EOS R6 Mark III | CR3 CRAW | 4319×2879 | 0 | 1 | 4320×2880 | PASS | neutral；79.5 vs 91.4（Δ**-12.0**） |
| `nikon_zfc.nef` | Nikon Z fc | NEF 12bit lossless | 5600×3728 | 0 | 1 | 5568×3712 | PASS | neutral；73.8 vs 103.8（Δ**-30.0**） |
| `panasonic_gh7.rw2` | Panasonic DC-GH7 | RW2 4:3 | 5792×4352 | 0 | 1 | 1920×1440 | PASS | neutral；97.7 vs 124.6（Δ**-26.9**） |
| `panasonic_s1m2.rw2` | Panasonic DC-S1M2 | RW2 3:2 | 6008×4008 | 0 | 1 | 1920×1280 | PASS | neutral；128.1 vs 154.3（Δ**-26.3**） |
| `panasonic_s1m2_1.rw2` | Panasonic DC-S1M2 | RW2 3:2 高像素 | **12008×8008** | 0 | 1 | 1920×1280 | PASS | neutral；129.4 vs 154.6（Δ**-25.2**） |
| `fuji_xe5_comp.raf` | Fujifilm X-E5 | RAF 14bit lossless compressed | 7752×5178 | 0 | **0** | 4416×2944 | PASS | 真 X-Trans；GPU 拒绝（非 Bayer），实际 Apple RAW 路径 |
| `fuji_xe5_uncomp.raf` | Fujifilm X-E5 | RAF 14bit uncompressed | 7752×5178 | 0 | **0** | 4416×2944 | PASS | 真 X-Trans；GPU 拒绝，Apple RAW |
| `fuji_xt30m3_comp.raf` | Fujifilm X-T30 III | RAF 14bit compressed | 6264×4176 | 0 | **0** | 4416×2944 | PASS | 真 X-Trans；GPU 拒绝，Apple RAW |
| `fuji_xt30m3_uncomp.raf` | Fujifilm X-T30 III | RAF 14bit uncompressed | 6264×4176 | 0 | **0** | 4416×2944 | PASS | 真 X-Trans；GPU 拒绝，Apple RAW |

`FMT` 检查：上述全部 `ok=1`、errorCode=0、preview=1、flip=0、decode=yes（含 compressed X-E5，修正实际路径后）。X-Trans `bayer=no`、`supportsGPU=0`；所有新样本 `AppleRawRenderer.supports` 经测试均 PASS（X-Trans 实际走 Apple RAW，并非 GPU neutral；S5000 是例外，见下）。

### 既有样本（/tmp，同样盘点）

- Sony ILCE-7S ARW（2784×1872，flip0，gpu1，preview 1616×1080，Sony 曲线，mean 154.2 vs 146.3，Δ+7.8）
- Canon EOS R（6742×4498，gpu1，neutral→已校准 2.02，mean 65.3 vs 62.9，Δ+2.4）
- Canon EOS R6（3407×2271，gpu1，neutral→已校准 2.31，mean 111.4 vs 108.7，Δ+2.6）
- Nikon D70s（3039×2014，gpu1，neutral→已校准 1.28，mean 133.9 vs 133.5，Δ+0.4）
- Olympus E-10（2256×1684，gpu1，neutral→已校准 1.15，preview 仅 160×120，mean 119.8 vs 119.4）
- Panasonic DMC-LX7（1384×1384，gpu1，neutral→已校准 1.67，mean 105.3 vs 103.8）
- Fujifilm FinePix S5000（2500×2499，flip0，`supportsGPU=1` 但属于旧 SuperCCD 非标准 CFA，已 **block GPU**；Apple RAW **false**；实际嵌入预览 1280×960 → CPU half 2012×1520 `CPU 回退 · 非标准 RAW`；首屏约 179–202ms；不洋红，未发现黑屏）

## 2. 缺失 / 未覆盖（明确 SKIP）

| 目标 | 状态 |
|---|---|
| 现代 OM System（OM-1 / OM-5 等） | **缺**（只有旧 Olympus E-10；不能代表现代 OM） |
| portrait flip=5/6 真实 RAW | **缺**（本轮所有新/旧样本 flip=0） |
| 线性 DNG | **缺**（之前 raw.pixls DNG 下载不完整已删除） |
| 非 JPEG 预览 | **缺**（所有已测样本 preview JPEG） |
| 缺失预览 | **缺** |
| 非标准 pitch | **缺** |
| Canon 双像素单独变体 | **缺**；Canon CRAW 已有（EOS R6 Mark III），CRAW 目前 inspect/unpack/decode 通过，不是拒绝 |
| 真正的 Fujifilm X-Trans | **已补 4 张**（X-E5 compressed/uncompressed、X-T30 III compressed/uncompressed） |
| 更多现代 Nikon（Z8/Z9/Z6III 等） | 只有 Z fc 一张 |
| 更多现代 Sony（A7IV/RV 等） | 只有 ILCE-7M5 一张（Sony 曲线）；旧 ILCE-7S 一张 |

## 3. 问题分类 / 最小修复建议（Gate6A，待确认后实施）

1. **现代 Sony 仍用 Sony 曲线**：ILCE-7M5 512px mean Δ-10.2（偏暗约 10/255），比老 Sony 样本的 Δ+7.8 不同；`CameraExposureProfile` 的 Sony 是按旧样本校准的全局 Sony 曲线。建议：为 ILCE-7M5 增加具体型号/样本级 gain profile（不能改已发布 Sony 基线）；测量首屏/zoom/full 后确认。
2. **现代非 Sony Bayer 全部为 neutral，明显偏暗**：Canon M200 Δ-44.9（最严重），Canon R6 Mark III RAW -20.4 / CRAW -12.0，Nikon Z fc -30.0，Panasonic GH7 -26.9、S1M2 -26.3/-25.2。Gate4.6 profiles 仅覆盖旧型号，**这些现代型号不能算已校准**。建议新增可配置 profile，先按具体型号/样本校准 gain，再记录 residual RGB；注意 CRAW 与 RAW 是不同型号条目（同一 Model 但不同 dims/编码，必要时按 file kind 区分）。
3. **真 X-Trans 路由**：4 个 RAF 全部 `supportsGPU=0`、`bayer=no`、Apple RAW supports PASS；当前实际路径应走 Apple RAW，不走 GPU neutral，符合安全路由。建议 Gate6A 用真实样本验证 Apple RAW 产物不洋红/不黑屏、方向/裁切一致；不应把它们塞进 GPU。
4. **Canon CRAW**：EOS R6 Mark III CRAW `cb_inspect` gpu=1、bayer=yes、decode=yes；不是“CRAW 必然非 Bayer/拒绝”。建议保留其 GPU 路径 + 校准 profile；不要按扩展名硬编码 CRAW 禁用。
5. **高像素/性能**：Panasonic S1M2 12008×8008（约 96.1MP）新样本；尚无 50MP+/多窗口/9 图 performance 数据。建议 Gate6A 测首屏/zoom/full/连续翻页与 9 图对比，数据决定是否 P2 helper/vendored。
6. **S5000**：已是正确安全 fallback（Apple false → 预览 + CPU half），不是新问题；保留。
7. **flip/portrait、线性 DNG、非 JPEG/缺失预览、非标准 pitch、现代 OM**：无样本，**未验证**，不伪造；后续找不到样本则保持 SKIP/未校准标注。

## 4. 时序/方向/黑屏补充

- 本轮对所有新样本完成 C inspect + preview 属性、`supportsGPU`、`AppleRawRenderer.supports`、512px 预览/GPU 平均亮度与通道差；全部新样本 flip=0，无 portrait RAW 可验证方向。
- 未对新样本逐一做首屏/zoom/full Release 时序测量（本轮 Gate6-0 只读盘点；旧 Canon EOS R：Gate4.5 首屏 111ms、zoom 15ms、full 101ms；Gate4.0 Sony/旧样本数据仍有效）。这标记为 Gate6A 的第一项测量，不用猜测填充。
- 新 `neutral`/Sony profile 的 512px 说明：上述 GPU mean 是当前 profile 的实时统计；未把旧型号校准值外推到新样本。X-Trans GPU 路径为 nil，故不计 Δmean，实际 Apple RAW 路径已 support PASS。
- 未观察到新样本黑屏/洋红（X-Trans 走 Apple；S5000 旧问题已处理）；但 Apple RAW 输出的 512px 色差/方向未量化，需 Gate6A 补测。

## 5. 结论

- 找到：现代 Sony ILCE-7M5、Canon M200/R6 Mark III RAW+CRAW、Nikon Z fc、Panasonic GH7/DC-S1M2（含 96MP）、真正 Fujifilm X-Trans RAF 4 张；旧样本照旧。
- 主要问题从“无法获得样本”转为 **现代非 Sony neutral profile 偏暗未校准（Δ可达 -45）**、现代 Sony 新样本与原基线差 -10；X-Trans Apple RAW 路由已经正确拒绝 GPU，待验证颜色/方向；CRAW 被正常接受。
- 缺失：现代 OM、portrait RAW、线性 DNG、非 JPEG/缺失预览、非标准 pitch、Canon 双像素专项；全部 SKIP，不能宣称已验证。
- **Gate6-0 未改生产代码，等待确认后再进入 Gate6A 小步修复。**

## 6. 文件/回滚

- 仅新增本报告；未改源码、未改 UI、未提交样本。
- 如确认进入 Gate6A，建议以本报告为基线逐项 commit；回滚本 Gate6-0 用 `git revert <Gate6-0 commit>`。
