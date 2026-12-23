# P2-2a 收尾：SettingsStore debounce + Marks 残余迁移

- 分支 `p2-2-structure`；回滚 tag `p2-2-pre` → `5387357`；上一步 `6a10898`。未 push。

## 本轮完成

### SettingsStore debounce
- `didSet` 不再同步写盘：改为 `DispatchQueue.main.asyncAfter(0.25s)` 合并写；连续设置只写一次。
- `flush()` 立即提交，并接入 `AppDelegate.applicationShouldTerminate`。
- 移除 `ContentView.onChange(of: state.interfaceFingerprint) → state.persistInterfaceSettings()`，避免绕过 debounce 同步写。
- 新增 `persistCount` 计数；测试：连续切换 showHistogram/showExif/showFocusPoint 后 flush，`persistCount == 1`，AppConfig 值正确；新 SettingsStore 读回持久值；EV/contrast 不入 config。
- `persistInterfaceSettings()` 兼容方法仍保留（手动调用才会同步写）；常规设置写入只走 SettingsStore didSet→debounce。

### Marks 残余引用迁移
grep 后仅剩：
- `BurstReviewView`：新增 `@EnvironmentObject var marks: MarksStore`，`state.ratings[...]` → `marks.ratings[...]`；
- `FileManagement` FileManagerView：新增 `@EnvironmentObject var marks: MarksStore`，reload 中 `state.ratings` → `marks.ratings`；
- SelfTest 引用 AppState facade（非 UI），保留；
- ContentView / CompareView 上轮已迁移到 MarksStore。
不再有应用 UI 使用 `state.ratings/flags/colors` 或 `state.currentRating/Flag/ColorLabel`；`MarksStore.objectWillChange` 不向 AppState 转发。

### Transfer / XMP / Burst 转发现状（仍有保留）
- `transferProgress / canUndoFileOp / xmpCoordinator / burstCoordinator` 仍由 AppState 转发/ facade：FileManagement (5 处)、BurstReviewView (1)、FramePickApp (1)、XMPSyncView (1) 仍观察 AppState。
- 未迁移这些观察者；未停用它们的 objectWillChange 转发（避免破坏面板刷新）。文档记录为后续工作；不宣称全部 store 独立观察。
- 评分/Settings 已不再通过 AppState 全局转发：Marks 直接由视图 EnvironmentObject 观察；Settings 由 SettingsStore 单独观察。

### folder tree
- 仍从 AppState 读 `folderRows/treeRoot/folderURL/showSidebar`，保持 AppState facade；本轮未拆，因 folderRows 只在目录结构变更时更新，不是 marks/settings 源。
- 未改 UI/布局/几何/解码/色彩策略。

## 验证

```text
swift test → 59 tests, 8 skipped, 0 failures
check_libraw_locks → PASS
build_app / build_internal_test_app → pass
Release hook scan → 0
```

- UI regression：2T 盘本轮不挂载，只 1 PASS (`p1-compare-rating-states`) + 17 skip；**未跑 14 PASS/4 skip，不宣称通过**。compare 卡片 rating 读取路径通过；filmstrip 打星/底栏/文件管理/Burst 打星刷新仅有代码路径，缺合成 fixture 手工截图，发布前必须补。
- 未做本地化/无障碍/10k（按要求留后）。

## 未完成/风险

- Transfer/XMP/Burst 未迁到独立 observation（forwarding retained，范围如上）。
- folder tree 未迁 store；topbar/filmstrip/compare 的 Settings 观察已完成，Marks 已有；folder tree 仍 AppState。
- UI 回归因盘不在只有 1 pass；需盘挂载或用合成 fixture 完成 14。
- debounce 用 main queue；测试用 flush，不验证真实 250ms 定时器（只验证合并/flush 语义）。退出时未进入 applicationShouldTerminate 的强杀仍可能丢最后 250ms，这是 debounce 的已知边界。
