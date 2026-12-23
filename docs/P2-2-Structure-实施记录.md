# P2-2 Structure 实施记录（2026-12-23）

- 回滚 tag：`p2-2-pre`（main `5387357`）
- 分支：`p2-2-structure`
- 本轮完成 Commit 1 的“状态逻辑 enum”部分；SettingsStore 观察分区、本地化、无障碍、10k 性能未完成。**不宣称 P2-2 完成。**

## 已完成

- `FocusPoint.isApproximateGrid: Bool`（由 FocusService 生成 RawFocus 时设置；Nikon AFPointsUsed = true）；
- `AppState.focusIsApproxGrid`、近似网格通知、ContentView 提示全部改读布尔；`areaMode` 仅作显示文本；
- `AppState.RawRendererKind { preview, librawGPU, appleRAW, cpuFallback }` + `rendererKind`；选择重置 `.preview`，Apple fit/zoom 设 `.appleRAW`，GPU full 按 supports 设 `.librawGPU/.appleRAW`；
- `AppState+SelfTest` 的 Apple RAW 等待改读 `rendererKind == .appleRAW`，不再 `statusText.contains("Apple RAW")`；
- 取消 `FocusPoint`/`RawFocus` 的成员初始化破坏：加默认 `isApproximateGrid: false`（旧测试构造仍编译）。

## 验证

```text
swift test → 58 tests, 8 skipped, 0 failures
```

## 未完成（不得视为已做）

- **SettingsStore 未新增**；AppState 仍是 48 @Published；MarksStore/TransferCoordinator/XMP/Burst 仍向 AppState 全局转发 objectWillChange；
- top bar/filmstrip/folder tree/compare 没有改按 store 观察；评分/旗标仍可能触发整体重算；
- **本地化未做**：无 String Catalog，无 zh-Hans/en 资源，无中英切换；
- **无障碍未做**：除既有 RatingView 外未新增 label/value/action；VoiceOver 未测；
- **10k/连拍性能未测**；LazyHStack/LazyVStack 原本已有，未改 ForEach/目录懒生成；
- UI 回归、Release scan、build 本轮在最终 commit 前未重新全跑（状态逻辑单测已过）。

## 风险

- 仅在 `applyFitGPUTexture/applyZoomGPUTexture/applyFullGPUTexture` 设置 rendererKind；其他路径（CPU/preview/GPU preview）可能仍是旧值 `.preview`，尚不能作为完整状态机；
- `rendererKind` 为 `@Published private(set)`；存在额外整体 AppState 通知。
