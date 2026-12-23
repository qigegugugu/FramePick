# FramePick v1.0.3 (build 67)

- 2026-12-23 发布（GitHub，ad-hoc 未公证）。
- 默认渲染路线从 v1.0.2 的“Sony LibRaw GPU + 非 Sony Apple RAW”改为 LibRaw GPU 优先：Sony 原基线不变；Canon / Nikon / Panasonic / OM Digital / DJI / Ricoh 新增 GPU 亮度标定（品牌默认 + 机型覆盖）。Apple RAW 继续作为 Fuji X-Trans、iPhone 线性 DNG 及 GPU 不支持机型的 fallback。
- DMG：`FramePick-1.0.3-arm64.dmg`；SHA256 `6f111291089ae0d41b76f099e3b2799436d2a1d70f2da2942ec1affbbfba7648`；大小约 11MB。

## 主要改动

- 回到 LibRaw GPU 路线：Sony 原校准基线；品牌默认 gain + 已测机型 override，其余品牌未测机型沿用该品牌默认 gain；未支持 GPU 的机型仍 Apple RAW fallback。
- 缩放/切图：
  - 修复放大后切图回到 fit（不再在等待新 texture 时把 `imagePixelSize` 清成 0）；
  - 修复 followFocus 被空白 loading 帧提前消耗 selectionID；
  - 快速翻页先显示预览，停稳后直接替换最终 RAW；
  - 按钮/键盘 `+ / - / Z` 有 active focus 时以对焦点为 anchor，否则为中心；
  - **移除 crossfade**：zoom/full/preview 切换为硬替换（用户偏好）。
- Apple RAW fallback：
  - 移除固定饱和度 1.08；
  - direct-to-MTLTexture（去掉 CPU RGBA 临时缓冲，96MP full 由约 9.2s 降至约 2.3s 的历史测量）；
  - 修复 direct Metal texture 上下颠倒；
  - Apple zoom full 停稳延迟约 380ms。
- 缓存：gpuRawCache / gpuTexCache key 增加 mtime、size、nativeSize、orientation、maxPixel、colorSpace；补 cache key 与 focus anchor 单测。

## 标定方式与边界

- 标定依据是 neutral GPU 与嵌入 JPEG 的 512px mean；属亮度/gain 标定，**不是完整相机矩阵/色卡色彩校准**；
- Canon / Nikon / Panasonic / OM Digital / DJI / Ricoh 为品牌默认 + 已测机型覆盖；
- Fuji X-Trans、iPhone 线性 DNG 无 GPU 输出，仍走 Apple RAW fallback；
- 未测机型使用所属品牌默认 gain，可能仍需按样本校准；
- 部分机型（如 5D Mark IV）仅单样本标定，存在样本/ISO/光线偏差风险。

## 验证

- `swift test` → 58 tests, 8 skipped, 0 failures；
- `check_libraw_locks` PASS；Release hook scan=0；`build_app` / `build_internal_test_app` PASS；
- 硬盘挂载后 UI 截图回归：14 PASS，4 skip（filemanager/folderpicker/xmpsync/compare6 旧 `/tmp` fixtures 缺失）；
- Canon EOS R smoke：6742×4498 · RAW 色彩（LibRaw GPU）124ms；
- 已知未闭环：旧 full 晚到/gate 取消端到端测试未补；4 个 synthetic UI fixture 缺失；完整 18/18 未达成。

## 回滚

- v1.0.2 发布点：tag `v1.0.2` → `b43d378`；
- Apple 过渡前 tag：`raw-faithful-pre-transition` → `42c2a71`。
