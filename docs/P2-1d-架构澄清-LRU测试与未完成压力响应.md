# P2-1d：多窗口架构澄清、LRU 引用测试、vmmap 解释与未完成压力响应

- 分支：`stability/p1-generality`
- 日期：2026-12-23
- 未改 UI/布局/AppState 拆分/签名/本地化；未改 AppleRawRenderer 架构。

## 1. 多窗口架构结论

- `FramePickApp` 使用 SwiftUI `WindowGroup`（可产生同进程多窗口）；每个窗口的 `ContentView` 拥有自己的 AppState。**应用支持同进程多窗口**（并非只能独立进程）。
- P2-1b/1c 的“多窗口”实测是 **Python 启动 2/3 个独立 FramePick 进程**，不是同进程多 window；因此 920→418MB / 1.21GB→635MB 的下降来自进程级 `NSApplication.shared.isActive` guard，仅对**独立进程的后台 app**成立。
- 现有 `startPrefetch` / `scheduleIdleFullPrefetch` 的 guard 是 **application-level** `NSApplication.shared.isActive`，**不是 key-window 级**；同进程内另一个非 key window 的 AppState 仍会通过 active 检查进行 prefetch。**同进程 key-window 级别预取限制未实现/未测**；本轮只澄清，不冒充已修。后续需要 window→AppState 的关联/window delegate 来判断 key window（不改 UI 布局）。

## 2. LRU 引用安全

- 新增单测 `testTextureCacheEvictionDoesNotDropCurrentFrameReference`（Metal 设备创建 4×4 纹理）：将 `GPURawTexture` 放入 cache 并移除 cache 后，`current`/weak 仍非 nil；`current=nil` 后 weak 变 nil。证明 **缓存驱逐只移除 cache 强引用，当前帧/对比 pane 的强引用仍保活**。
- 代码路径：`GPURawRenderer.renderTexture` 在返回前 `waitUntilCompleted`；`AppleRawRenderer` `CIContext.render` 同步；`setTexture` 的 command buffer 在等待完成后不再引用。`gpuTexCache`/`gpuRawCache` LRU 只 removeAll/removeValue，不主动 dealloc 当前保存的对象。
- **未加 addCompletedHandler/显式引用计数，也未测试正在进行的 Metal command buffer。** 该测试证明 ARC 缓存保活，不证明驱动层所有共享 surface 的生命周期；无控制台崩溃不构成证明。LRU 当前帧/对比正在使用的纹理仍保留强引用（`currentGPUImage/currentGPUFitImage/images`）；风险仍需后续引用审计。**未改 LRU 逻辑。**

## 3. 内存压力响应（未实现）

- **DispatchSource.makeMemoryPressureSource 未加**；warning/critical 不自动清缓存；未做压力下 RSS 实测。这项仍在 P2 待办，不宣称完成。
- 预算公式当前：`gpuRawBudgetBytes = min(physical/8, 2048MB)` 再与 `max(256MB, recommendedMaxWorkingSetSize/4)` 取 min。
  - 8GB Mac：physical/8=1GB，rec/4 通常更低或 floor 256MB；96MP full RGBA ≈384MB，缓存中多个 fit/纹理总和仍可能超过 1GB。
  - 16GB Mac：physical/8=2GB，rec cap 可能把它压到较低；本轮未对 8/16GB 做实测，只是公式分析。
  - 96MP full 已单并发 gate，但 full 本身 384MB 中间图 + 纹理不能靠仅 lowering cache 完全避免；需后续代理图/分档。
- 未实现按物理内存分档的具体 8GB/16GB 实测验证，不声称合理已证明。

## 4. 96MP full 降级（未实现）

- 未加“正在生成 full”状态，未加 zoom/代理图替换 full，未加取消按钮；96MP S1M2 full 仍 **9244ms**（Gate6A-3 数据，未重新测）；
- `AppleFullDecodeGate` 仍是单并发 FIFO；**两窗口同时 full 的排队时间/公平/饥饿未测**；`NSApplication.shared.isActive` 只 guard idle GPU full prefetch，不禁止用户主动 full；
- CIRAFilter 一旦开始渲染不可中断；取消只能丢弃排队（stale epoch acquire 后 release gate）或完成后丢弃，不能终止底层 API。已在前序报告写明。
- 若仍不可接受：建议 helper/vendored/限制 full 分辨率/代理图（后续，不做本轮）。

## 5. vmmap 数值解释

双窗口场景第 1 进程（8s）：

```text
Physical footprint: 134.7M   Physical footprint (peak): 710.8M
IOSurface: 602.2M virtual / 16.3M resident
Malloc Small: 70.8M   Malloc Large: 9.3M
ps RSS: 212,656 KB（同场景总 428,336 KB）
```

- IOSurface 602MB 是虚拟保留地址空间（大量 GPU/shared surfaces 预留），当时仅 16.3MB resident；不能把它当作 602MB 实际占用。但 **peak physical footprint 710.8MB 远高于当前 RSS/当前 footprint**，说明渲染/预取期间曾分配过大量物理页；RSS 快照/总 RSS 会掩盖峰值。评估内存必须同时看 peak physical footprint / vmmap，不只看 RSS。
- 同一进程当前 physical footprint 134.7MB、RSS 212MB 也有统计口径差异（RSS 含可回收/共享页；footprint 是更接近实际计费口径）；峰值 710.8MB 才是风险上限。IOSurface 之外的小项为 Malloc Small 70.8MB、Large 9.3MB、metadata/IOKit 很小。
- 该 vmmap 只是一次双窗口快照，不含 CGImage/Apple 中间缓冲逐对象分类；不把它作为所有场景的定量归因。对比视图仍使用嵌入 JPEG 预览，不是 Apple RAW 最终色；最终色以主图/100% 为准。

## 6. 文件级 diff

- `Tests/FramePickTests/FramePickTests.swift`：新增 `testTextureCacheEvictionDoesNotDropCurrentFrameReference`（import Metal）；验证 ARC 引用保活。
- 新增本报告。
- 未改生产代码/UI/AppState/Sony GPU/RawFallbackStatus/AppleRawRenderer。
- 未做内存压力源、key-window guard、96MP 进度/代理图改动（明确未完成）。

## 7. 验证

```text
swift test（无 env）                    → 54 tests, 8 skipped, 0 failures
testTextureCacheEvictionDoesNotDropCurrentFrameReference → passed
python3 scripts/check_libraw_locks.py   → PASS（17 functions）
Release hook scan / UI regression        → 前一步通过（53 tests→本轮只加测试；未改生产/UI）
```

## 8. 未完成 / 风险 / 回滚

- 同进程多窗口 **key-window 级** active 预取 guard 未实现；当前只验证独立进程；
- LRU ARC 测试通过，但未用 addCompletedHandler/命令缓冲验证，不能完全排除驱动层生命周期风险；
- 内存压力源、warning/critical 清缓存未实现；8/16GB/96MP 分档未实测；
- 96MP full 9.24s、无进度/代理图/用户取消；两窗口 full 公平/饥饿未测；
- vmmap 只一次快照、无精确分类；peak 710.8MB 与 RSS差值解释如上，不能以单一 RSS 掩盖；
- 回滚：`git revert <P2-1d commit>`；前一步 P2-1c `68bdd03`。
