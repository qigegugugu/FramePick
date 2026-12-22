# Gate 5E：上传前最后收尾（未 push / 未上传）

- 分支：`stability/gate5`
- 日期：2026-12-22
- 范围：最终资产校验、受限环境冷启动尝试、发布记录/建议步骤；**未改 UI/几何/AppState/功能，未 push、未上传、未 tag、未合并 main**。

## 1. 最终资产

- **v1.0.2 build 66**
- `dist/FramePick-1.0.2-arm64.dmg`
- SHA256：`063a655883bbd0cd31880c45fd6a65b1221f749015518376823783802e25192b`
- `shasum -a 256 -c dist/FramePick-1.0.2-arm64.dmg.sha256` → **OK**
- DMG SHA 与 Gate5D 一致（Gate5E 未改包）；`dist/FramePick-1.0.1-arm64.dmg`（已发布 build 65 本地副本）未覆盖；`dist/FramePick-2.0.0*` 已删除。
- 发布仍为 **ad-hoc、未公证**；无 Developer ID identity；`spctl` 本机 accepted 仅因 `override=security disabled`，不能作为公证证据。

## 2. 受限环境冷启动尝试

实际尝试：

```text
/bin/mv /opt/homebrew /opt/homebrew.gate5e-isolated
→ mv: Permission denied（/opt 不可写，sudo -n 无免密权限）
```

因此**不能真正移动 /opt/homebrew 或创建新用户**；没有 sudo/新用户，未宣称真正干净机验证。

替代的可验证隔离（`sandbox-exec` deny-read `/opt/homebrew`，从挂载的 `dist/FramePick-1.0.2-arm64.dmg` 启动 Release app）：

```text
sandbox profile: (deny file-read* (subpath "/opt/homebrew"))
env -i HOME=/tmp/gate5e-home PATH=/usr/bin:/bin:/usr/sbin:/sbin LANG=en_US.UTF-8 \
  sandbox-exec -f /tmp/gate5e-homebrew-deny.sb <DMG app>
```

结果：

- DMG 内 `ExifTool -ver` → **13.55**；读取 canon.cr3 → Make=Canon, Model=Canon EOS R, Lens=RF24-105mm F4 L IS USM；
- Release app 以 `/tmp/framepick-format-matrix` 文件夹参数打开：进程存活 3s；Apple event quit → osascript rc=0，进程 exit rc=0；
- stderr：`sandbox_extension_issue_file_to_process ... Operation not permitted`（沙箱对挂载 app 扩展提示）、ApplePersistence 系统日志、未校准 Bayer 路由提示；无崩溃；无 `/opt/homebrew` 读取报错；无 `/Users`/`/Volumes` 路径。
- 沙箱限制下 ExifTool 与 app 读取/退出均工作，支持“运行不依赖 /opt/homebrew”的判断；**这是 sandbox deny-read 替代测试，不是新用户/真干净 macOS 14 机器验证**。真正干净机仍 **未完成**。
- 单张 `open -a`（Finder-style）曾在 Gate5D 的 Release DMG 用 canon.cr3 验证；Gate5E 隔离沙箱以文件夹参数验证，未重复单张。

## 3. GUI 核心手工项（本轮未新做，如实记）

Gate5D 已验证 Finder-style `open -a DMG app canon.cr3`、EXIF/直方图/单张缩略图目视、Apple event quit。Gate5E **没有新增 GUI 交互测试**：

| 项 | Gate5E 状态 |
|---|---|
| 只读 XMP 写失败提示 | **未做 GUI 手工**（Gate5B chmod 0555 自动测试通过） |
| 冲突二次确认弹窗 | **未做 GUI 手工**（既有 XMP coordinator/外部修改自动测试通过） |
| 退出时未落盘提示/默认返回应用 | **未做 GUI 手工**（Gate5B flush 失败自动测试通过） |
| 对比/对焦叠层抽检 | **未做**（既有 InternalTest 截图回归 14 PASS，其中 compare/focus 用例通过；但这不是 Release GUI 手工） |

这些项不能标记为手工通过；建议上传前由维护者手工点一次或在后续版本补可自动化的 GUI 状态测试。

## 4. 最终验证

```text
shasum -a 256 -c dist/FramePick-1.0.2-arm64.dmg.sha256 → OK
./scripts/check_release_no_test_hooks.sh → PASS，零 YUZE_* / scan=0
swift test → 48 tests, 5 skipped, 0 failures
python3 scripts/check_libraw_locks.py → PASS（17 functions）
InternalTest ui_regression.sh → rc=0，14 PASS
```

构建/产物：Gate5D package 成功；Gate5E 未重建/未改二进制，仅验证。

## 5. Git 合并 / tag / 上传建议（未执行，等待明确确认）

**不要 push/上传直到用户确认。** 建议顺序：

```bash
# 1) 合并（保留 Gate 分支历史）
git checkout main
git merge --no-ff stability/gate5
git log --oneline --decorate -5

# 2) 新 tag（新版本号，不移动已有 v1.0.1）
git tag -a v1.0.2 -m "FramePick v1.0.2 build 66"
git show-ref --tags | grep -E 'v1\.0\.1|v1\.0\.2'

# 3) 先确认 GitHub 不覆盖 v1.0.1 资产
gh release view v1.0.1
gh release view v1.0.2   # 应为不存在；若存在必须先检查，不覆盖

# 4) 仅确认后（需显式授权）:
git push origin main
git push origin v1.0.2
gh release create v1.0.2 \
  dist/FramePick-1.0.2-arm64.dmg dist/FramePick-1.0.2-arm64.dmg.sha256 \
  --title "FramePick v1.0.2 (build 66)" --notes-file docs/Release-Notes-v1.0.2.md
```

- tag 规则：**v1.0.2**（是否带 build 后缀可按仓库现有规则；推荐与已发布 tag 风格一致，资产名含 build 为 `FramePick-1.0.2-arm64.dmg`）。
- 合并策略：`--no-ff` 保留 `stability/gate5` 的 Gate 5A/5B/5C/5D/5E 提交历史，避免 squash 丢失回滚点；合并前确保 main 不领先冲突。
- GitHub 上 v1.0.1 的已发布资产不覆盖；新 Release 只用 v1.0.2 资产。上传前确认 `gh release view v1.0.2` 不存在。
- README/Release notes 中已写 v1.0.2 build 66、SHA、ad-hoc 未公证、ExifTool 可选 codec 移除、支持矩阵/已知限制；见 `docs/Release-Notes-v1.0.2.md`。

## 6. 文件级 diff

- 新增 `docs/Gate5E-最终验收与发布步骤.md`（本文件）
- 新增 `docs/Release-Notes-v1.0.2.md`
- `README.md` 链接/说明（Gate5D 版本内容沿用；Gate5E 仅文档）
- 未改生产代码/UI/几何/已验收截图基线；未改 DMG 二进制。

## 7. 未完成 / 风险

- 真正干净 macOS 14 / 新用户 / 真移动 `/opt/homebrew` 冷启动：**未完成**（权限/无新用户）。sandbox deny-read 仅替代证据。
- GUI 核心手工项：只读 XMP 失败提示、冲突二次确认、退出未落盘提示、对比/对焦抽检：**未做**，不勾。
- 无 Developer ID/未公证；ad-hoc 限制如前。
- Gate5B 的 ENOSPC 仅 XMP 测试；真实 XMP 导出样本未测（SKIP）；Fuji S5000 仅预览/CPU 回退，非 X-Trans；CPU fallback 未校准；全锁限制如前。
- 未自动 push/上传/tag/merge main；必须等用户明确确认。
