# Gate 5A：Release 零 YUZE 测试 hook 与日志脱敏

- 分支：`stability/gate5`（从 Gate4D beaa6da 切出）
- 日期：2026-12-22
- 范围：仅 Gate 5A；不改 UI、不拆 AppState、不签名/公证、不做 5B XMP/ENOSPC、不做 5C 签名。

## 1. 先红后绿扫描

先清空 Release 白名单并扩展扫描：

```text
# scripts/release_yuze_whitelist.txt 只有注释（0 条）
check_release_no_test_hooks.sh（改后）→ FAIL
FAIL: YUZE_* string in Mach-O: build/FramePick.app/Contents/MacOS/FramePick
```

修复后：

```text
PASS: no YUZE_AUTOTEST literal in any of 8 Mach-O file(s)
PASS: no YUZE_TEST_TOAST literal in any of 8 Mach-O file(s)
PASS: no YUZE_AUTO_CLOSE literal in any of 8 Mach-O file(s)
PASS: no selftest entry symbol in release executable
PASS source active YUZE hooks (0; Release allowlist empty)
PASS release binary YUZE strings (0 visible, all whitelisted)
```

扫描现在覆盖 `.app` 全部 8 个 Mach-O 和资源文件，并拒绝任何 `YUZE_[A-Za-z0-9_]`；白名单文件为空，若再加条目会直接 FAIL。

## 2. 编译隔离

新增 `Sources/FramePick/TestHooks.swift`：

- 29 个原先的只读环境变量键改为 `TestHookKey` enum 数字 token；
- 唯一包含 YUZE_* 键名的字典在 `#if DEBUG || FRAMEPICK_INTERNAL_TESTING` 内；
- Release 分支只有 `env(_:) -> nil` 和 `sanitizeTrace` 的恒等 stub，**字符串不编译进 Release**；
- 原先 9 个文件中的 `ProcessInfo.processInfo.environment["YUZE_..."]` 全部改为 `TestHooks.env(.token)`；`AppState+SelfTest.swift` 原本已整体位于 `#if DEBUG || FRAMEPICK_INTERNAL_TESTING`，继续保留；
- 正常 CLI 路径不变：`FramePick.app/Contents/MacOS/FramePick /path/to/folder` 不依赖 YUZE 环境变量。

注意：`YUZE_TRACE` 的 Release 读取也移除；InternalTest 才可 opt-in。

## 3. InternalTest 日志脱敏

- `AppState.trace` / `DecodeService.trace` 输出前调用 `TestHooks.sanitizeTrace(message)`；
- 规则：将 `/` 开头连续 token 替换为最后路径分量（basename），不保留完整绝对路径；普通非路径消息保留；
- 新增单测 `testInternalTraceSanitizerStripsAbsolutePaths`：断言 `/Users/...` 和 `/Volumes/...` 被剥离，保留 basename/耗时文本；
- `TopBarMonitor` 的 TRACE 文本仅鼠标坐标/事件，无路径；
- 日志仍只在 InternalTest/Debug 且 `YUZE_TRACE=1` 才输出，Release 无 TRACE 字符串。

## 4. 文件级 diff

- `Sources/FramePick/TestHooks.swift`（新）：compile-time enum key + env + sanitizeTrace
- `Sources/FramePick/AppState.swift`、`AppleRawRenderer.swift`、`CompareView.swift`、`ContentView.swift`、`DecodeService.swift`、`FocusService.swift`、`GPURawRenderer.swift`、`TopBarMonitor.swift`：YUZE 环境键改为 TestHooks token；trace 脱敏
- `Tests/FramePickTests/FramePickTests.swift`：新增 sanitizeTrace 单测
- `scripts/check_release_no_test_hooks.sh`：全 Mach-O/资源 YUZE_* 扫描
- `scripts/check_release_yuze_whitelist.py`：Release 白名单必须为空
- `scripts/release_yuze_whitelist.txt`：白名单 0 条（原 23 条全部移除，历史在 git）
- `docs/Gate5A-零YUZE后门与日志脱敏.md`（本报告）

UI regression harness 已经只走 InternalTest (`build/FramePick-InternalTest.app`)，Release 截图不依赖 YUZE env；本次未改 harness 的截图基线/阈值（Gate4D 的 15/22）。

## 5. 验证

```text
swift test（无 env）                    → 45 tests, 4 skipped, 0 failures（新增 sanitize 单测）
python3 scripts/check_libraw_locks.py   → PASS (17 functions)
./scripts/build_app.sh                  → pass
./scripts/check_release_no_test_hooks.sh → PASS，scan=0 / YUZE strings 0
./scripts/build_internal_test_app.sh    → pass
InternalTest ui_regression.sh           → rc=0，14 PASS
Release CLI /tmp/framepick-canon-fixture → 打开仍在运行；Apple event "quit" 正常退出 rc=0
```

Release CLI 测试：启动 Release 带文件夹参数 2.5s 后进程正常存活（非崩溃），`osascript tell application "FramePick" to quit` 返回 0，进程退出码 0。

## 6. 未完成 / 跳过 / 风险

- 23 个原白名单键已全部 compile-gate；Release 无白名单；**没有任何 YUZE_* 字符串**，包括资源；
- `YUZE_TRACE` 仅 InternalTest/Debug opt-in，路径 token 以 basename 输出；不宣称 trace 其他内容全部匿名化（仅路径脱敏），未做完整日志隐私收口；
- 5B 真实 XMP/ENOSPC/只读/外部并发测试未做；5C 签名/公证/干净机未做；
- UI 视觉/布局/几何未改，已验收基线未改；
- 若 InternalTest 或普通 Debug 构建需要环境 hooks，仍可用 `YUZE_*`；Release 无可用测试 hook。
- 未做 Release 全量动态行为回归（只做启动/退出）；启动正常 CLI 文件夹保留。

## 7. 回滚

- 回滚 Gate 5A：`git revert <Gate5A commit>`
- 回退 Gate 4D：`git checkout gate4d-safe`（若已有 tag；否则 `git checkout beaa6da`）
