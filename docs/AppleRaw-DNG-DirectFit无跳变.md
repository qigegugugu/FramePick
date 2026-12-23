# Apple RAW 默认：DNG 首次 fit 直接等 Apple RAW，不再用嵌入 JPEG 占位后替换

- 分支：`stability/raw-faithful`；日期：2026-12-23。
- 背景：用户优先要求避免色彩/清晰度跳变；默认最终渲染已切 Apple RAW（`b4449a0`，Sony 也走 Apple RAW）。
- 仍未 push/未上传。

## 改动

`AppState.shouldDirectFinalNonBayer` 去掉 `url.pathExtension.lowercased() != "dng"` 排除项：

```swift
AppConfigStore.shared.config.preferFinalNonBayer
    && !GPURawRenderer.shared.supports(url)
    && AppleRawRenderer.shared.supports(url)
```

- 现在包括 DNG（Ricoh GR III 等）在内，只要默认 Apple RAW 且 `preferFinalNonBayer` 开启，首次 fit 直接等 Apple RAW fit 纹理（loading 状态），不再先显示嵌入 JPEG 再替换。
- 应用默认 `preferFinalNonBayer=true`（AppConfig）；Sony/非 Sony 现在 `GPURawRenderer.supports=false`，因此都走 Apple RAW。
- DNG 的预览→Apple RAW 饱和度跳变（固定 1.08 已去）以及清晰度差基本消除：selftest `YUZE_TRACE=1` 的 DNG first 状态为 `6000 × 4000 · RAW 色彩 · Apple RAW`，没有 `fitPreviewDone` 日志（`legacy_fitPreview_seen=False`）。
- **代价**：DNG first paint 不再先占位，需等 Apple fit；大 DNG 可能较慢；这是“无跳变”的取舍。
- 仍保留 `useZoomPreview` 中 `fastPreviewActive` 的快速缩放占位路径（连续按住缩放时为了提高响应）；停止后仍可能以 Apple RAW 纹理替换。它不是本次 DNG 首次加载跳变，但如需彻底消灭所有切换阶段的清晰度变化，还要继续处理该 hold 路径。**未宣称全部阶段无跳变。**
- 9 图对比仍走嵌入 JPEG 预览（不是 Apple RAW 最终色），这是已知取舍；主图首屏/最终已不混用 JPEG。

## 验证

- `swift test` 56 tests, 8 skipped, 0 failures；`check_libraw_locks` PASS；Release hook scan=0；build_app/build_internal 通过。
- DNG Ricoh GR3 InternalTest selftest：first=Apple RAW，legacy fitPreview 未触发。
- UI 截图回归仍受 `/Volumes/2T固态` 未挂载与 `/tmp/yuze_*` fixture 缺失限制（此前仅 1 PASS），本轮无 UI 改动，未宣称 14 PASS。
- 未 push/未上传；已发布 v1.0.2 不含本分支的 Apple RAW 默认/DNG direct 改动。

## 未完成/风险

- hold zoom 的 fastPreviewActive 占位 → Apple 替换仍可能造成清晰度变化；若要彻底保证需改该路径并重测交互性能；
- Apple RAW full/zoom 仍慢（96MP full ~9.24s），首屏等待 Apple fit 比嵌入预览慢；
- 没有对 Ricoh DNG 的视觉截图 A/B（selftest 证明路径，不是像素级前后差）；无逐机型校色；
- 回滚：`git revert <this commit>`（前一步 `b4449a0` 默认 Apple；`ca0e5f1` 去 1.08）。
