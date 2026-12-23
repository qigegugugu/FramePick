# P2-2b 最终最小收口与 Release Notes 未覆盖项

- 分支 `p2-2-structure`；未 push；本轮最后收口，不再扩范围。
- 未改 UI 布局/视觉/几何、解码/色彩策略、Transfer/XMP/Burst 观察边界。

## 本轮补的 a11y

- EV −0.33 / +0.33、reset EV（label+value）、对比度 −1/+1、reset 对比度；
- 对比按钮（label 随 compareEnabled 切换，value 已选数量）；
- 高光/暗部提示、相机对焦点（label/value）、传输进度（label/value）；
- 照片画布 accessibilityLabel（说明左右键上一/下一张、+/- 缩放；无独立上一/下一按钮）。
- 之前的 USM、峰值、EXIF、直方图、缩放按钮、缩略图、目录行、TopBar 保留。

## 错误主文案

新增 ErrorCopy：
- `text(file:reason:next:)` = 文件名 + 原因 + 下一步；`basenameOnly` 裁剪绝对路径；`nextStep(for:)` 识别 ENOSPC/只读/权限/冲突。
- 已接入：`AppState.failDecode` 解码失败；XMP 写入失败通知（含路径裁剪/原因/下一步）。
- **未覆盖，保留原样**：TransferCoordinator 批量移动/复制失败 notice、PureRAW 副本/启动失败、配置导入导出、更新检查错误、其余大多数错误提示。按用户要求在此 Release Notes 标注，不宣称全部错误已统一。

## 验证

- `swift test` → 61 tests, 8 skipped, 0 failures（新增 ErrorCopy 结构/隐私裁剪测）；check_libraw_locks PASS；build/scan=0；UI regression **14 PASS / 4 skip**（`/tmp/framepick-ui-p22final`）。
- 未做 VoiceOver 真机，没有“VO 朗读通过”；仅做标签存在/代码检查，未做真机键盘焦点顺序、Increase Contrast、Reduce Motion 实机验证。
- 未翻译长尾保留中文原文；未宣称全量翻译/完整无障碍。

## 回滚

- 整个 P2-2 前：`p2-2-pre` → `5387357`；最后 commit 以 `git log -1` 为准。
