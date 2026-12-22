# Gate 5D：v1.0.2 build 66 发布收尾（未上传）

- 分支：`stability/gate5`
- 日期：2026-12-22
- 范围：版本/build、DMG、ExifTool Release 回归、有限 GUI 手工抽检、文档；未上传、未 push、未签名/公证。
- 变更：**未改 UI/几何/AppState/功能**。

## 1. 版本与资产

选择 **v1.0.2 / CFBundleVersion 66**（不是 1.0.1 build 66）：如果外部版本仍为 1.0.1，`package_release.sh` 的 DMG 名 `FramePick-1.0.1-arm64.dmg` 会与已发布 v1.0.1 build 65 同名资产冲突；按 README 的 1.0.x 政策外版本末位 +1，避免覆盖旧资产。Info.plist 已改为 1.0.2 / 66。README 版本策略已更新并注明**本产物尚未上传/push**。

- 新 DMG：`dist/FramePick-1.0.2-arm64.dmg`
- SHA256：`063a655883bbd0cd31880c45fd6a65b1221f749015518376823783802e25192b`
- `dist/FramePick-1.0.1-arm64.dmg`（已发布 build 65 的本地旧资产）未覆盖；历史 `dist/FramePick-2.0.0-arm64.dmg` 与 `.sha256` 已按要求删除。
- 挂载 DMG 验证 app `CFBundleShortVersionString=1.0.2`、`CFBundleVersion=66`；Applications 链接存在；无 InternalTest 水印。

## 2. 最终 DMG 中的 ExifTool 回归

从挂载的 `dist/FramePick-1.0.2-arm64.dmg` 内 `FramePick.app/Contents/Resources/ExifTool/exiftool` 实测（不使用 InternalTest）：

```text
exiftool -ver → 13.55
```

| 样本 | 读取结果（Make/Model；镜头；曝光/ISO；方向；时间） | Focus/AF 字段 |
|---|---|---|
| Sony ARW | SONY / ILCE-7S | Manual / AFAreaModeSetting Center / FocusPosition2 |
| Canon EOS R CR3 | Canon / Canon EOS R；RF24-105mm F4 L IS USM；1/3s ISO100 | FocusMode One-shot AF / AFAreaMode Flexizone Single |
| Canon EOS R6 CR3 | Canon / Canon EOS R6；RF70-200mm F2.8 L IS USM；1/4s ISO100 | 同上类型；ExifTool 正常读 |
| Nikon D70s NEF | NIKON CORPORATION / D70s；1/200 ISO200 | FocusMode AF-S / AFAreaMode Dynamic Area / AFPointsInFocus |
| Fujifilm S5000 RAF | FUJIFILM / FinePix S5000；1/680 ISO200 | FocusMode Auto / FocusPixel |
| Olympus E-10 ORF | OLYMPUS / E-10；1/320 ISO80 | FocusMode Manual / ManualFocusDistance |
| Panasonic DMC-LX7 RW2 | Panasonic / DMC-LX7；1/320 ISO80 | FocusMode Auto / AFAreaMode |

- 读取了 Make/Model/LensModel/ExposureTime/FNumber/ISO/Orientation/FocalLength/DateTimeOriginal；上述 7 个文件均成功输出。
- 从挂载 DMG 的 ExifTool 对临时 XMP 做 `-overwrite_original -XMP:Rating=4`：重新读 `XMP:Rating=4`，未知字段 `unknown:Keep` 保留；未修改原始样本（只复制到 `/tmp/gate5d-xmp` 测试）。
- 移除 LZMA/Brotli 两个可选 codec 后，常规 RAW EXIF/镜头/对焦和 XMP Rating 路径正常；**这两个压缩 codec 的功能未测，已知功能边界**。未把这些 CLI 测试冒充 app 内 GUI XMP 冲突弹窗测试（Gate5B 的 RatingStore/coordinator 单测仍通过）。

## 3. GUI 手工 checklist（有限）

通过 `open -a <挂载 DMG 的 FramePick.app> /tmp/.../canon.cr3` 做 Finder-style 打开（等价 Finder 拖拽到 app，不走 CLI），Release 进程存活；截图确认 canon.cr3 已显示、EXIF 信息/直方图/缩略图（单张）可见、无黑屏；用 Apple event quit 后进程退出。截图仅本地 `/tmp/gate5d-finder-open.png`，不提交。

| 项目 | Gate5D 结果 |
|---|---|
| Finder-style 打开（`open -a` DMG app） | **PASS**（截图/进程/退出） |
| 普通缩略图 / 直方图 / EXIF 抽检 | **PASS 目视**（canon.cr3）；未做多张/全部品牌 GUI 抽检 |
| 对比模式 / 对焦叠层抽检 | **未做**（只依赖既有自动化/截图回归 14 PASS） |
| 只读 XMP 写失败提示（GUI） | **未做**；Gate5B chmod 只读自动测试通过 |
| 冲突二次确认（GUI） | **未做**；既有 coordinator/冲突自动测试通过 |
| 退出未落盘提示（GUI） | **未做**；Gate5B flush 失败测试通过 |
| GUI ENOSPC / 冲突 / 退出步骤 | **未做** |

## 4. 干净环境/无 Homebrew

- 本轮没有新用户/真正干净 macOS 14 机器；**未宣称真机干净验证**。未移动 `/opt/homebrew`（破坏性环境操作未做）。
- 已验证：包内 all Mach-O arm64-only；`otool -L` 无 `/opt/homebrew`、`/usr/local` 硬路径（Gate5C 的删除两个 ExifTool 可选 codec 修复）；DMG app 在 stripped-env（`PATH=/usr/bin:/bin`、cwd `/tmp`）下可启动/退出（Gate5C），DMG 内 ExifTool 13.55 可读上述样本（本轮，运行环境仍有 `/opt/homebrew` 存在，仅依赖图证明自包含）。
- 真正干净机器项目仍未勾选，原因：无独立新机器/新用户。

## 5. 最终验证

```text
swift test（无 env）                    → 48 tests, 5 skipped, 0 failures
python3 scripts/check_libraw_locks.py   → PASS（17 functions）
./scripts/check_release_no_test_hooks.sh → PASS（零 YUZE_*）
Gate5B InternalTest ui_regression        → rc=0，14 PASS（未改 UI/基线，沿用）
./scripts/package_release.sh             → pass（1.0.2 build 66，ad-hoc）
DMG SHA256                              → 063a655883bbd0cd31880c45fd6a65b1221f749015518376823783802e25192b
```

签名：**ad-hoc、未公证**（`codesign -dv` Signature=adhoc，TeamIdentifier not set；无 Developer ID identity）；不声称已公证；`spctl` 的 accepted 仍只是本机 `override=security disabled`。未上传、未 push。安装约束：其他 Mac 首次需右键打开。

## 6. 文件级 diff

- `Resources/Info.plist`：CFBundleShortVersionString 1.0.1→1.0.2；CFBundleVersion 65→66
- `README.md`：版本策略/Gate5D 说明（v1.0.1 build 65 保留已发布、v1.0.2 build 66 本地产物未上传）
- 新增 `docs/Gate5D-发布收尾记录.md`
- `dist/FramePick-1.0.2-arm64.dmg` + `.sha256`（产物，不提交二进制）
- 删除 `dist/FramePick-2.0.0-arm64.dmg` 与 `.sha256`（历史文件）
- 没有改 UI/AppState/功能代码；Gate5C 的 package_release/build_app 校验沿用。

## 7. 未完成 / 风险

- GUI 手工项未做全：对比/对焦、只读 XMP 提示、冲突二次确认、退出未落盘、ENOSPC GUI；不能宣称全手工 checklist 已通过。
- 无真正干净 macOS 14 Apple Silicon 新用户机器；无 `/opt/homebrew` 隔离实验（不破坏现有环境）。
- 无 Developer ID/公证；ad-hoc。
- ExifTool 可选 LZMA/Brotli XS codec 被移除，压缩 codec 相关元数据路径未回归；常规 RAW/EXIF/XMP Rating 已用 DMG 内 exiftool 验证。
- 未做所有品牌/所有格式的 GUI 回归；Gate4.6 支持矩阵仍限于具体样本级平均亮度 gain。
- 不上传、不 push；发布前需由维护者确认是否上传 1.0.2 产物。
