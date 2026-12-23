# P2-2a：SettingsStore + 观察分区

- 分支：`p2-2-structure`；未 push。
- 回滚 tag：`p2-2-pre` → `5387357`；上一提交 `c89e1e0`。
- 未改 UI 布局/视觉/几何、解码/色彩策略；未做本地化/无障碍/10k（留待下一轮）。

## 依赖清单

### Marks 变化依赖（迁移后）

| 依赖位置 | 数据 | 通知来源 |
|---|---|---|
| ContentView filmstrip `FilmstripThumbnail`（rating/flag/color） | 当前 `marksStore` 字典 | **MarksStore @EnvironmentObject**（FramePickApp 注入） |
| ContentView 底栏星级/旗标/颜色（currentRating/currentFlag/currentColorLabel） | `marksStore` | **MarksStore @EnvironmentObject** |
| CompareView 卡片 rating | `marksStore` | **CompareView @EnvironmentObject MarksStore** |
| 筛选 / selectionRules | AppState facade `ratings/flags/colors` 读 MarksStore | AppState 继续在 XMPCoordinator 回调里 rebuildFilteredFiles；未停用 |
| AppState+SelfTest currentRating | AppState facade | 非 UI；保持兼容 |

- `AppState.init` 中 `marksStore.objectWillChange.sink -> AppState.objectWillChange.send()` 已**移除**。
- FramePickApp 注入 `.environmentObject(state.marksStore)` + `.environmentObject(state.settings)`。
- 视图迁移：ContentView 与 CompareView 直接观察 MarksStore；MarksStore 新增 `rating(for:) / flag(for:) / colorLabel(for:)` 方便视图调用。
- TransferCoordinator / XMPCoordinator / BurstCoordinator 仍向 AppState 全局转发——**未完成观察迁移**（本轮只停 Marks 转发；没有冒险停其他来源）。

### Settings 相关 @Published → SettingsStore

| 字段 | 写入/读取 | 持久化 |
|---|---|---|
| showHistogram / showExif / showFocusPoint / showSidebar / showFilmstrip / usmEnabled / focusPeakingMode | AppState computed facade 读写转发；ContentView/TopBar 直接读 `settings.*` | didSet → AppConfigStore（唯一存储） |
| exposureEV / contrastGrade | AppState 读取与调整；ContentView 读 `settings.*` | session-only，不写 AppConfig（按原行为） |

- `SettingsStore.swift` 新增；AppState 保留 9 个 computed property（get/set 均转发），不再保留独立 @Published 副本。
- AppState 不再把 SettingsStore.objectWillChange 转发给全局；ContentView/TopBar 通过 `@EnvironmentObject var settings: SettingsStore` 观察。
- 所有 `state.showHistogram/showExif/showFocusPoint/showSidebar/showFilmstrip/usmEnabled/focusPeakingMode/exposureEV/contrastGrade` 的视图引用已替换为 `settings.*`（ContentView + ContentView+TopBar）。
- AppConfigStore 仍为持久化后端；`applyInterfaceSettingsFromConfig` / `persistInterfaceSettings` API 保留。

## 测试

- 新增 `testSettingsStoreIsSingleSourceAndPersistsToAppConfig`：切换时 AppConfig 持久化同步；新 SettingsStore 读回持久值；session-only EV 不触碰 config。
- `swift test`：59 tests，8 skipped，0 failures。
- `check_libraw_locks` PASS；`build_app` / `build_internal_test_app` pass；Release scan=0。
- InternalTest UI regression：本轮 `/Volumes/2T固态` 未挂载，仅 1 PASS（`p1-compare-rating-states`），其余 skip；**未能重跑 14 PASS/4 skip，不宣称通过**。未修改 UI/基线。
- `p1-compare-rating-states` PASS 覆盖 compare 卡片读 MarksStore 的路径；filmstrip rating 读 MarksStore 的完整手工/多状态截图本轮缺 2T fixture，未测。

## 未完成

- TransferCoordinator / XMPCoordinator / BurstCoordinator 仍全局转发（只完成 Marks/Settings）。
- top bar/filmstrip/folder tree/compare 四个视图的“按 store 观察”仅 Settings/Marks 到位；folder tree 仍只观察 AppState；compare 仍观察 AppState（另有 MarksStore）。
- 无 10k/连拍性能数据；本地化/无障碍未做。
- `AppState` 仍是 facade + 协调，未进一步拆 Settings 方法文件；但 settings 数据已单一来源。
