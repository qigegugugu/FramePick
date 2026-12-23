# Apple RAW Phase 1–3 最终验收尝试（2026-12-23）

- 分支：`raw-faithful-transition`；基于 `d22b4a4`。
- 回滚 tag：`raw-faithful-pre-transition` → `42c2a71`。
- 本轮只做验收，没有代码改动；未 push/未上传；未改 UI/基线。

## 1. Metal crossfade 视觉验证：未视觉验证

- 未录到 30/60fps 慢放，也没有 3–5 帧截图；无法提供旧/新 texture 同时存在、160ms alpha 渐变、旧 texture 在过渡中不被 LRU 释放的像素级证据。
- 现有证据仅：代码实现（`startMetalCrossfade`/`oldMetalLayer`/`transitionOldGPUTexture`）+ 前轮 Canon EOS R selftest smoke（first 6720×4480、zoom 2560×1707、full 6720×4480、rc=0）+ 单测。
- **不能宣称 crossfade 视觉/像素验收通过。** 仍需在能录屏的环境里做 slow-mo 验证；发布前建议补。
- 上一轮 UI 输出目录 `/tmp/framepick-ui-finalclose/` 只有 `p1-compare-rating-states.png`（不是 crossfade 证据）。

## 2. UI 截图回归补跑：本轮仍不完整

重新执行：

```text
FRAMEPICK_UI_OUT=/tmp/framepick-ui-finalclose bash scripts/ui_regression.sh
ui_rc=0
PASS: 1 (p1-compare-rating-states.png)
skip: 17
```

- 结果 rc=0 仅表示脚本跑完；**1 PASS / 17 skip 不能算 14 用例通过**。
- skip 原因：`/Volumes/2T固态` 未挂载（p1/p2 关键场景），旧 `/tmp/yuze_fm`、`/tmp/yuze_marks`、`/tmp/yuze_fast6` 等 fixture 缺失。
- **本轮未重跑完整 14 用例，发布前必须补**；未改已验收 UI/基线。
- 可用日志：`/tmp/framepick-ui-finalclose.log`；截图目录 `/tmp/framepick-ui-finalclose/`。

## 3. 旧 full 晚到 / gate 取消验证：未新增端到端覆盖

- 没有新增“选择 A → 发 full → 选 B → 旧 full 晚到 → 不写 UI/cache、gate 释放”的自动化或运行时日志证据。
- **以现有 epoch/generation guard 代码审计为准**：`ensureFullRawForCurrent` await 后检查 selectionGeneration/currentURL；DecodeEpoch 检查 stale；AppleFullDecodeGate acquire 后/render 后 stale 释放 gate。
- 仍缺实测；不能宣称端到端通过/已测。

## 验证状态

```text
swift test → 58 tests, 8 skipped, 0 failures（本轮前测，代码未变）
check_libraw_locks → PASS
build_app → pass
Release hook scan → 0
build_internal_test_app → pass（本轮）
UI regression → rc=0, 1 PASS / 17 skip（不完整）
```

## 未完成/风险（发布前必须补）

1. Metal crossfade 30/60fps 视觉证据（未做）；
2. 完整 UI 14 用例截图回归（未做，fixture/卷缺失）；
3. 旧 full 晚到/gate 取消端到端覆盖（未做）；
4. 96MP 新 crossfade 视觉/时延重测（未做）；
5. 真实鼠标/鸟眼 anchor 截图验证（未做，纯数学单测通过）。

## 回滚

```bash
git revert <this commit>       # 仅该验收文档
# 回退整个 Phase1–3：
git checkout raw-faithful-pre-transition   # 42c2a71
```
