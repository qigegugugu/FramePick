# Raw 忠实渲染：移除 Apple RAW 固定饱和度 + 三台 Sony 四路对照

- 分支：`stability/raw-faithful`（从 v1.0.2 `b43d378` 后）；未 push/未上传新版本。
- 日期：2026-12-23。
- 内容：移除 AppleRawRenderer 固定 `saturation=1.08`；新增仅在 DEBUG/InternalTest 生效的 `YUZE_GPU_NEUTRAL` 诊断开关，用于四路对照。**Sony GPU 默认基线未改。**

## 1. 修改

- `AppleRawRenderer.renderTexture`: `CIColorControls` 饱和度 `1.08 → 1.0`。保留 `contrastGrade` 用户对比参数（默认 1.0）与可选 USM；不再给所有 Apple RAW 添加艺术饱和度。Ricoh DNG 预览→Apple RAW 的额外饱和跳变主要来自这个固定 1.08。
- `TestHooks` 新 `.gpuNeutral` 键（`YUZE_GPU_NEUTRAL`，Release 不编译字符串）；`CameraExposureProfile.gpuTone` 在 DEBUG/InternalTest env=1 时返回 `.neutral`，仅用于对照，不改默认。
- 临时对照测试已删除（不留在生产/测试代码）；未改 UI/AppState 拆分/签名。

## 2. 四路对照（同一 Sony RAW，1024px，96×96 统计）

新对照图：`/tmp/sony-compare4/contact-sheet.jpg`（临时产物，不提交）。列为：
embedded JPEG / current Sony GPU / Apple RAW（去 1.08）/ neutral GPU（无 Sony gain/S 曲线/饱和度）。

| 样本 | JPEG mean / P5 / P50 / P95 | Sony GPU | Apple RAW（去1.08） | neutral GPU |
|---|---|---|---|---|
| ILCE-7S | 145.6 / 32.7 / 180.4 / 220.3 | 153.7 / 44.8 / 187.1 / 232.6 | 148.7 / 27.8 / 195.6 / 222.6 | 105.5 / 34.3 / 127.4 / 158.6 |
| ILCE-7M3 | 144.6 / 77.6 / 142.1 / 214.2 | 143.3 / 81.8 / 138.4 / 217.9 | 148.9 / 70.7 / 149.2 / 226.7 | 99.0 / 58.9 / 93.9 / 156.5 |
| ILCE-7M5 | 124.9 / 31.9 / 99.9 / 238.6 | 113.6 / 0.0 / 82.6 / 251.0 | 124.7 / 27.3 / 97.2 / 240.3 | 80.0 / 0.0 / 59.6 / 181.9 |

- Apple RAW（去固定饱和）在各 Sony 上 mean 接近 JPEG（-0.2、+4.3、-0.2），仍不是相机 JPEG 的精确复制；
- Sony GPU：7M3 接近 JPEG；7S 偏亮 +8.1；7M5 偏暗 -11.3，P5=0 暗部压死；
- neutral GPU：明显过暗（需显示曝光归一化，不等于可直接用的“忠实 RAW”）；**“faithful RAW”不是把 gain 设 1 就完事，正常显示仍需要中性 tone mapping/曝光转换**；
- Apple RAW 去 1.08 后视觉更不艳，较接近 JPEG/中性；去掉的只是我们自己加的统一饱和度，不代表 Apple RAW 是唯一真值。

## 3. 测试/验证与状态

- `swift test` 55 tests, 8 skipped, 0 failures；`check_libraw_locks` PASS；`build_app.sh` pass；Release hook scan=0。
- **UI 截图回归本轮未能 14 PASS**：`/Volumes/2T固态` 当前未挂载、`/tmp/yuze_fm` 等旧 fixture 缺失，只有 1 个临时 fixture (`p1-compare-rating-states`) PASS，其余全部 skip。未修改/未覆盖截图基线；不能用本次结果宣称 14 PASS。
- 未 push/未上传；之前已发布的 v1.0.2 不带此修改。若采用，需要新版本（用户可决定）与完整截图回归。
- 未改 Sony baseline 数值；是否将 Sony 默认切为 Apple/中性待用户看四路图后决定。

## 4. 未完成 / 风险

- 四路对照是单张样本、1024px、含苹果 RAW 默认/无 1.08 的 96×96 统计；不是色彩科学绝对正确性/色卡 ΔE。
- neutral GPU 太暗，需要后续定义正确的中性曝光归一化；目前只是诊断列。
- Ricoh DNG 的重测未做（只基于代码移除 1.08；此前 DNG 跳变需再确认并做 512px 对照）。
- 无真实干净机/新版本构建测试；UI 回归部分 skip。
- 回滚：`git revert <this commit>`。
