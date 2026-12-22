# P2-1c：多窗口内存归因、active 预取限制与剩余风险

- 分支：`stability/p1-generality`
- 日期：2026-12-23
- 未改 UI/布局/AppState 拆分/签名/本地化；未改 AppleRawRenderer 架构。

## 1. 修改

`AppState.startPrefetch` 增加 `guard NSApplication.shared.isActive else { return }`（在取消旧 prefetch 之后）：非前台应用的 fit/zoom/相邻预取不再启动；当前显示仍走 select 路径。`scheduleIdleFullPrefetch` 已有 `NSApplication.shared.isActive` guard（P2-1b）。

其余本轮**未实施**：DispatchSource 内存压力监听、96MP full 的 zoom 代理/进度文案、AppleFullDecodeGate 公平性压力测试、LRU 引用计数/纹理释放测试。风险在下方明示。

## 2. 实测：active guard 前后的多窗口数据

同一 9 样本目录、InternalTest；RSS 为 0.5s 采样的总峰值（2/3 进程）：

| 场景 | P2-1b（guard 前） | P2-1c（guard 后） |
|---|---:|---:|
| 双窗口总 RSS 峰值 | 942,256 KB（约 920MB） | **428,336 KB（约 418MB）** |
| 三窗口总 RSS 峰值 | 1,244,000 KB（约 1.21GB） | **650,688 KB（约 635MB）** |
| 9 图完成（启动→9/9 COMPARE_PANE_READY） | 3.44s | **2.73s** |
| 9 图进程 RSS 峰值 | 692,400 KB（约 676MB） | **587,216 KB（约 573MB）** |
| Gate6C 旧 9 图 RSS | 751,552 KB（约 734MB） | — |

- 双/三窗口两进程/三进程均存活；各窗口只有当前图显示加载，非前台进程不再做相邻 fit/zoom 预取。**这是本轮实测得到的下降**（相对 P2-1b 的 920MB/1.21GB）；仍是单次 8s 采样，不是长时间稳定性结论。
- 9 图仍 **9/9 source=preview**，没有 per-pane Apple RAW/full；9 格完成总时间 2.73s（含 app 启动/compare 2.2s 延迟），不是 AppleRender 日志推断。
- UI 主线程阻塞的精确帧延迟仍未测；只测进程存活/RSS/9 格 ready 日志。

## 3. 内存归因（`vmmap -summary`，双窗口 case 的第 1 个进程，8s 后）

```text
Physical footprint: 134.7M   Physical footprint (peak): 710.8M
IOSurface: 602.2M (virtual), 16.3M resident
Malloc Small: 70.8M   Malloc Large: 9.3M   Malloc metadata: 1.2K
IOKit: 160K
```

- 双窗口场景进程 RSS 212,656 KB（另进程 210,224 KB），总约 418MB；vmmap 的**峰值 physical footprint 710.8M** 说明同一进程曾在预取/渲染中分配大块 IOSurface，随后驻留下降（RSS 低但 peak 高）。
- 最大可归因项是 **IOSurface 约 602MB 虚拟**，对应 Metal/CI 渲染纹理及共享表面（包括 Apple RAW 中间 surface）；Malloc Small 约 70.8MB、Large 9.3MB，其他较小。未为“CGImage 预览 / 原始 Data / 缩略图 / Apple RAW 中间缓冲”分别加计数器或逐对象归属，**不能给出精确分类/预算已生效的证明**。
- `gpuRawBudgetBytes` 仍是 min(physical/8, 2048MB) 再和 max(256MB, recommendedMaxWorkingSetSize/4) 取 min；本轮没有新的 8GB/16GB/96MP 档位实测。IOSurface peak 仍未解释完（可能包含 CIContext/Apple renderer 内部/驱动缓存），需后续指标。
- 结论：active guard 明显降低实际多窗口总 RSS；但 96MP 单进程的物理峰值仍可能高（Gate6A-3 数据），内存压力响应未做。

## 4. 纹理 LRU 释放安全（说明，无代码改动）

- `gpuTexCache`/`gpuRawCache` 的数组/字典删除只移除缓存强引用；当前帧/对比 pane 持有的 `GPURawTexture`（class）仍由 `currentGPUImage/currentGPUFitImage/CompareView images` 强引用，ARC 不会在引用期间 dealloc；`GPUTexture` 的 Metal command buffer 在 GPU 完成前也会保留资源（且 GPURawRenderer 在返回前 `waitUntilCompleted`；AppleRawRenderer 的 CIContext.render 是同步的）。
- 因此缓存淘汰不应让正在显示的 `MTLTexture` 立即消失；但没有引用计数/测试/显式 `addCompletedHandler` 延迟释放验证，不能宣称完全证明。**未改 LRU 或纹理释放逻辑**；这是 crash 风险，应后续补测试/引用审计。
- `gpuRawBudgetBytes` 基于 `recommendedMaxWorkingSetSize` 上限只是预算 cap，不代表 GPU 真实占用/进程 RSS；无内存压力通知。

## 5. 96MP full 降级 / 排队 / 公平

- **未实现**“先显示 zoom/代理图 + 正在生成 full”状态 UI/文案；`AppleFullDecodeGate` 仍单并发 FIFO；96MP full 实测沿用 **9244ms**（未变快）；
- 没有测两窗口同时 full 的排队等待/公平/饥饿；现有证据只有 gate 代码和 cancel 路径（排队后 stale epoch 在 render 前 release gate 并放弃）。
- **已明确**：CIRAWFilter 不可中断；取消等待可放弃/完成后丢弃，不停止已开始的底层 render。建议 P2 后续：代理图/预取上限/可取消 full/helper-vendored；本轮不架构大改。
- 对比视图仍只用嵌入 JPEG 预览，不等于 Apple RAW 最终色；最终色以主图/100% 为准（README 已有，需在后续文档持续保留）。

## 6. 文件级 diff

- `Sources/FramePick/AppState.swift`：`startPrefetch` 在取消旧任务后，非 active app 直接 return（停 fit/zoom/相邻预取）；`scheduleIdleFullPrefetch` active guard 是上一提交。
- 新增 `docs/P2-1c-多窗口内存归因与active预取收口.md`
- `README.md`：同步 active 预取/内存/9图数据与未完成限制（见下）
- 未改 UI/布局/基线、Sony GPU、RawFallbackStatus、AppleRawRenderer 架构。

## 7. 验证

```text
swift test（无 env）                    → 53 tests, 8 skipped, 0 failures
python3 scripts/check_libraw_locks.py   → PASS（17 functions）
./scripts/build_app.sh                  → pass
./scripts/check_release_no_test_hooks.sh → scan=0
./scripts/build_internal_test_app.sh    → pass
InternalTest ui_regression.sh           → rc=0，14 PASS
9 图 YUZE_TRACE=1 实测                    → 9/9 COMPARE_PANE_READY source=preview，2.73s，RSS 587,216KB
双窗口/三窗口 RSS                          → 428,336 / 650,688 KB（guard 前 942,256 / 1,244,000）
vmmap                                      → physical peak 710.8M，IOSurface 602.2M virtual
```

## 8. 未完成 / 风险 / 回滚

- **内存压力响应未做**（无 DispatchSource.makeMemoryPressureSource；无 warning/critical 清 caches）；未加按 8GB/16GB 分档参数实测。
- **96MP full 降级/进度/可取消 UX 未做**，full 仍 9.24s；两窗口 full 排队/公平/饥饿未测。
- **LRU 引用安全无自动测试/引用计数**；仅基于现有同步等待/ARC 语义说明，不能宣称已证明。这是 crash 风险，应优先补。
- 多窗口 RSS 的下降是 active guard 后单次观察；vmmap 仅一个进程、8s 快照，分类不完整。
- 非前台 guard 只检查 `NSApplication.shared.isActive`（应用级），**不是同一进程多窗口的 key window 精确判断**；多窗口测试是不同进程。
- 对比仍是嵌入预览，不是最终 Apple RAW 色；最终色以主图/100% 为准。
- 回滚：`git revert <P2-1c commit>`；前一步 P2-1b `c21d415`。
