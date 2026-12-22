# Apple RAW 性能优化：CIContext 直接渲染到 Metal 纹理（去掉 CPU RGBA 缓冲）

- 分支：`stability/raw-faithful`；日期：2026-12-23；未 push/未上传。
- 目标：不改 Apple RAW 色彩，不改变默认 Apple RAW 无跳变策略；去掉 `AppleRawRenderer` 的 CPU 中转。

## 修改

`AppleRawRenderer.renderTexture` 之前：

```text
CIContext.render(image, toBitmap: [UInt8] RGBA)
→ MTLTexture.replace(copy)
→ histogram
```

现在：

```text
MTLTexture (rgba8Unorm, shared)
→ context.render(image, to: texture, commandBuffer: cb, bounds: ..., colorSpace: sRGB)
→ cb.commit(); cb.waitUntilCompleted()
→ histogram
```

- 删除了 96MP 约 384MB 的临时 CPU RGBA 数组和一次整图复制。
- 输出颜色空间仍 sRGB、纹理格式仍 rgba8Unorm、宽高/方向/full pixelSize 不变。
- 没有改饱和度/对比度/固定 1.08（已在前一步移除），没有改 Sony/Apple 默认策略、RawFallbackStatus、UI。

## 实测：S1M2 96MP 12000×8000 Apple RAW（InternalTest selftest）

| 指标 | 优化前（Gate6A-3） | 优化后（本轮） |
|---|---:|---:|
| zoom | 1617 ms | **1354 ms** |
| full | 9244 ms | **2315 ms** |
| 首状态 | Apple RAW | Apple RAW（`12000 × 8000 · RAW 色彩 · Apple RAW`） |
| 进程峰值 RSS（0.1s 采样） | 未在同条件测量 | 864,976 KB（约 845MB） |
| full dims | 12000×8000 | 12000×8000 |

- 96MP full 约 **4× 加速**、zoom 约 1.2× 加速；full 从“接近不可用”改善到约 2.3s，但仍明显慢于预览；缓存/再次切换会更快。
- iPhone 12 Pro DNG Apple 512px tone 对比：优化前 mean 128.8，优化后 128.9；preview 对照 Δmean 从 +2.9 → +3.1（小幅、非目视级定性），方向/pixelSize 断言仍通过。
- 没有新增 CPU 内存大数组；但峰值 RSS 仍约 845MB，vmmap/physical peak 的后续限制仍存在。
- 未测 96MP full 与其它任务并发/多窗口排队；`AppleFullDecodeGate` 单并发仍有效。
- 需要后续：`CIContext.render` 到 MTLTexture 的纹理存储/性能在不同 Mac 上验证；可能进一步复用 command queue 而不是每次 `makeCommandQueue()`。

## 验证

```text
swift test → 56 tests, 8 skipped, 0 failures
check_libraw_locks → PASS
Release hook scan → 0
build_app / build_internal_test_app → pass
optional Apple orientation test（X-T4 / iPhone）→ passed
```

- **UI 截图回归仍未达到 14 PASS**：`/Volumes/2T固态` 未挂载、旧 `/tmp/yuze_*` fixture 缺失；只有 1 个临时 fixture PASS，其余 skip；未改 UI/基线，不能宣称 14 PASS。
- 未 push/未上传新版本。

## 回滚

`git revert <this commit>`；前一 commit `93bce5c`。
