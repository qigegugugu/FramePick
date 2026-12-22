# Gate 5B：XMP 兼容、ENOSPC、只读目录、并发与日志路径脱敏

- 分支：`stability/gate5`（从 Gate5A 6aece1e 后）
- 日期：2026-12-22
- 范围：仅 Gate5B；未改 UI 布局/视觉、未拆 AppState、未签名/公证、未做 5C。

## 1. 先红后绿

- 扩展 `PathRedactor` 后原 `testInternalTraceSanitizerStripsAbsolutePaths` 暴露出只按空白 token 的问题：含空格/中文/Unicode 的 `/Users/.../My Photos/春节/private bird.ARW` 只清除前半段，测试 FAIL；修复 regex（路径可含空格/Unicode，匹配到已知扩展名）后 PASS。
- 新增 BOM/XML 声明/多值未知字段测试初次 FAIL：`RatingStore.patching` 收到 UTF-8 BOM + XML declaration 时返回 “文档结构不受支持”；修复为 `patching` 前剥离 UTF-8 BOM（仅输入处理，不改变其他字段）后 PASS。
- `~/Downloads/xmp-samples/` 不存在 → 真实 Lightroom/Bridge/Capture One 导出样本 **SKIP**；未伪造，只用手写最小样本。

## 2. 修改

- 新增 `Sources/FramePick/PathRedactor.swift`：绝对路径脱敏安全网（允许空格/中文/Unicode，匹配 photo/XMP/txt 等扩展名；fallback 不带空格的 `/token`）；用于 `TestHooks.sanitizeTrace`（InternalTest opt-in）以及 `FileOps.failureDetails` 的 `error.localizedDescription`。
- `XMPWriteCoordinator` stderr：`XMP write failed` 只打印 `url.lastPathComponent`，消息经 `PathRedactor.redact`，不再打印 `url.path`；UI 内部通知仍保留 path key（非 stderr）。
- `XMPRating.patching`：容忍 UTF-8 BOM 于 XML 声明之前。
- 新增/扩展测试（`Tests/FramePickTests/FramePickTests.swift`）：
  - `testInternalTraceSanitizerStripsAbsolutePaths`：含空格/中文/Unicode 的绝对路径全去除，basename/耗时保留；
  - `testXMPBOMDeclarationMultivalueUnknownFieldsPreserved`：BOM + XML 声明 + 多命名空间 + rdf:Bag 多值（含中文）+ 未知字段/Capture RAW 字段，写 rating/flag/color 后均保留；
  - `testXMPReadOnlyDirectoryFailsWithoutReplacingSidecar`：chmod 0555 只读目录写入失败，原 sidecar 字节不变、无 `.part`；
  - `testXMPENOSPCFailurePreservesExistingSidecar`（可选 env `FRAMEPICK_ENOSPC_DIR`，缺省 XCTSkip）：真实小磁盘映像填满到 ENOSPC，断言写入失败、原 sidecar 不变、无 `.part`、磁盘标记仍为原 rating。
- 既有测试保持通过：未知字段/缺少 rating 写回、self-closing 文档、损坏 XML 不覆盖原 sidecar、XMPWriteCoordinator 合并写、flush 失败计数恢复、外部并发修改冲突、RAW+JPEG 共享 basename sidecar、只读 transfer failureDetails。

## 3. ENOSPC / 只读 / 并发结果

```text
hdiutil create -size 4m -fs HFS+ -volname FramePickENOSPC -ov /tmp/framepick-enospc.dmg
hdiutil attach -nobrowse -mountpoint /tmp/framepick-enospc-mount /tmp/framepick-enospc.dmg
FRAMEPICK_ENOSPC_DIR=/tmp/framepick-enospc-mount \
  swift test --filter testXMPENOSPCFailurePreservesExistingSidecar
→ Executed 1 test, 0 failures
```

- 磁盘映像测试把 4MB HFS+ 填至无空间（64KB + 512B chunk），`RatingStore.write` 返回 failure；原 sidecar 字节原样；无 `.part`；磁盘上仍为旧的 rating。测试结束删除 filler，hdiutil detach 成功。
- ENOSPC 测试为 opt-in；普通 CI 无 `FRAMEPICK_ENOSPC_DIR` 时 XCTSkip。未提交磁盘映像。
- 只读目录 chmod 0555 测试 PASS。
- 外部并发修改（`testXMPAllWritesSerializedBatchAndExternalModificationConflict` 等）仍 PASS；没有新增生产并发代码。
- 注意：测试验证了失败不破坏原 sidecar 和无 `.part`；尚未用真实 GUI 观察“UI 提示/可重试”临时弹窗与退出未落盘标记（本轮没有改 UI；仅验证失败 Result/lastErrors 层面与旧测试）。

## 4. 验证

```text
swift test（无 env）                    → 48 tests, 5 skipped, 0 failures
FRAMEPICK_ENOSPC_DIR=... filter        → 1 passed
swift test（Fuji/Canon optional 等）    → 既有 5 skipped：Apple RAW/Canon/Fuji/Diag/ENOSPC 等缺 env
python3 scripts/check_libraw_locks.py   → PASS（17 functions）
./scripts/build_app.sh                  → pass
./scripts/check_release_no_test_hooks.sh → scan=0，零 YUZE_*
./scripts/build_internal_test_app.sh    → pass
InternalTest ui_regression.sh           → rc=0，14 PASS
```

## 5. 文件级 diff

- 新增 `Sources/FramePick/PathRedactor.swift`
- 修改 `Sources/FramePick/TestHooks.swift`：sanitizeTrace 用 PathRedactor（InternalTest）+ release stub 也安全
- 修改 `Sources/FramePick/FileOps.swift`：failureDetails 的 error.localizedDescription 过 PathRedactor
- 修改 `Sources/FramePick/XMPWriteCoordinator.swift`：stderr basename + redact，不输出完整 path
- 修改 `Sources/FramePick/XMPRating.swift`：BOM input handling
- 修改 `Tests/FramePickTests/FramePickTests.swift`：4 项新增/扩展测试
- 新增本报告

## 6. 未完成 / 跳过 / 风险

- 真实 Lightroom/Bridge/Capture One XMP 导出样本未获取（本地目录不存在），全部 SKIP；目前只用手写多命名空间/多值/BOM/未知字段/损坏 XML。
- 未做真实 GUI 下冲突二次确认弹窗的专门 UI 测试（既有 XMP 冲突/协调器测试通过；UI 未改）。
- ENOSPC 测试仅 XMP atomic write 与 sidecar/part 不破坏验证；未验证磁盘满时所有 transfer/rename/导出路径（Gate4 旧测试仅部分）。
- 退出时未落盘标记：未新增 GUI 集成验证；`XMPWriteCoordinator` 失败/flush 测试已有，但退出流程的 UI 提示/重试未实测。
- 未做 5C 签名/公证/干净机/DMG/发布文档。
- PathRedactor 为安全网；调用点仍优先 lastPathComponent/结构化字段。异常错误字符串的路径覆盖依赖已知扩展名与 fallback token，未证明所有系统 error.localizedDescription 都不含其他路径；继续按需要补测试。

## 7. 回滚

- Gate5B：`git revert <Gate5B commit>`；Gate5A：`git checkout 6aece1e`（或 tag 若建立）。
