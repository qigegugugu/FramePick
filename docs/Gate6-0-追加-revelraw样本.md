# Gate 6-0 追加：revelraw-sample-raw-files-all 新样本盘点

- 分支：`stability/p1-generality`
- 来源：`/Users/qigegugugu/Downloads/revelraw-sample-raw-files-all/`（用户明确指定；仅盘该目录，未读其他私人目录）。
- 仅只读诊断，**未改生产代码**；只在 `/tmp/gate6-revelraw/` 建 symlink，未提交样本。
- 时间：2026-12-22。

## 1. 找到 14 个文件（C inspect + AppleRawRenderer.supports）

| 文件 / 别名 | Make / Model | dims | flip | GPU / bayer | 预览 JPEG | Apple RAW | 当前路径 / 512px mean 诊断 |
|---|---|---|---:|---|---|---|---|
| `Apple-iPhone-12-Pro.DNG` | Apple / iPhone 12 Pro | 4032×3024 | **6** | 0 / no | 4032×3024 flip=6 | PASS | 非 Bayer → Apple RAW（首个 flip=6 样本） |
| `Canon-5D-Mark-IV.CR2` | Canon EOS 5D Mark IV | 6744×4502 | 0 | 1 / yes | 6720×4480 | PASS | neutral；73.1 vs 126.0，**Δ-52.9** |
| `Canon-EOS-D60.CRW` | Canon EOS D60 | 3088×2056 | 0 | 1 / yes | 2048×1360 | PASS | C 层 decode=yes；512 统计未测（诊断 test 的扩展名列表不含 .crw） |
| `Canon-EOS-R.CR3` | Canon EOS R | 6742×4498 | 0 | 1 / yes | 6720×4480 | PASS | EOS R gain 2.02；150.2 vs 168.9，**Δ-18.7**（同一型号不同样本仍偏暗） |
| `DJI-Mavic-3-Pro.DNG` | DJI FC4382 | 4032×3024 | 0 | 1 / yes | 960×720 | PASS | neutral；79.4 vs 95.3，**Δ-15.9** |
| `Fujifilm-X-T4.RAF` | Fujifilm X-T4 | 6246×4170 | 0 | **0 / no** | 4416×2944 | PASS | 真 X-Trans → Apple RAW，不走 GPU |
| `Nikon-Coolpix-P1000.NRW` | Nikon Coolpix P1000 | 4624×3470 | 0 | 1 / yes | 4608×3456 | PASS | C 层 decode=yes；512 统计未测（.nrw 不在诊断扩展名列表） |
| `Nikon-Z6.NEF` | Nikon Z 6 | 6064×4040 | 0 | 1 / yes | 6048×4024 | PASS | neutral；80.4 vs 119.0，**Δ-38.6** |
| `OM-System-OM-1.ORF` | OM Digital OM-1 | 5220×3912 | 0 | 1 / yes | 3200×2400 | PASS | neutral；105.0 vs 149.4，**Δ-44.5**（现代 OM 已找到） |
| `Panasonic-G9.RW2` | Panasonic DC-G9 | 5208×3904 | 0 | 1 / yes | 1920×1440 | PASS | neutral；70.3 vs 114.2，**Δ-43.9** |
| `Ricoh-GR-III.DNG` | Ricoh GR III | 6020×4024 | 0 | 1 / yes | 6000×4000 | PASS | neutral；85.8 vs 103.6，**Δ-17.8** |
| `Sony-DSC-F828.SRF` | Sony DSC-F828 | 3287×2460 | 0 | **0 / no** | 640×480 | PASS | 非 Bayer → Apple RAW |
| `Sony-DSC-R1.SR2` | Sony DSC-R1 | 3925×2608 | 0 | 1 / yes | 640×424 | PASS | C 层 decode=yes；512 统计未测（.sr2 不在扩展名列表） |
| `Sony-a7III.ARW` | Sony ILCE-7M3 | 6024×4024 | 0 | 1 / yes | 1616×1080 | PASS | Sony 曲线；143.9 vs 145.1，Δ-1.2 |

- 14 个样本 C inspect `ok=1`、errorCode=0、preview 可读、decode=yes；flip 除 iPhone DNG=6 外均为 0。
- 14 个样本 `AppleRawRenderer.supports` 测试全部 PASS（X-Trans/非 Bayer 的实际路径为 Apple RAW）。
- 512px GPU-vs-preview 统计仅对测试过滤器识别的扩展名得出；CRW/NRW/SRF/SR2 四个只完成 C inspect/Apple supports，**未做 512px mean**，不伪造数据。

## 2. 覆盖变化

- **现代 OM System 已找到**：OM-1 ORF（5220×3912，gpu1/neutral，Δ-44.5）。
- **portrait flip=6 已找到**：Apple iPhone 12 Pro DNG（4032×3024，gpu0/bayer no，preview flip=6，Apple RAW PASS）。尚未验证 Apple RAW 输出方向/翻转是否与 preview 一致；这是 Gate6A 的实测项。未找到独立 flip=5 样本。
- **线性 DNG**：iPhone 12 Pro DNG 是 gpu0/bayer no 的候选，但是否严格 linear DNG 未确认；不能直接标已验证。
- 真正 X-Trans：X-T4 RAF（gpu0/bayer no、Apple RAW PASS）已加入；连同之前 X-E5/X-T30 III 共 5 张真 X-Trans。
- 非 Bayer 老 Sony：DSC-F828 SRF（gpu0、Apple RAW PASS）；Canon EOS D60 CRW、Nikon Coolpix P1000 NRW、Sony DSC-R1 SR2 给出更多品牌/格式 C 层样本。
- **仍缺**：独立 flip=5 RAW、线性 DNG 的确认、非 JPEG 预览、缺失预览、非标准 pitch、Canon 双像素专项；现代 Canon/Nikon/Panasonic/Sony/OM 各有样本，但不代表全系列。

## 3. 新样本问题分类（Gate6A 建议）

1. **现代 Bayer 普遍严重偏暗**：Canon 5D4 Δ-52.9、OM-1 Δ-44.5、Panasonic G9 Δ-43.9、Nikon Z6 Δ-38.6、Nikon Z fc Δ-30、Canon M200 Δ-44.9、Panasonic GH7/S1M2 Δ-26~27、Canon R6M3 Δ-12~20、Ricoh GR3 Δ-17.8、DJI Δ-15.9。必须加具体型号 profile（或明确安全 fallback），不能宣称 neutral 可接受。
2. **同一 Canon EOS R 型号的新样本仍 Δ-18.7**：Gate4.6 的 gain 2.02 是按单张旧样本的平均亮度校准，跨样本/光照不稳健；Gate6A 应按 ISO/场景复核，并保留“样本级平均亮度 gain”措辞，不外推为完整校准。
3. **Sony 新样本**：a7III Δ-1.2 尚可，ILCE-7M5 Δ-10.2；现代 Sony 不能自动视作已校准；需具体型号 profile。
4. **X-Trans**：GPU 0 / Apple PASS，正确不进入 Bayer GPU；需在 Gate6A 验证 Apple RAW 输出方向、颜色、无洋红、非黑屏。
5. **portrait flip=6**：iPhone DNG preview flip=6，Apple supports PASS；需要实测 Apple RAW 输出旋转/尺寸与 preview 一致（当前只到 supports + flip 字段）。
6. **高像素/性能**：Panasonic S1M2 12008×8008（96.1MP）与 Canon R6 Mark III 等现代文件还需 50MP+/9 图对比性能测量。
7. **Apple RAW 对所有样本支持 PASS**：可为 neutral 未校准路线提供安全 fallback；但非 Bayer/X-Trans 应继续走 Apple RAW，不是 GPU。

## 4. 当前状态

- Gate6-0 追加只读报告；未改生产代码、未改 UI/基线、未提交样本。
- 仍等待用户确认 Gate6-0 后进入 Gate6A 修复；建议下一步先做现代型号 profile + X-Trans/iPhone flip=6 的 Apple RAW 验证，再测高像素性能。
