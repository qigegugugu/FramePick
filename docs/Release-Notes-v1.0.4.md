# FramePick v1.0.4 (build 68)

- 2026-12-23 发布准备；基于 v1.0.3（tag 指向 `5387357`，Git tag/Release 资产未移动）。
- 本版主体：P2-2 结构收尾、最小本地化/无障碍、10k 胶片条性能测量。
- DMG：`FramePick-1.0.4-arm64.dmg`；SHA256 `e95311c07f8a7105e3814b3e4c8de3540a208d7cf816c23fd701520223285fb3`；约 11MB。
- 签名：ad-hoc，未 Developer ID、未公证；首次打开可能需右键打开。

## P2-2 内容

- `SettingsStore`：显示设置唯一真相，AppState 提供兼容 computed facade；设置写盘改为 250ms debounce，退出时 `flush()`；
- 观察迁移：`MarksStore`/`SettingsStore` 不再通过 AppState 全局转发，ContentView / CompareView / BurstReviewView / FileManager 读取 MarksStore；TopBar/ContentView 读取 SettingsStore；
- `FocusPoint.isApproximateGrid` 布尔、`RawRendererKind` enum；`AppState+SelfTest` 不再解析状态字符串；
- 10k 合成 JPEG：首屏 1.06→0.93s，峰值 RSS 316,080→304,080KB；胶片条 `ForEach(files.indices, id:\.self)` 避免每帧构造枚举数组；目录树原本为 LazyVStack，未改；
- 最小本地化（等价 String Catalog）：菜单、快捷键标题/正文、部分弹窗标题/按钮、加载文案、部分状态；未翻译长尾保留中文；
- 最小无障碍：部分关键控件的 accessibilityLabel/Value；缩略图含文件名/序号/星级/旗标/选中；目录行含名称+展开/折叠；无 VoiceOver 真机。

## 已知限制（必须知晓）

- **翻译不完整**：配置/主菜单/快捷键大部分已接，部分弹窗按钮、多数错误/状态文案未翻译，长尾保留中文；不宣称全量翻译；
- **无障碍不完整**：关键控件标签部分补齐，但未做 VoiceOver 真机；键盘焦点顺序、Increase Contrast、Reduce Motion 未实机验证；
- **错误文案未统一全部**：解码失败与 XMP 写入失败接入“文件名+原因+下一步/路径裁剪”；Transfer 批量失败、PureRAW 失败、配置导入导出、更新检查等错误保留原样；
- **观察边界未全部迁完**：TransferCoordinator / XMPCoordinator / BurstCoordinator 仍向 AppState 转发；folder tree 仍主要观察 AppState；
- 10k 性能测试使用合成 JPEG 硬链接，只测首屏时间与 RSS；滚动帧率、10k 子目录树、文件管理大列表、连拍极端目录未测；10k 优化只改 ForEach 索引；
- 96MP Apple RAW full 仍慢（历史 2315ms，zoom 1354ms）；9 图对比走预览，最终色以主图/100% Apple RAW 为准；
- Apple RAW 未逐型号校色，5D4/GR3/DJI 等可能比相机 JPEG 暗约 -8~-17；LibRaw GPU 标定主要是亮度/gain，不是完整色彩 profile；
- 之前的 160ms crossfade 已移除，zoom/full 为硬切；Apple RAW 固定 1.08 饱和度已移除；
- UI 截图回归在 2T 盘挂载时 14 PASS / 4 skip；4 个旧 synthetic /tmp fixture 缺失；未改已验收基线；
- 无真正干净 macOS 14 机器验证；所有 DMG 为 ad-hoc 未公证。

## 验证

- `swift test`、`check_libraw_locks`、Release hook scan、UI regression、`package_release.sh` 见本次发布准备记录/产物；未 push/未上传（等待确认）。
