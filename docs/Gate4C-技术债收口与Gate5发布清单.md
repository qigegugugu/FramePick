# Gate 4C：支持矩阵收口、技术债分级、零 YUZE 迁移与 Gate 5 发布清单

- 日期：2026-12-22
- 分支：`stability/gate4`
- 范围：**文档/测试/验证收尾，不进入 Gate 5 代码施工**；不改 UI 布局/视觉、不拆 AppState、不签名/本地化、不做 helper/vendored。
- 保留前序报告：Gate3-0、Gate3A、Gate3B、Gate4-0、Gate4A、Gate4B、Gate4.5、Gate4.6 文件不删除。

## 1. 公开版支持矩阵（准确措辞）

| 类别 | 状态 / 证据 |
|---|---|
| Sony ILCE-7S ARW | 已有 Sony 校准基线，保持不变（GPU gain 2.15 / Sony S 曲线；CPU Sony 2.1/no_auto_bright） |
| Canon EOS R CR3 | **单样本平均亮度 gain 校准**（GPU gain 2.02；512px mean 62.9→65.3，Δ+2.4；RGB Δ -4.1/+3.9/+6.3） |
| Canon EOS R6 CR3 | **单样本平均亮度 gain 校准**（gain 2.31；mean 108.7→111.4，Δ+2.6；RGB Δ -9.8/+5.8/+7.5；仅此一份 CRAW 样本，未做变体专项） |
| Nikon D70s NEF | **旧机型单样本平均亮度 gain 校准**（gain 1.28；mean 133.5→133.9，Δ+0.4；RGB Δ +4.1/-0.9/+1.3）；不代表现代 Nikon Z/D |
| Olympus E-10 ORF | **旧机型单样本平均亮度 gain 校准（证据弱）**（gain 1.15；mean 119.4→119.8；RGB Δ +10.0/-2.9/+5.3；嵌入预览仅 160×120） |
| Panasonic DMC-LX7 RW2 | **旧机型单样本平均亮度 gain 校准**（gain 1.67；mean 103.8→105.3；RGB Δ +1.7/+0.9/+7.3）；不代表现代 Panasonic |
| Fujifilm S5000 RAF | **旧 SuperCCD 非标准 CFA → 回退 Apple RAW/嵌入预览**；不是 X-Trans/Fujifilm RAF 验证。实测 CIRAWFilter `supports=false`，实际首屏为嵌入 JPEG 预览 1280×960、179ms、mean≈89.4、flip=0、无黑屏 |
| 其他未校准 Bayer | neutral GPU（不套 Sony 曲线），一次性未校准日志 |
| 真正 X-Trans RAF / Fujifilm 现代机型 | **未验证 SKIP**（Fuji S5000 不能代替） |
| portrait flip=5/6 RAW | **未验证 SKIP**；只有 CGImage 翻转单测，不宣称 RAW 方向验证 |
| 线性 DNG / 非 JPEG 预览 / 缺失预览 / 非标准 pitch | **未验证 SKIP**（DNG 下载不完整，已删除） |
| 其他品牌/型号/ISO（Canon R5/R6II、Nikon Z/D、OM-1、Sony A7IV/RV 等） | **未验证/未校准**；未校准 Bayer 走 neutral GPU，不能宣称现代全品牌 |
| JPEG/HEIC ImageIO fallback | 已有合成 JPEG ImageIO full/downscale Swift 测试通过；不是 RAW 校准 |

**术语：**“校准”= 特定型号、单张公开样本、512px mean 的曝光增益补偿。不是完整色彩科学、不是逐 ISO/逐光源白平衡、不是所有机型保证；残余 RGB 通道差仍存在。Olympus E-10 预览极小，证据弱；D70s/LX7 为旧机型；Canon 仅 EOS R/R6 单样本；Fujifilm S5000 为旧 SuperCCD 非标准 CFA。

### CPU fallback 明示

CPU LibRaw fallback 尚未按型号校准：Sony 使用原 `bright=2.1/no_auto_bright=1` 配置；所有非 Sony 走通用安全默认（`no_auto_bright=0, bright=1.0`，LibRaw 默认 gamma）。**同一非 Sony 文件的 GPU profile 与 CPU fallback 曝光/色彩可能跳变**，需要后续按品牌/型号/ISO 增加 CPU profile 或让 CPU fallback 走嵌入 JPEG 匹配；本轮仅文档标注，未改代码。

### Fujifilm S5000 fallback 验证（Gate4.6 收尾）

- `GPURawRenderer.supports=false`（`gpuBlockedTable` 命中 `fujifilm|s5000`）；`GPURawRenderer.render` 返回 nil，不能走洋红 neutral GPU；
- `AppleRawRenderer.supports=false`（本地 XCTest 用 env 实测）；
- 实际路径：嵌入 JPEG 预览（`extractPreview`）→ 首屏 1280×960、179ms；`YUZE_AUTOTEST_FULLRAW=1` 时 zoomraw ok=false/fullraw applied=false（无可用 2012×1521 RAW 高质量路径，耗时 30s 的 CPU/预览重试应视为已知限制，不能宣称高质量 RAW 成功）；
- 预览颜色：`testCrossBrand...` 诊断 mean 89.4 / p5 13.6 / p95 217.1 / RGB 86.3/92.3/70.3，无 GPU 洋红；selftest 首屏非空、flip=0；截图采集尝试抓到 tooltip window（458×40）而非主窗口，**未取得完整主窗口截图**，需 Gate4B/4C 补一个可靠窗口截图；未发现黑屏/崩溃的日志证据；
- 可选测试：`FRAMEPICK_FUJI_S5000_FILE=<RAF> swift test --filter testFujiS5000FallbackPathOptionalLocalFixture`（env 缺失 XCTSkip）。

## 2. 技术债分级

### P0：发布 blocker（Gate 5 必须处置，本轮不施工）

1. **零 YUZE 后门计划**：当前 Release 破坏性 hook=0、`check_release_no_test_hooks` scan=0，但仍保留 23 个只读 YUZE_* 白名单；发布前决定全部移除或最小只读白名单（带 opt-in/文档/隐私说明），最终 Release 零 YUZE_* 或零路径泄露。
2. **签名 / 公证 / 干净机器验证**：尚未签名/公证；Gate 5 在干净 macOS 14 验证安装、首次启动、Gatekeeper、更新、卸载/回滚；本轮不做。
3. **真实 Lightroom / Bridge / Capture One XMP 样本**：尚缺外部真实导出的 XMP/合并行为测试；不能拿普通 XML 测试替代。
4. **ENOSPC / XMP 只读目录**：磁盘满、只读目录/权限拒绝需专项测试；Gate 2.5 虽有部分只读复制与损坏 XMP 覆盖，不足 Gate5。
5. **`YUZE_TRACE` 脱敏**：可能含 path/file name；Gate 5 需 Release 移除或显式 opt-in 脱敏。
6. **ASan dylib / TSan 记录**：ASan 只插桩 harness+C wrapper，未插桩 Homebrew LibRaw dylib；TSan 未跑（libomp 兼容/时间限制）。公开文档必须保留此限制，不宣称线程安全证明。

### P1：后续质量/覆盖

- 更多现代机型公开样本与 profile：Canon R5/R6II、Nikon Z/D、Fujifilm X-Trans、OM-1、Sony A7IV/RV 等；
- portrait flip=5/6 RAW、线性 DNG、非 JPEG/缺失预览、非标准 pitch；
- 50MP 大图 / 多窗口 / 多 worker 全锁性能复测；
- CPU fallback 按型号/ISO 校准（与 GPU 跳色问题）；
- 可靠窗口截图验证 Fuji S5000 fallback 全屏（不仅取 tooltip）；
- `ui_image_diff.py` 人工确认基线机制：阈值 18（800px mean abs RGB）目前最大实测 PASS 约 12.48，不能单靠阈值掩盖视觉回退；Gate4A 归档过 loading-spinner 旧基线；后续基线更新必须保留归档与 diff 说明，并人工查看新图。

### P2：架构/长期

- helper 进程 / vendored 关闭 OpenMP LibRaw（Gate4-0 结论：当前全锁可接受，暂不做；多窗口/多 worker 不可接受时再评估）；
- 完整格式矩阵与更多 CC0 来源自动化；ENOSPC/XMP 只读等扩展覆盖。

## 3. 样本来源、许可证、失败记录

- 仅下载到 `/tmp/framepick-format-matrix/`，**不入库、不打包、不提交**；用户 `~/Downloads/raw-brand-samples/` 检查两次不存在，未读取其他私人目录。
- raw.pixls.us **CC0 1.0** 样本（可记录 URL/SHA256）：Sony ILCE-7S ARW、Canon EOS R6 CR3、Nikon D70s NEF、Fujifilm FinePix S5000 RAF（不是 X-Trans）、Olympus E-10 ORF、Panasonic DMC-LX7 RW2。下载 hash 与 fixtures 清单一致，文件大小见 Gate4.6 报告。
- Canon EOS R 单张 `canon.cr3`：Photoprism 公共示例，**许可证未确认，仅本地测试**；**不把其 SHA256/数据写入仓库公开文档**。无完整窗口截图，不提交。
- `linear.dng`（raw.pixls.us Adobe DNG Converter 样本）下载 6,193,902/6,193,906 bytes 差 4B，已删除并 SKIP；未作为 fixture。
- portrait flip=5/6 RAW、真正 X-Trans RAF、非 JPEG 预览、缺失预览、非标准 pitch：无公开/合成样本，显式 SKIP；不伪造通过。
- 未提交任何本地样本、个人照片或路径数据。

## 4. 零 YUZE 迁移计划（Gate 5 施工，本轮不实施）

1. 将 `scripts/ui_regression.sh` / screenshot capture 依赖的环境 hooks 全迁到 **InternalTest 专属构建目标/编译开关**（Release 不编译）；只读 YUZE 白名单最终清 0 或逐项安全审查；
2. `YUZE_TRACE`：Release 移除或改为显式 opt-in 的脱敏日志（只保留 basename/hash，不含完整路径）；
3. `YUZE_AUTOTEST*`、`YUZE_START_COMPARE*`、`YUZE_ZOOM_START` 等破坏性 hook 保持 Release=0；Gate 5 最终检查破坏性 hook、只读 hook、符号/字符串扫描；
4. README 隐私说明覆盖：无遥测、无自动上传、测试 hooks 不在 Release、日志不泄露路径；
5. 重新跑 Release hook scan=0、破坏性 scan=0、签名/公证、干净 macOS 14 安装测试，并保留 InternalTest 截图回归。

## 5. Gate 5 发布 checklist

- [ ] Release hook scan=0；破坏性 hook=0；只读 YUZE 最终策略落实（零 YUZE 或最小白名单+说明）
- [ ] 签名+公证状态确认；干净 macOS 14 安装/启动/Gatekeeper 验证
- [ ] 真实 Lightroom / Bridge / Capture One XMP 样本往返测试
- [ ] ENOSPC、XMP 只读目录/权限失败测试
- [ ] `YUZE_TRACE` 脱敏或 Release 移除验证
- [ ] ASan dylib/TSan 限制文档更新（不宣称证明线程安全）
- [ ] 隐私说明写作与 README/支持矩阵一致
- [ ] Swift 全测试、check_libraw_locks、InternalTest 截图回归 rc=0
- [ ] 支持矩阵无夸大：未验证 SKIP 品牌/格式明确列出

## 6. 本轮验证与未完成

- `swift test`（env 未设，4 skipped，0 fail）与新增 optional Fuji fallback 测试通过（`FRAMEPICK_FUJI_S5000_FILE`）；
- `python3 scripts/check_libraw_locks.py` PASS；Release hook scan=0；InternalTest 截图回归 rc=0、14 PASS（Gate4.6 状态稳定轮询，未改 UI）；
- 本轮只改文档/测试；不改生产 UI/曝光代码、不签名/本地化、不进入 Gate5 代码施工；
- 未完成：Gate5 的签名/公证/零 YUZE/真实 XMP/ENOSPC/干净机器验证；Fuji S5000 完整窗口截图；CPU fallback profile；现代机型与 X-Trans/portrait/线性 DNG 样本。
