# 默认最终渲染切换：所有 RAW（含 Sony）使用 Apple RAW

- 分支：`stability/raw-faithful`（从 v1.0.2 `b43d378` 后）；未 push/未上传新版本。
- 日期：2026-12-23。
- 用户决定：既然是 Mac 软件，最终色彩使用 **Apple RAW (CIRAWFilter)**；Sony 也走 Apple RAW 默认。

## 1. 修改

- `CameraExposureProfile.usesAppleRAWDefault = true`（新增，作为明确策略）。
- `GPURawRenderer.supports(url)`：默认返回 false（包括 Sony）→ 既有 AppState 逻辑自动让 Apple RAW 成为最终图（preview-first → Apple RAW），不再选 Sony GPU 曲线。GPU/Sony 常量仍保留作 legacy/诊断，但默认路径不选它。
- 同分支前一步 `ca0e5f1`：移除 `AppleRawRenderer` 固定 `saturation=1.08`；增加 InternalTest-only `YUZE_GPU_NEUTRAL` 诊断开关。
- 测试：Canon optional 断言改为 Apple RAW 默认；新增 `testAppleRawIsDefaultRendererForSony`；既有 Sony profile 常量仍在但仅 legacy。

## 2. 四路对照根据（`/tmp/sony-compare4/contact-sheet.jpg`）

| 样本 | JPEG mean | Sony GPU mean | Apple RAW（去1.08） | neutral GPU |
|---|---:|---:|---:|---:|
| ILCE-7S | 145.6 | 153.7 | 148.7 | 105.5 |
| ILCE-7M3 | 144.6 | 143.3 | 148.9 | 99.0 |
| ILCE-7M5 | 124.9 | 113.6（P5=0） | 124.7 | 80.0 |

结论：Apple RAW（去 1.08）在三台 Sony 上 mean 更接近嵌入 JPEG；Sony GPU 在 7S 偏亮、7M5 明显偏暗且暗部压死。neutral GPU 太暗，说明忠实 RAW 仍需中性曝光显示转换，不能简单 gain=1。用户选择 Apple RAW 色彩风格为默认。

## 3. 影响 / 未完成 / 风险

- 默认路径变为 Apple RAW 后，Sony GPU 不再默认使用；`GPURawRenderer` 路径仅保留（legacy/测试）。Sony GPU 基线未删除但不再影响默认画面。
- 默认 Apple RAW 会变慢（fit/zoom/full 走 Apple 路径）；96MP/多窗口/RSS 已知限制仍适用；无性能新测量。
- Apple RAW 不再有固定 +8% 饱和度；此前 5D4/GR3/DJI 等 Apple RAW 偏暗 -8~-17 的样本级数据仍存在，未逐型号校色。
- CPU fallback：C `cb_decode_raw` 对 Sony 仍是旧 bright=2.1/no_auto_bright=1，对非 Sony 安全默认；若 Apple RAW 失败触发 CPU，Sony fallback 仍非 Apple 色彩；状态目前按既有 RawFallbackStatus 映射（未改语义）。这一不一致仍需后续清理。
- UI 截图回归：本轮 `/Volumes/2T固态` 未挂载、旧 `/tmp/yuze_*` fixture 缺失；只 `p1-compare-rating-states` 1 PASS，其余 skip/不可比，未改截图基线。不能宣称 14 PASS。
- 测试：56 tests, 8 skipped, 0 failures；check_libraw_locks PASS；Release hook scan=0。未 push、未 bump 版本/未上传；当前 GitHub v1.0.2 还未包含此默认切换。
- 回滚：`git revert <this commit>`；前一步 saturation 修复 `ca0e5f1`。
