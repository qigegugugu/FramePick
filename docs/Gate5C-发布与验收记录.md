# Gate 5C：发布工程、签名状态、打包校验、隐私说明与发布 checklist

- 分支：`stability/gate5`
- 日期：2026-12-22
- 当前版本：`1.0.1` build `65`（未 bump 版本）
- 本轮不改 UI 布局/视觉、不拆 AppState、不扩功能。
- 无 Developer ID（`security find-identity -v -p codesigning`：0 valid identities）；**保持 ad-hoc，未公证，不伪造**。

## 1. 打包与校验

`scripts/package_release.sh` 生成：

```text
dist/FramePick-1.0.1-arm64.dmg
dist/FramePick-1.0.1-arm64.dmg.sha256
SHA256 6720657f0e1f729890b30ce34734d7c5d5890ebd7b83ba6c8a893eca865e864f
```

- `shasum -a 256 -c` → OK。
- DMG 挂载验证：`Applications -> /Applications` 符号链接存在；`FramePick.app` 存在；无 `INTERNAL_TEST_BUILD.txt`。
- InternalTest 打包拒绝：`FRAMEPICK_INTERNAL_TESTING=1 ./scripts/package_release.sh` → rc=1，提示 `refusing to package an InternalTest build`。
- `package_release.sh` 新增校验（失败即退出）：
  - App 内每个 Mach-O 必须 **只含 arm64**（`lipo -archs`）；
  - `otool -L` 不允许 `/opt/homebrew` 或 `/usr/local` 硬路径；
  - 打包前运行 Release hook scanner（零 YUZE_*）；
  - bundle id 必须为 `local.yuze.culler` 且无 InternalTest 水印；
  - DMG 需包含 Applications 链接与 FramePick.app。

### 自包含依赖修复

打包校验首次失败（红）：发布 app 里两个 ExifTool 可选 Perl XS bundle 链接了 Homebrew：

- `ExifTool/lib/.../auto/Compress/Raw/Lzma/Lzma.bundle` → `/opt/homebrew/opt/xz/lib/liblzma.5.dylib`
- `ExifTool/lib/.../auto/IO/Compress/Brotli/Brotli.bundle` → `/opt/homebrew/opt/brotli/lib/libbrotli*.dylib`

`build_app.sh` 现在在复制 ExifTool 后删除这两个**可选**压缩 codec bundle，保证 Release 不含 Homebrew 硬路径。代价：ExifTool 将缺少这两项可选压缩 codec；常规 RAW/XMP/Exif 元数据路径不使用它们。最终 `find app Mach-O → otool -L | grep homebrew/local` 无输出，全部 arm64。未改主要 LibRaw/libomp/jpeg-turbo/lcms2 的自包含打包。

### 签名 / 公证 / Gatekeeper 状态

```text
codesign -dv: Signature=adhoc; TeamIdentifier=not set; flags=0x2(adhoc)
SIGNING: ad-hoc (not Developer ID) — not notarized; users may need right-click Open
NOTARIZATION: NOT notarized (no Developer ID identity + notarytool profile)
```

- 未调用 notarytool/stapler（没有 identity/profile）；未生成公证票。
- `spctl -a -vv build/FramePick.app` 在本机返回 `accepted`，但输出包含 `override=security disabled`——这是**本机安全策略被关闭**，**不是公证通过的证据**；不能据此声称 Gatekeeper 干净机通过。
- README 已明确 ad-hoc/未公证、右键打开；Gate 5C 未修改签名/公证脚本之外的发布证书配置。
- 旧 `dist/FramePick-2.0.0-arm64.dmg` 是历史遗留，非本次版本；本轮不删除旧文件，发布时应以当前 1.0.1 产物/记录为准。

## 2. 干净环境/无 Homebrew 依赖验证（有限）

本轮没有新用户或真正干净 macOS 14 机器，**不宣称真机验证**。可验证手段记录：

- 全部 app Mach-O arm64-only；`otool -L` 无 `/opt/homebrew` 或 `/usr/local`；
- 临时 stripped-env 启动（`PATH=/usr/bin:/bin`，cwd=`/tmp`，不传 YUZE env，`HOME` 仍是现有用户）：
  - `build/FramePick.app/Contents/MacOS/FramePick /tmp/framepick-canon-fixture` 运行存活；
  - Apple event quit rc=0，进程退出 rc=0；
  - stderr 中无 `YUZE`、无 `/Users/`、无 `/Volumes/`；有一条 macOS 系统 `ApplePersistenceIgnoreState ... /var/folders/.../local.yuze.culler.savedState`（系统持久化日志，非照片/home 路径）。
- 这不等同于干净 macOS 14 Apple Silicon 机器验证；未做（需要另机/新用户）。
- Release hook scanner：PASS，0 YUZE_*。

## 3. 隐私与日志说明（已写入 README）

- 不上传照片、不包含自动遥测；无照片/路径收集。
- 更新检查：沿用既有“手动检查/用户确认”说明，没有引入自动联网上传；关闭方式在 README/使用说明写明（本轮未改行为）。
- 诊断日志 opt-in：`YUZE_TRACE` 只在 InternalTest/Debug 可 opt-in；**Release 不读取/不输出 TRACE**，Release 无 YUZE_* 字符串；InternalTest trace 对绝对路径 token 脱敏为 basename。
- README/使用说明明确限制：
  - Gate4.6 支持矩阵只是具体型号/单张公开样本的**平均亮度 gain 校准**，不是完整色彩科学/逐 ISO/全品牌；Sony 基线保持；
  - Fujifilm S5000 仅旧 SuperCCD 非标准 CFA：嵌入预览/CPU 回退，不是 X-Trans、无高质量 RAW 成功；
  - CPU fallback 未按型号校准，可能与 GPU 跳色；
  - 全锁压力实测（75.7 iter/s，约无锁 29%）与合成压力 vs 单窗口约 7% 下降结论；
  - 真实 XMP 导出样本未验证、ENOSPC 仅 XMP 自动测试、GUI 退出/冲突提示未实测；
  - 无 Developer ID、未公证；
  - 旧/现代多品牌、portrait、线性 DNG、非 JPEG/缺失预览、非标准 pitch 未验证。

## 4. 手工发布 checklist（本次 Gate5C 状态）

| 项目 | 结果 |
|---|---|
| InternalTest 打包拒绝 | **PASS** rc=1（env；bundle id/水印校验在打包前） |
| Release hook scan=0，Release 零 YUZE_* | **PASS** |
| DMG SHA256 / Applications 链接 / 无内部水印 | **PASS** |
| App arm64-only / 无 Homebrew 硬路径 | **PASS**（移除两个 ExifTool 可选 codec；见上文） |
| CLI 打开文件夹 + 正常退出 | **PASS**（stripped env；Apple event quit rc=0/exit rc=0） |
| 普通拖拽/Finder 打开 | 未手工验证（本轮仅 CLI） |
| 只读 XMP 写失败提示 | 自动 chmod 0555 sidecar 不变/无 part PASS；**GUI 提示目视未做** |
| 退出时未落盘标记处理 | XMP coordinator flush/失败自动测试通过；**GUI 退出流程未实测** |
| 冲突二次确认 | 既有 XMP 外部修改/冲突自动测试通过；**GUI 二次确认弹窗未手工复测** |
| 路径脱敏抽检 | 单测（空格/中文/Unicode）PASS；stripped-env stderr 无 /Users、/Volumes；系统 ApplePersistence 有 /var/folders 系统行 |
| ENOSPC 手动步骤 | hdiutil 4MB HFS+ 填满，XMP 写失败、原 sidecar/无 part 自动 PASS；**真实 GUI 未做** |
| 真实 Lightroom/Bridge/Capture One XMP | **未测/SKIP**，本地 `~/Downloads/xmp-samples/` 不存在 |
| 干净 macOS 14 真机/新用户 | **未做**，只有 stripped-env/依赖检查 |
| 签名/公证 | **未签名 Developer ID、未公证**（ad-hoc）；无证书/账号 |
| 支持矩阵/README/技术债一致性 | 已更新本报告与 README；Gate4C P0 部分仍未关闭（见 Gate5-发布准备状态） |

## 5. 文件级 diff

- `scripts/package_release.sh`：arm64-only、otool 无 Homebrew 硬路径、release hook scan、ad-hoc/notarization 明确输出、DMG Applications/app 内容验证；
- `scripts/build_app.sh`：删除打包 ExifTool 的两个可选 Homebrew-dependent XS codec（Lzma.brotli 所在）；不改变主 RAW 管线；
- `docs/Gate5C-发布与验收记录.md`（本文件）；
- `README.md`：Gate5C 发布/隐私/日志/限制说明；
- 本次产物（dist DMG + sha256）在工作区生成，不提交二进制（按发布资产单独分发）；新 DMG 路径/SHA 见上。

## 6. 未完成 / 跳过 / 风险

- 无 Developer ID / notary profile：**ad-hoc 未公证**；不能承诺 Gatekeeper 无提示安装；`spctl` 本机 accepted 仅因 override=security disabled，不作证据。
- 无真正干净 macOS 14 Apple Silicon / 新用户验证；未移动 `/opt/homebrew` 做破坏性测试（只做 otool + stripped-env）；
- 未做 Finder 拖拽打开、GUI 退出未落盘、GUI 冲突二次确认、GUI ENOSPC/只读错误提示的人工验证；
- 真实外部 XMP 导出样本未测（SKIP）；ENOSPC 仅 XMP atomic write 测试；不是全部 transfer/导出路径；
- 移除 LZMA/Brotli ExifTool 可选 codec 是功能边界收缩；若后续确需这些压缩元数据，应改为打包独立 dylib 并重写 install_name；
- 旧 `dist/FramePick-2.0.0-*` 历史文件未删除，发布前需人工清理或明确以 1.0.1 产物为准；
- Gate4C P0 剩余项（真实 XMP、ENOSPC GUI/所有路径、零 YUZE 已做、ASan dylib/TSan）仍需后续；签名/公证受阻于无证书；
- 未改 UI 视觉/布局/几何/已验收基线；未改已通过 XMP/路径脱敏行为。

## 7. 回滚

- 回滚 Gate5C：`git revert <Gate5C commit>`；
- 回退 Gate5B：`git checkout fb75edb`；
- DMG 可删除 dist/FramePick-1.0.1-arm64.dmg 与 .sha256 重新打包（不涉及源文件回滚）。
