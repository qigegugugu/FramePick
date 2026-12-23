# P2-2b Commit2：本地化/无障碍最小集（部分）

- 分支 `p2-2-structure`；未 push；不改 UI 布局/视觉/几何、解码/色彩策略；不迁 Transfer/XMP/Burst。
- 已实现一部分；**未达到完整首批翻译/全部关键控件无障碍**，不能宣称 P2-2 收口完成。

## 已完成

- 新增 `L10n.swift`（等价 String Catalog 的小型资源）：zh-Hans 原文 + en 字典；`FRAMEPICK_LANGUAGE=en` / 系统首选语言；未翻译 key 原样中文。
- FramePickApp 菜单命令文案经 `L10n.t`（照片/配置菜单、打开文件夹、撤销、全选、连拍审阅、DxO Send、检查更新、恢复默认、导入导出、清缓存等）；
- ShortcutsView 标题/关闭、ContentView 主要加载文案 `正在读取文件夹… / 正在读取…`；TopBar 文件夹等。
- Accessibility 增加：
  - `ZoomSegmentButton`：`.accessibilityLabel(help)`（−/+ / 适应 / 100% 的 help 文本）；
  - `FilmstripThumbnail`：新增 index，`accessibilityLabel`=文件名，`accessibilityValue`=第 N 张 · 星级 · 旗标 · 颜色 · 当前/已选（颜色文字中文）；
  - `FolderRowView`：展开/折叠按钮 label "展开/折叠 folder"；文件夹选择 label 文件夹名 + value 已展开/已折叠；
  - TopBar sidebar/filmstrip/parent/file manager 按钮 labels；文件夹 Label 本地化。
- 新增 `testLocalizationMinimalZhHansEnAndUntranslatedFallback`（en/zh 值，未翻译回退中文）。

## 验证

- `swift test` → 60 tests, 8 skipped, 0 failures；
- `check_libraw_locks` PASS；`build_app` / `build_internal_test_app` pass；Release scan=0；
- 2T 盘挂载时 UI regression → 14 PASS / 4 skip（`/tmp/framepick-ui-p22b2`），未改基线。

## 未完成（明示）

- 全部首批翻译未完成：配置菜单已覆盖大部分，但快捷键说明正文行、关键弹窗标题/主按钮、错误文案、多数状态栏/加载/错误文案未翻译；留中文原文。
- 无障碍未覆盖完整清单：上一/下一张、对比、EV/对比、USM、峰值、高光/暗部、直方图、EXIF、对焦点、传输的 labels/values 尚缺；弹窗标题/主按钮未加。
- 未改错误文案结构（文件名/原因/下一步/隐私裁剪）。
- 未做键盘焦点顺序测试、Increase Contrast/Reduce Motion 验证；
- 无 VoiceOver 真机；仅代码标签存在，未做 VoiceOver 标签抽查（无真机朗读）。
- **因此 P2-2b Commit2 只算部分完成；P2-2 收口未达成。**

## 收口补充（同分支，单独 commit）

- 快捷键说明正文全部经 `L10n.t` 映射（新增 30+ 英文字典条目；未命中仍中文原文）。
- 关键弹窗标题/部分主按钮接入 L10n：Burst 打组确认、恢复默认界面与设置、退出传输/收尾、移动确认、更新提示、解码失败主文案；ShortcutsView 标题/关闭此前已接。
- 底部新增/补充 accessibilityLabel：USM、对焦峰值、EXIF、直方图（此前已有缩放按键/缩略图/目录行/TopBar）。
- 新增本地化单测断言：快捷键行、恢复默认界面弹窗英文；未翻译回退中文。
- 最终验证：`swift test` 60 tests / 8 skipped / 0 failures；`check_libraw_locks` PASS；build/scan pass；UI regression **14 PASS / 4 skip**（`/tmp/framepick-ui-p22b3`）。
- 仍**不宣称完整无障碍**：上一/下一张、对比按钮、EV/对比、高光/暗部、对焦点、传输控件尚未全部加 label/value；弹窗按钮只部分翻译；错误文案尚未统一改为“文件名/原因/下一步 + 隐私裁剪”；键盘焦点/Increase Contrast/Reduce Motion 未实机检查，VoiceOver 真机未做。未翻译长尾保留中文原文。Release Notes 需写清。
