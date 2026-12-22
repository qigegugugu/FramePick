# Gate 5 发布准备状态（Gate4D 后）

- 日期：2026-12-22
- 本轮完成：Gate4D；Gate5 仅做状态盘点，**未完成零 YUZE 迁移、未签名/公证、未做干净机器验证、未做真实 XMP/ENOSPC 测试**。
- 已有 README 明确：当前 DMG 为 ad-hoc 签名、未公证（Developer ID 未配置）；不假装已公证。

## 已确认（可复验）

- `swift test`（无 env）：44 tests, 4 skipped, 0 failures；可选 Fuji/S5000 测试 env 指定样本通过；
- `python3 scripts/check_libraw_locks.py` PASS（17 functions）；
- `scripts/check_release_no_test_hooks.sh` scan=0（破坏性 hook 无；23 个只读 YUZE_* 白名单仍在）；
- `InternalTest ui_regression.sh` rc=0，14 PASS（mean≤15 且 max_channel≤22，状态轮询）；
- Fuji S5000 实测：GPU blocked；AppleRawRenderer.supports=false；嵌入预览 1280×960 成功；CPU half 2012×1520；selftest fullraw 从 30s/44s 等待改为快速报告（总 3.2s）；状态 `CPU 回退 · 非标准 RAW`；主窗口截图 `docs/evidence/gate4d-fuji-s5000-main-window.png`。

## Gate 5 checklist（尚未勾选）

- [ ] 零 YUZE 后门：23 个只读 whitelist 迁 InternalTest/DEBUG；Release 零 YUZE_* 或零路径泄露；`YUZE_TRACE` 脱敏/移除（当前仍有 5 处 YUZE_TRACE 环境读取；未做）
- [ ] 真实 Lightroom/Bridge/Capture One XMP 导出样本或最小多命名空间/未知字段/多值/损坏 XML 测试（本轮未做；仅有既有 XMP 测试）
- [ ] ENOSPC、XMP 只读目录、外部并发修改专项测试（本轮未做）
- [ ] Developer ID 签名 / Notarization / Staple（未做，保持 ad-hoc；需证书/账号）
- [ ] 干净 macOS 14 Apple Silicon 构建/打开验证，无 Homebrew 依赖（未做）
- [ ] DMG 架构/依赖/签名校验与 SHA256（未做）
- [ ] 更新检查默认/关闭方式、隐私说明、诊断导出 opt-in、Release 日志脱敏（未完成）
- [ ] Gate5 README/矩阵一致性复核与最终检查单逐项勾选（未完成）

**未将未验证项标成 PASS。** 下一步应先做零 YUZE 迁移（P0）与 XMP/只读/ENOSPC 测试，再做签名/公证/干净机验证。
