# FramePick v1.0.2 (build 66)

- 2026-12-23 发布（GitHub，开发者未签名 ad-hoc，未公证）。
- 本版汇总 P1 泛用性、Gate6 跨品牌 Apple RAW 路由与 P2-1 性能/内存优化；合入 upstream v1.0.1 build 65 的默认启动更新检查行为（`autoCheckUpdates=true`），并修正界面版本号显示为 v1.0.2 (66)。
- DMG：`FramePick-1.0.3-arm64.dmg`；SHA256 `51ea6597a7b24711ab9bbdef89bcb3c11881d7f182d2bae718ac1f2283bb17c8`；大小约 11MB。
- 签名：ad-hoc，无 Developer ID；Gatekeeper 首次可能需要右键打开/在隐私与安全性中允许。`spctl` 本机 accepted 不能作为公证依据。

## 改动

- 非 Sony Bayer（旧单样本 GPU profile 全部停用）统一走 Apple RAW 最终路径；Sony 原 GPU 基线保留。Apple RAW 失败+CPU 失败状态 `仅嵌入预览 · Apple RAW 不可用/高质量 RAW 不可用`；非 Sony CPU 回退 `CPU 回退 · 未校准`。
- X-Trans、iPhone ProRAW 线性 DNG 走 Apple RAW；X-T4/iPhone flip=6 已验证 Apple RAW fit/zoom/full 的 pixelSize/方向；X-T4 fit/full 6240×4160 统一。
- 对比视图 9 格用嵌入 JPEG 预览（不等于 Apple RAW 最终色）；新增 `COMPARE_PANE_READY` 观测；Apple RAW full 单并发 gate（等待期间 stale epoch 会 release gate 放弃）；GPU raw budget cap 加 recommendedMaxWorkingSetSize/4；非 active app idle full 预取 guard；同进程多主窗口时保守禁用所有主窗口预取（避免非 key window 预取；代价是 key window 也停 speculative prefetch）。>50MP full 前状态 `正在生成 full`。

## 已知限制（如实）

- 96MP S1M2 (12000×8000) Apple RAW full 约 9.24s、zoom 约 1.62s；输出较大，无进度条/用户取消；`AppleFullDecodeGate` 单并发 FIFO，两窗口同时 full 的排队/公平/饥饿未测。CIRAFilter 渲染一旦开始不可中断，取消只丢弃等待/结果，不能终止底层渲染。
- Apple RAW 未逐型号校色，亮度/色彩可能与相机 JPEG 有差异：OM-1 +4.2、Z6 +1.5、G9 -4.8、5D4 -13.7、GR3 -12.1、DJI -13.2、EOS R -2.0、M200 -8.2、R6 Mark III RAW -16.2/CRAW -10.5（512px mean 旧数据；单样本）。
- 9 图对比和 9 页内存数据：9/9 preview ready 2.73s，RSS ~573MB（active-app prefetch guard 后的单次采样）；双/三独立进程 RSS ~418/635MB（guard 后）。同进程 WindowGroup 双窗口 RSS/peak 未实测；多窗口时保守禁所有预取（key window 也会失去预取）。
- 内存压力响应（DispatchSource.makeMemoryPressureSource）未实现；command buffer 级 LRU 未验证（仅 ARC 保活测试 + waitUntilCompleted/CIContext.render 同步路径说明）；vmmap 峰值 physical footprint 可远高于 RSS（曾测 710.8MB vs RSS 212MB/总 428MB），不应只看 RSS。
- 真实 Lightroom/Bridge/Capture One XMP 样本未测；ENOSPC 仅 XMP hdiutil 自动测试；GUI 只读 XMP 提示、冲突二次确认、退出未落盘等手工项未全部验证；无真正干净 macOS 14 机器验证。
- 缺失样本仍 SKIP：独立 flip=5、通用（非 Apple）线性 DNG、非 JPEG 预览、缺失预览、非标准 pitch、Canon 双像素；Fujifilm S5000 仅旧 SuperCCD 非标准 CFA（预览/CPU 回退，不是 X-Trans）。
- ExifTool 可选 LZMA/Brotli codec 因依赖 Homebrew 已移除；常规 RAW EXIF/镜头/对焦、XMP Rating CLI 已用 DMG 内 ExifTool 13.55 验证。
- Release 零 YUZE_* 字符串；InternalTest trace 仅测试，路径脱敏。

包含 Gate3-0 到 P2-1f 的全部已验收修复；详见仓库 docs/ 下 Gate3-*、Gate4-*、Gate5-*、Gate6-*、P2-1* 报告。
