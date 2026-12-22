# Apple RAW 默认：缩放 hold 也去掉嵌入预览占位，避免预览→Apple RAW 清晰度/色彩跳变

- 分支：`stability/raw-faithful`；日期：2026-12-23；未 push/未上传。
- 承接 `ca0e5f1`（去 Apple RAW 1.08 饱和）、`b4449a0`（Sony 默认 Apple RAW）、`f808521`（DNG fit 直等 Apple RAW）。

## 改动

`AppState` 的 `useZoomPreview` direct-Apple 条件：

```diff
- if useZoomPreview && rawMode && !self.fastPreviewActive && self.shouldDirectFinalNonBayer(url)
+ if useZoomPreview && rawMode && self.shouldDirectFinalNonBayer(url)
```

- 这样按住方向键连续缩放/切图时，也不再先用嵌入 JPEG 缩放预览、松键后再换 Apple RAW。
- fit 已是 `shouldDirectFinalNonBayer` 直等 Apple RAW（DNG 同）；缩放现在也直接等待 2560px Apple RAW texture。
- 结果：**主图 fit/zoom 都不再出现嵌入 JPEG → Apple RAW 的占位替换**。
- 代价：按住缩放键不再即时预览；每一步要等 Apple RAW 2560px（样本测量：EOS R 417ms、OM-1 370ms、S1M2 96MP 1617ms；具体可能因缓存/机型变化）。这是“无跳变”换来的响应延迟。
- 9 图对比仍固定 preview（不混入主图/100% 最终色）；full 的按需状态、`正在生成 full` 仅 >50MP。
- 未改 Sony GPU 基线、RawFallbackStatus、UI 布局。

## 验证

```text
swift test → 56 tests, 8 skipped, 0 failures
check_libraw_locks → PASS
Release hook scan → 0
build_app / build_internal_test_app → pass
```

- UI 截图回归仍受 `/Volumes/2T固态` 未挂载、旧 /tmp fixtures 缺失限制（前次仅 1 PASS），无法验证 zoom 截图基线；本轮未改基线。
- 未实测用户按住缩放手感的帧率；仅代码路径改变。
- 未对 Apple RAW full/zoom 直接颜色 A/B；沿用之前四路对照数据（Apple 去 1.08 与 JPEG mean 相近）。
- 进一步性能优化（AppleRawRenderer 去 CPU RGBA 中转、draft mode、full 代理）尚未做；当前默认 Apple RAW 的 full 96MP 仍慢。
- 回滚：`git revert <this commit>`；前一步 `f808521`。
