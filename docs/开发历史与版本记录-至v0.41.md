# 帧择（FramePick）— Mac 快速 RAW 看图 / 选片器

> 自用看图软件。支持 Sony / Canon / Nikon / Fujifilm / OM System / DNG 等多品牌 RAW；Metal GPU RAW 直显、快速切图、100% 查焦点；支持星级筛选/直方图/对比/文件管理。

> 📖 **用户使用说明（Markdown）**：[docs/FramePick-使用说明.md](docs/FramePick-使用说明.md)
>
> 🛠 **软件开发情况说明（Markdown）**：[docs/FramePick-开发情况说明.md](docs/FramePick-开发情况说明.md)

<p align="center"><img src="docs/logo.png" width="128" alt="帧择 FramePick logo"></p>

![帧择 FramePick v0.31：GPU RAW 直显（DSC03941.ARW，<user-folder>）](docs/screenshot-fit.png)

![羽择 v0.8 100% 界面（全尺寸 RAW 精解）](docs/screenshot-100.png)

![羽择 v0.8 四分之一屏尺寸（贴边吸附后的紧凑布局）](docs/screenshot-snap.png)

## 安装（GitHub Releases）

- 下载 `FramePick-0.41.0-arm64.dmg`，打开后把 `FramePick.app` 拖入「应用程序」。
- 当前发布包为 **macOS 14+ / Apple Silicon (arm64)**，自包含 LibRaw / libomp / libjpeg-turbo / lcms2 与 ExifTool 资源，不依赖 Homebrew；内置 ExifTool 运行时需要 macOS 自带的 `/usr/bin/perl`（若系统有 `exiftool` 也可回退）。
- **签名状态**：本地构建脚本默认输出 ad-hoc 签名 `.app`；上传到 GitHub Releases 前，维护者应设置 `FRAMEPICK_CODESIGN_IDENTITY="Developer ID Application: ..."` 构建并配置 `FRAMEPICK_NOTARY_PROFILE` 做公证（见下）。未公证的 ad-hoc 包在别人 Mac 上首次打开会被 Gatekeeper 拦住，需要在「隐私与安全性」里选择「仍要打开」；这不是正式无提示安装包。
- 仓库根 `LICENSE` 为 MIT；第三方组件（LibRaw、libomp、libjpeg-turbo、little-cms2、ExifTool）许可见 `THIRD_PARTY_NOTICES.md` 与 `LICENSES/`。应用包内也随附同样声明。
- 不写 RAW；评分/旗标/颜色只写同名 XMP sidecar，移动/删除需确认。已知限制见开发情况说明 §16。

### 从源码构建

要求：macOS 14+、Apple Silicon、Xcode Command Line Tools、Homebrew LibRaw 及其运行库。

```bash
brew install libraw libomp jpeg-turbo little-cms2
swift build -c release
swift test
./scripts/build_app.sh          # 默认 ad-hoc 签名；自动把 LibRaw 等 dylib 打进 app 并改 @rpath
# FRAMEPICK_CODESIGN_IDENTITY="Developer ID Application: ..." ./scripts/build_app.sh
```

生成 GitHub Releases 用 DMG（签名/公证为可选，需要 Developer ID 证书与 notarytool 钥匙串 profile）：

```bash
# 本地/无账号：生成自包含 ad-hoc DMG（dist/FramePick-<version>-arm64.dmg + .sha256）
./scripts/package_release.sh
# 正式分发：先 keychain 存 notarytool profile，然后：
FRAMEPICK_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
FRAMEPICK_NOTARY_PROFILE="framepick-notary" ./scripts/package_release.sh
```

构建脚本可用环境变量 `LIBRAW_PREFIX` / `LIBOMP_PREFIX` / `JPEGTURBO_PREFIX` / `LCMS2_PREFIX` 覆盖 Homebrew 路径。`build_universal.sh` 未验证，当前只支持 arm64；如需 Universal 需自备 x86_64 LibRaw 等依赖并实测。

### 可选测试样片

XCTest 自带临时目录，不依赖本机照片。`ci_regression.sh`、`ui_regression.sh`、`perf_nonbayer.sh` 里的 RAW/UI 测试样片不随仓库分发（版权/隐私），缺失时会跳过并记录；若需完整本地回归，请自行准备 `/tmp/yuze_*` 与 `/tmp/framepick_fixtures/{RAF,DNG}` 下的本地样片（仅用于测试，不要提交到仓库）。截图对比脚本需要 Pillow；可用 `FRAMEPICK_PYTHON=/path/to/python` 指定带 Pillow 的 Python 3。

## 当前状态（2026-12-21，v0.41.0，按需维护增量）

### v0.41.0：DxO PureRAW 快速交接 + 缩略图右键菜单收敛

- **发送到 DxO PureRAW**：新增缩略图右键/菜单栏「照片」→「发送到 DxO PureRAW」：
  - `当前照片` 或 `所有保留（Pick）`；
  - 每次可选 **原文件**（直接把原 RAW URL 交给 PureRAW）或 **副本（原片不动）**（先复制 RAW 到 `~/Pictures/FramePick Handoff/handoff-<时间>-<id>/`，默认不写照片目录、不复制 XMP；可用 AppConfig `pureRawCopyDirectory` 改根目录；「配置」菜单可在 Finder 显示该目录）。
  - 通过 macOS LaunchServices 打开本机 DxO PureRAW（已探测 6.x；支持 `FRAMEPICK_PURERAW_APP` 覆盖/应用扫描；不调用私有接口、不模拟键盘）。PureRAW 无公开 CLI 触发批处理，FramePick 只负责快速传文件列表；**仍需在 PureRAW 中确认/开始处理**。
  - 自动过滤支持的 RAW（从 PureRAW Info.plist 动态读取扩展），跳过 XMP/不支持格式并提示；不改 RAW、不写 sidecar、不移动/删除。
- **缩略图右键菜单**：长文件名移出动作文案；改为原生短标签 + SF Symbols：`发送到 DxO PureRAW`（子菜单）、`复制到…` / `移动到…`（多选 `复制 N 张到…` / `移动 N 张到…`）、`在 Finder 中显示`；与文件管理菜单文案一致，保留原生菜单键盘/辅助功能行为。
- 验证：23 项 XCTest 全通过；`swift build`/`build_app` 通过；本机用临时 `.ARW` fixture 实机触发 LaunchServices 启动 PureRAW 6 并提示“已发送 1 张原文件到 DxO PureRAW 6”；临时文件非有效 RAW，真实 RAW 导入/处理与副本实时导入待有样片补测；详见开发说明 §17。DMG 重新生成 `dist/FramePick-0.41.0-arm64.dmg`（ad-hoc；签名/公证仍需 Developer ID）。

## 状态（2026-12-21，v0.40.0）—— 自用版结构收尾完成，进入按需维护

### v0.40.0（最终结构收尾）

- **RAF full 5 次复测与定性**：固定 RAF 样片 5 次 fresh launch（等 fit 完成后 zoom→full）：full final **1151 / 5334 / 1261 / 4481 / 3680ms**，中位 **3680ms >2s**（3/5 次 >2s）；同轮 fit final 718–1126ms、zoom 379–478ms；`vm_stat` free+inactive 1050–1206MB、loadavg 2.87–7.08、pmset 无 thermal warning 记录。结论：**RAF full 相对 v0.38 的 927ms 存在稳定波动/变慢，原因待查（可能内存/系统负载/scaleFactor 交互）**；不改 full 渲染逻辑，列为观察项。DNG full 同轮 4737ms，仍为已知 slow path。
- **XMPCoordinator 边界审视**：未迁移；有意三层边界——MarksStore 纯内存状态、XMPCoordinator host-aware 标记应用/XMP 持久化/同步助手、XMPWriteCoordinator 串行写盘。`setRating/setFlag/persistMarks/refreshVisibilityIfNeeded/loadRatings` 留在 XMPCoordinator 因需要 host 筛选/重建/异步写入；`marksSnapshot/emptyFilterMessage` 记录为可选后续整理。调用方 API 不变，22 tests 通过。
- **物理 UI 点击自动化 = 已知限制 + 长期方案，不再是 TODO**：动作级 selftest + 外观截图基线 + `scripts/ui_click_manual_checklist.md` 人工清单长期保留；未获辅助功能权限、未绕过、无 XCUITest。
- **停止条件**：开发说明新增 **§16 自用版结构收尾完成声明**，列出已完成核心能力、已知限制（样片三缺、DNG ~5s、RAF full 波动、P2 未做）、后续仅按需维护（有新样片再校准/有分发需求再产品化/有真实 bug 再修）；**自用版结构收尾完成，进入按需维护，不再自动生成下一轮结构性收尾任务**。
- **版本**：0.40.0 (56)；备份 `_backup/v0.39.0/`；最终 CI rc=0、22 tests 全通过、UI 外观 4 项 PASS、perf soft warnings 0；`ui_click_regression` 为动作级非鼠标点击。详见 [开发情况说明 §16](docs/FramePick-开发情况说明.md)。

## 状态（2026-12-21，v0.39.0）

### v0.39.0（XMPCoordinator 真迁移 + DNG zoom 复测 + pixelSize 确认）

- **XMPCoordinator 真迁移**：新 `XMPCoordinator.swift` 拥有 XMP 同步助手 @Published 状态（files/existingCount/conflicts/scanning/busy/status/pendingAction/lastResult）、冲突扫描/读回/写回/执行流程、sidecar 加载、标记持久化/可见性刷新/空筛选提示、`.xmpWriteFailed` 观察；`XMPSyncView` 不再有本地 @State；AppState 删除对应 @Published/逻辑/wrappers，仅 Marks API 薄兼容转发。`AppState.swift` **2071 → 1899 行（-172，约 -8.3%，<1900）**；未移动任何 selftest hooks；XCTest 21→**22** 项（XMPCoordinator 扫描/确认/读回/写入/失败计数测试）。
- **DNG zoom 4 次复测**：先等待 fit 完成再 zoom（v0.38 只等 2s，zoom 与 fit 并发导致 7359ms 异常）。4 次 zoom appleRender **4589 / 4478 / 4460 / 4505ms**（中位 ~4492ms），与同轮 fit appleRender 4438–4983ms 同量级 → **非稳定 >5s 慢路径**；用户手册说明 DNG fit/zoom/full 约 4.5–5.2s，fit 未完成时立刻缩放约 7s 属并发等待。DNG full 本轮 4890–5165ms（参考 4762ms）；RAF fit 796–845ms、zoom 432ms、full 本轮 2501–4571ms 波动（此前 927ms，无渲染改动，观察）；cache hit 保持 70–80ms。
- **pixelSize 影响确认**：GPU 纹理缓存键为 `maxPixel|EV|USM|contrast|path`（fit/zoom/full 分桶），不含 pixelSize；XMP sidecar 路径/关联仅用照片 URL path；1–5px 差异只影响显示 metadata/日志，**不影响缓存命中、XMP 路径匹配或已有 sidecar 关联**；未改 key，已加审计注释。
- **文档小修**：版本统一 **v0.39.0 (55)**（Info.plist/底栏/README/NOTES/开发说明/使用说明）；开发说明顶部“以 §15 为准，§1–§14 历史”；§2 Info.plist 0.35 标历史并指向当前；§14.6 措辞更正（hooks 移文件仅文件组织；MarksStore/TransferCoordinator/XMPCoordinator 状态所有权均已迁移）；备份 `_backup/v0.38.0/`；用户手册补 DNG zoom/full 预期。
- **UI 边界/样片**：仍保留动作级 selftest + `scripts/ui_click_manual_checklist.md`，物理鼠标点击未自动化（权限 -1728，未绕过）；Nikon grid 保持近似标识/首次提示/可关闭，Fuji 面框与非 Sony 竖拍仍待实机样片。
- 验证：`swift build -c release`、`swift test` 22 passed、`./scripts/build_app.sh`、`ci_regression.sh` rc=0（含 UI 外观 4 项、动作级 hooks、perf soft warnings 0）；详见 [开发情况说明 §15](docs/FramePick-开发情况说明.md)。P2 仍仅文档/检查单说明。

## 状态（2026-12-20，v0.38.0）

### v0.38.0（TransferCoordinator 真迁移 + 文档统一 + full RAW 计时 + 近似网格提示）

- **TransferCoordinator 真迁移**：新 `TransferCoordinator.swift` 拥有 transferProgress/activeTransferTask/undoRecord/canUndoFileOp 与复制/移动/取消/undo 编排；AppState 仅保留 `transferCoordinator` + 只读转发 + `applyTransferCompletion`/undo 刷新入口；既有 selftest hooks 移到 `AppState+SelfTest.swift`。`AppState.swift` **2444 → 2071 行（-373，约 -15.3%）**；调用方 API 未变；测试 19→**21** 项中新增 TransferCoordinator/近似配置测试。
- **full RAW timing**：新增 `YUZE_AUTOTEST_FULLRAW=1` 测 zoom/full（max 30s）。RAF：zoom 419ms（2560×1707）、full **927ms**（appleRender 821ms，7728×5152）→ 可接受；DNG：zoom 7359ms（2560×787）、full **4762ms**（appleRender 4723ms，13493×4143）→ 不足 30s，属已知 ~5s 慢路径；`scaleFactor` 只用于 fit/zoom，full(maxPixel nil) 保持原全幅 CI 回退，不优化 full。fit 数据仍见 §13/§14（RAF final 721–873ms、DNG final ~4.9–5.1s）。
- **Nikon 近似网格提示/开关**：`AppConfig` 新增 `showApproxFocusGrid`（默认 true）、`firstApproxFocusNoticeShown`（默认 false）+ 向后兼容 `decodeIfPresent` 解码旧配置。「配置」菜单新增 `✓ 显示近似对焦网格` 开关；首次遇到 grid approx 弹出一次 toast 说明并持久化；关闭后不画近似框、底栏显示 `焦点≈已隐藏`，真实 X/Y 焦点不受影响；近似框仍有“近似网格 · 未实拍校准”胶囊。单测覆盖默认/旧 JSON/roundtrip。
- **UI 边界说明**：动作级 selftest 不是鼠标点击测试；AppleScript 被系统拒绝辅助访问 (-1728)，未获取权限/未用 CUA 绕过；物理拖拽/取消/Undo/XMP 冲突确认/⌘O 导航保留人工清单 `scripts/ui_click_manual_checklist.md`；不新增 XCUITest。UI 外观基线 4 项 PASS。
- **ci/perf 小修**：`perf_nonbayer.sh`/`ci_regression.sh` 注释 DNG final <6500ms 为 **known slow path，仅防回归**；缺失固定样片跳过并记录；输出软警告数；XMP flush 修复测试仍通过。文档版本统一 **0.38.0 (54)**，`_backup/v0.37.0/`；用户手册补 DNG/RAF/缓存预期。
- **遗留**：Nikon AFPointsUsed/Fuji 实拍面框/非 Sony 竖拍仍缺样片（网格未校准，UI 已标近似）；AppState 2071 行（XMPCoordinator 状态所有权未迁、selftest extension 独立）；物理 UI 点击未自动化；DNG ~5s 为已知慢路径；P2（10k 真实缩略图吞吐、分发/公证/Universal/沙盒、纯 Swift MakerNote/去 Perl、CI 服务、FRAMEPICK_* 全量别名）未做，仅文档/检查单说明。完整见 [开发情况说明 §14](docs/FramePick-开发情况说明.md)。

## 状态（2026-12-20，v0.37.0）

### v0.37.0（性能归因 + 对焦点实机复测 + UI 动作回归 + MarksStore 迁移）

- **CIRAWFilter.scaleFactor 优化**：在取 `outputImage` 前设置 `filter.scaleFactor = maxPixel / nativeSize`（仅 downscale）；同文件 A/B：
  - RAF `DSCF0119.RAF`（SHA256 `2353162430a3…a448894`，7728×5155）：v0.36 baseline placeholder 51–78ms / appleRender 502–673ms / final 922–1084ms；v0.37 scaleFactor placeholder 51–67ms / appleRender **293–361ms** / final **721–774ms**（约 -30~36%）；缓存命中 70–77ms（不变 <100ms）。
  - 线性全景 DNG `DSC08640-Pano.dng`（SHA256 `f34da92afb1c…15b5c0`，13493×4144）：v0.36 baseline placeholder 146ms / appleRender 4482ms / final 4970ms；v0.37 placeholder 110–146ms / appleRender 4400–4447ms / final 4855–4981ms（基本持平，未证明 DNG 变快；未回归）。
  - 独立 A/B：RAF baseline 1126ms / draft 735 / scale 312 / draft+scale 278ms；DNG baseline 4506ms / draft 4427 / scale 4452 / draft+scale 4410ms。保留 scaleFactor（不启用 draft，避免未验证的画质差）；大内嵌代理不可行（DNG 仅 256×58 预览）；LibRaw CPU half/full 对该线性 DNG 返回 rc=-2 Unsupported，路径 C 不可行。脚本/日志：`scripts/experiments/ciraw_scale_ab.swift`、`docs/artifacts/ciraw_ab_v037.log`、`scripts/experiments/libraw_dng_bench.c`。
- **CIRenderDestination** 不再重复 12/12 矩阵；保留 RGBA8 回退。更正 v0.36 误判：当时所谓「专用队列令 DNG 卡死」实际是 G2 卸载导致 DNG 缺失；专用队列在 RAF 无收益（1129 vs 1084ms），仍保留 mtlDevice CIContext + DecodeService detached。
- **Nikon grid approx UI 标识**：`areaMode` 含 `grid approx` 时对焦框上方显示 `近似网格 · 未实拍校准` 胶囊，底栏变成 `焦点≈`，help 说明按 AFPointsUsed/机型网格估算。补充下载 3 个样片（CZP_0300/0301.NEF 均为 Single+含真实 X/Y；DSCF0120.RAF 无 Face 标签、横向），仍未找到 AFPointsUsed / Fuji 面框 / 非 Sony 竖拍样本 → 保持待实机验证，未声称通过。
- **MarksStore 真实状态迁移**：新 `MarksStore.swift`（@MainActor ObservableObject）拥有 @Published ratings/flags/colors 与 knownSidecars；AppState 仅保留 computed 转发 + Combine objectWillChange 桥接，`loadRatings/persistMarks/rename` 改走 MarksStore 方法；AppState 文件仍 2444 行（新 selftest hook 增加行数，行数未降，但状态所有权已迁移）；新增 MarksStore 单测。
- **XMPWriteCoordinator.flush 修复**：performWrite 返回 Bool，flush 只按本次写入成功/失败计数，不再因同 path 历史 lastErrors 重复计失败；新增「先失败→修复后再 flush 成功」单测；XMP 同步冲突动作 selftest：`scan1=1 readBack=2 marksOK=true afterReadConflicts=0 scan2=1 written=2 failed=0 writeMarksOK=true afterWriteConflicts=0`。
- **UI 动作级回归（非完整点击）**：`scripts/ui_click_regression.sh` 执行与按钮绑定的 AppState 动作（marks/undo/cancel/xmpConflict/filemanager）并验证 ⌘O 路径：`YUZE_AUTOTEST_PICKER_REQUEST=1` → `pickerRequest serial=1`，截图 `/tmp/framepick-ui-click/picker-open.png` 确认应用内 `FolderPickerView(opening:true)` 弹出。**真实鼠标/AppleScript 点击受系统权限限制**（osascript -1728 不允许辅助访问），拖拽复制/移动、进度取消按钮、Undo 按钮、XMP 冲突确认按钮的物理点击未自动化；手册 §13 列出可重复人工步骤。UI 截图基线仍 4 项 PASS（compare6 0.00 / filemanager 0.02 / folderpicker 0.22 / xmpsync 0.01）。
- **DNG 复测脚本化**：`scripts/perf_nonbayer.sh` 跑同文件 RAF/DNG 占位/最终/revisit，软阈值（placeholder<300、RAF final<1200、DNG final<6500、cache<100）并接入 `ci_regression.sh`；本次 `perf soft warnings: 0`。`scripts/perf_10k_scan.sh` 保持（仅扫描）。
- 验证：`swift test` **19 tests, 0 failures**；`swift build -c release` / `build_app.sh` / `ci_regression.sh` 全部通过；六品牌内置 ExifTool focus 全部通过（Sony/OM 外接卷已挂载复测）；文件管理/传输/筛选/标记/Undo/取消/配置/扫描基准均通过。版本 **0.37.0 (53)**。

## 状态（2026-12-20，v0.36.0）

### v0.36.0（P0 续作 + 工作流可信/可迁移收尾）

- **Apple RAW 直渲实验矩阵**：脚本 `scripts/experiments/apple_raw_render_matrix.swift` 覆盖 `mtlDevice`/`mtlCommandQueue+sRGB` × `rgba8/bgra8/rgba16Float` × shared/private × `shaderRead+renderTarget`：全部 `startTask=ERR(2)`，shared 像素 0/175104（`render(to:)` 也 0）；日志 `docs/artifacts/ciraw_matrix_v036.log`。运行时尝试 CIContext(mtlCommandQueue+sRGB)/GCD 串行队列无收益且 DNG 因外接盘 G2 卸载不可验证，已回退到验证过的 mtlDevice CIContext + DecodeService detached 调度；`AppleRawRenderer.supports` 现在校验文件存在且 outputImage extent >0（避免卸载盘返回零 extent 误判支持）。
- **Apple 缓存命中**：非 Bayer 占位耗时 <40ms（缓存命中）时 settle 延迟 20ms；`YUZE_AUTOTEST_REVISIT=1` + `TIMING gpuCacheHit` 实测缓存命中占位 29ms、`gpuCacheHit` 后 `apple final 75ms`（<100ms）；RAF 首帧占位 51–78ms、最终 922–1084ms（appleRender 502–673ms）。DNG 样片 `/Volumes/<external>` 已卸载，v0.36 未能重测（v0.35 记录 140ms/6148ms）；代码路径保留。
- **XMP 串行合并写**：新增 `XMPWriteCoordinator` actor（按 path 250ms debounce、最新值胜出、flushSync、失败 stderr + `.xmpWriteFailed` toast）；`persistMarks` 接入；`prepareToQuit`/selftest 退出前 flush；未知字段保留逻辑不变。测试：连续 3 次标记只写 1 次且最终值正确；写入失败不破坏原 sidecar。
- **Nikon AFPointsUsed 网格映射 + Fuji 面框**：`FocusService.nikonGridGeometry` 支持 Z8/Z9 27×15、Z6III/Zf/Z5II 23×13、Z50II 21×11、Z6/Z7/Z30/Z50/Zfc 9×9、D6 15×9、旧 39/51 点近似 11×5（半格中心，多焦点并集，flip 3/5/6 旋转），无样片，仅单测，待实机；`fujiGeometry` 取包含 FocusPixel 的最小 FaceElementPositions/FacePositions 矩形尺寸、中心保持 FocusPixel，合成坐标单测通过，实拍面框样本仍缺。
- **配置导出/导入 + 可迁移缓存**：`AppConfig.swift`（schema 1，Application Support/local.yuze.culler/FramePick/config.json）；「配置」菜单导出/导入/清空缩略图缓存/显示配置目录。字段含默认星级/旗标/颜色筛选、cacheMode（memoryOnly 默认 / global / project）、cacheDirectory、exifToolStrategy（bundledFirst 默认 / systemFirst / bundledOnly）、窗口尺寸；**不存评分/旗标/颜色**。`CacheLocation` 解析缓存目录；`ThumbnailDiskCache` 按 SHA256(path|mtime|size|maxPixel) 存 PNG 缩略图，默认内存模式不写照片目录；project 模式显式写入 `.framepick-cache`；导入校验 + 归一化。selftest config import=ok rating=4 flag=pick color=green cacheMode=global cacheRoot=/tmp/yuze_cfg_cache exif=bundledOnly。
- **万级扫描基准**：`scripts/perf_10k_scan.sh` + `YUZE_AUTOTEST_SCAN_BENCH=1`；10,000 个空 .JPG + 20 子目录：`SELFTEST scanbench files=10000 folders=20 ms=122.7`（仅扫描，不解码 RAW）。
- **UI 截图回归**：`scripts/ui_regression.sh` + `docs/ui-baseline/{filemanager,folderpicker,xmpsync,compare6}.png`（800px 基线，平均绝对差阈值 18）；本轮 4 项全 PASS（diff 0.01/0.02/0.35/0.01）；`ci_regression.sh` 追加非阻塞 UI 回归。新增 `YUZE_AUTOTEST_CANCEL_TRANSFER=1`：`progressCleared=true taskCleared=true copiedBeforeCancel=0/2 notice=已取消：复制完成 0 项…`。拖拽/冲突确认按钮的实际点击仍只做了截图/代码路径验证，未做完整 XCUITest。
- **拆分**：新增 `XMPWriteCoordinator.swift`、`AppState+Marks.swift`（标记/筛选 setter 移出）、`AppState+Config.swift`（配置/缓存动作）；`AppState.swift` 约 2.4k 行（仍大但职责更清晰）；XCTest 增至 **17 项全通过**。
- **筛选空提示**：筛选用尽且 `knownSidecars` 显示有 XMP 缺失时，空结果文案明确提示缺少 sidecar/未评分，建议清除筛选或 XMP 同步助手，并给出“清除全部筛选”按钮；连拍组菜单标题已写明“按修改时间相邻”。
- **验证记录**：`swift test` 17 passed；`swift build -c release` / `build_app.sh` 通过；文件管理/标记/Undo/取消/配置/筛选 selftest 通过；内置 ExifTool 对焦点本地可用样片 Canon/Nikon/Fuji/Panasonic 4 品牌通过；Sony/OM 样片位于已卸载外接卷（<external>/G2），本轮最终跑返回 none，v0.35 禁用系统路径六品牌日志仍保留，待重新挂载复测。版本 `0.36.0 (52)`。


**23:24 外接盘重新挂载后的复测（覆盖前文“待挂载”项）**：<external> 与 <external>已挂载（G2 卷名/路径变为 `/Volumes/<external>`）。用挂载盘上的替代样片实测：
- Sony `DSC00159.ARW` focus：`center=0.497,0.396 size=0.016,0.023 area=Animal Eye Tracking mode=AF-C` ✅
- OM System `om1mark2/<user-folder>/P1050830.ORF`（OM-1MarkII；AFFocusArea `279 267 16 18`）：`center=0.448,0.575 size=0.025,0.037 area=AF Area mode=MF; C-AF, MF, Imager AF` ✅（原 P4290018 不在新卷路径）
- 线性全景 DNG 替代样片 `<user-folder>/DSC08640-Pano.dng`（13493×4143，非 Bayer）：`placeholder 146ms`（<300ms）、`appleRender 4482ms`、`apple final 4970ms`，截图 `/tmp/v036_dng_final.png` 状态 `13493 × 4143 · RAW 色彩 · Apple RAW`，直方图/高亮暗部提示/裁切正常。该文件与 v0.35 的 `DSC07260-Pano.dng`（10399×6743，6148ms）不同，不能直接当同文件 before/after，但同类线性全景 DNG 最终 <6.1s、占位 146ms 达标。
- 六品牌内置 ExifTool 横拍 focus 均有实拍证据；Nikon AFPointsUsed 网格、Fuji 面框、非 Sony 竖拍仍是合成单测/代码级待实机。

## 状态（2026-12-20，v0.35.0）

### v0.35.0（选片工作流可信 / 快速 / 顺滑 / 可迁移改进）

- **非 Bayer 预览先行**：Apple RAW（Fujifilm RAF / 线性 DNG）先以内嵌 JPEG/缩略图占位（实测 RAF 80ms、DNG 140ms），后台 CIRAWFilter 渲染完成后替换最终 GPU 纹理；Bayer 保持原生 GPU 路径。新增 `DecodeEpoch` 跳过过期排队任务，保持缓存键 path/maxPixel/EV/USM/contrast。尝试 CIRenderDestination/Metal 直渲在当前环境失败，保留 RGBA8 位图上传回退并记录原因。
- **对焦点去外部依赖**：`Resources/ExifTool` 内置 ExifTool 13.55（约 20 MB，经 `/usr/bin/perl`）；查找顺序 内置 → `/opt/homebrew/bin/exiftool` → `/usr/local/bin/exiftool` → `/usr/bin/exiftool`；并发闸门 2、取消后跳过排队任务；新增 Fuji `FaceElementPositions`/`FacePositions` 面部框尺寸 fallback；六品牌样片用内置引擎实测通过。
- **选片标记扩展**：新增保留/拒绝旗标（`xmpDM:pick=1/-1`）、Adobe 兼容颜色标签（`xmp:Label` Red/Yellow/Green/Blue/Purple）；XMP 写入保留未知字段，向下兼容旧 `xmp:Rating` 元素/属性；筛选器支持星级+旗标+颜色组合；快捷键 `P` 保留 / `X` 拒绝 / `U` 清除旗标 / `R Y G B V` 颜色（再按一次取消）。
- **撤销**：`⌘Z` 或文件管理「撤销」可撤销最近一次移动、重命名、移入废纸篓（废纸篓依赖系统 Trash 可访问，尽量恢复；无可访问路径/目标已占用会明确提示）；复制不进入撤销。
- **文件管理增强**：面板内「上级 / 切换目录…」独立浏览，不改变看图窗口当前目录；`.draggable` + folder row `dropDestination` 拖拽到文件夹行可选复制/移动；后台传输进度条 + 取消；操作后保留星级/旗标/颜色筛选；重命名当前主图/文件夹不再重置筛选；`⌘O` 也改为应用内文件夹选择器。
- **连拍/相似**：自动对比模式从 4 张扩到 **6 张**（3×2）；新增轻量 `BurstGrouper`（按修改时间相邻分组）；「照片」菜单可 `保留当前，其余标为拒绝` 或 `保留当前，其余移入废纸篓…`（确认后）。
- **XMP 同步助手**：「照片」菜单 → `XMP 同步助手…`：字段映射表、扫描 sidecar、字段冲突逐项展示、读回/写入均需方向确认，不静默覆盖；保留未识别 XMP 字段。
- **色彩可信 UI**：直方图卡片标注 `RAW` / `预览` 数据来源；高光/暗部显示 R/G/B 逐通道剪切警告（阈值约 0.15%）；直方图旁信息按钮说明 sRGB 8-bit、无 ICC/HDR/广色域映射策略。
- **结构/测试**：纯逻辑拆出 `FolderScanner`、`SelectionRules`、`FileOps`、`CompareLayout`、`BurstGrouper`；顶栏/菜单拆到 `ContentView+TopBar.swift`；新增 SwiftPM `FramePickTests` 12 项测试（`swift test` 0 失败）。
- 实测：Sony DSC00159 Bayer 207ms（GPU 183ms）；RAF 占位 80ms → 最终 1.9s；线性 DNG 占位 140ms → 最终 6.1s；`SELFTEST marks rating=5 flag=pick color=Red pickFiltered=1`；`SELFTEST undo move=true canUndo=true restored=true files=2/2`。
- 新增 `scripts/ci_regression.sh`、`scripts/build_universal.sh`（模板，未验证）、`docs/分发工程化.md`（未签名/未公证/未启用沙盒，仅检查单）。
- 版本 `0.35.0 (51)`。

## 状态（2026-12-20，v0.34.1）

### v0.34.1（多品牌对焦点实测校准）

- 从 raw.pixls.us（CC0）下载样片实测：Canon EOS R10 CR3、Nikon Z 6_2 NEF、Fujifilm X-T50 RAF、Panasonic DMC-LX100 RW2，加本机 OM System ORF / Sony ARW，全部能在底栏 `焦点` 开启时显示对焦框。
- Fujifilm `FocusPixel` 修正为按嵌入 JPEG 的 `ExifImageWidth/ExifImageHeight`（或 Pixel/Image 尺寸）归一化，**不再用 RawImageFullWidth/Height**；X-T50 样片对焦框正确落在画面中下部（1898/4416, 2086/2944）。
- 验证截图：`/tmp/yuze_sample_canon.png`（CR3 幼牛头部）、`/tmp/yuze_sample_nikon.png`（NEF 中央）、`/tmp/yuze_sample_fuji2.png`（RAF 树丛/水边）、`/tmp/yuze_sample_panasonic.png`（RW2 中央树枝，0.49/0.51）、`/tmp/yuze_focus_orf.png`（ORF 55%/47%）、`/tmp/yuze_focus.png`（Sony 动物眼控）。
- 版本 `0.34.1 (50)`。

## 状态（2026-12-20，v0.34.0）

### v0.34.0（焦点回显扩到多品牌）

- `FocusService` 除 Sony 外新增适配：
  - Canon：`AFAreaXPositions`/`AFAreaYPositions`（中心原点、EOS Y 向上）+ `AFAreaWidths/Heights` + `AFPointsInFocus`/`PrimaryAFPoint`，支持多对焦点合框。
  - Nikon：`AFAreaXPosition`/`AFAreaYPosition`（AFImage 坐标）+ `AFImageWidth/Height` + `AFAreaWidth/Height`。
  - Fujifilm：`FocusPixel`（绝对像素）+ 图像尺寸归一化。
  - Panasonic：`AFPointPosition`（0…1 归一化）。
  - Olympus/OM：`AFFocusArea`（640×480 AF 网格；已用 ORF 真实样片验证）+ `AFPointSelected` 百分比 fallback。
  - Sony：原 `FocusLocation` + `FocusFrameSize` 保持。
- 所有坐标按 LibRaw `sizes.flip` 旋转；测试：Sony DSC00159.ARW 眼控对焦框；OM P4290018.ORF 对焦框居中偏左（55%,47%）正常显示。Canon/Nikon/Fuji/Panasonic 适配代码已编译，尚无本机样片，未实机验证。
- 版本 `0.34.0 (49)`。

## 状态（2026-12-20，v0.33.0）

### v0.33.0（相机对焦点回显）

- 底栏新增 `焦点` 开关（默认开，琥珀色表示开启）：读取 RAW 中相机记录的自动对焦点位置，在图上画琥珀色对焦框 + 中心十字，随适应/100%/缩放/平移跟随。
- `FocusService.swift`：通过本机 ExifTool（`/opt/homebrew/bin/exiftool` 等）异步读取元数据并缓存；支持 Sony `FocusLocation` + `FocusFrameSize`（AF-S / 连续 AF / 动物眼控追踪等模式）、OM System `AFFocusArea` fallback；按 LibRaw `sizes.flip` 将坐标旋转到竖图正确方向；没有元数据/无 exiftool 时不显示也不影响看图。
- `AppState.focusPoint/showFocusPoint`，在 `loadExif` 里延迟加载；切换照片立即清除旧对焦点；`ViewerController.fullImageRect` + `PhotoNSView.onFullImageRectChanged` 提供缩放/平移后的准确显示矩形。
- 自测样例 `/tmp/yuze_focus` 的 DSC00159.ARW（Animal Eye Tracking AF-C，FocusLocation 4293 2280，135×132）：截图中琥珀对焦框准确落在鸟眼部/头部。版本 `0.33.0 (48)`。

## 状态（2026-12-20，v0.32.0）

### v0.32.0（应用内文件管理 + 应用内文件夹选择器）

- 顶栏新增 **文件管理** 按钮：打开应用内面板，管理当前文件夹内的照片和子文件夹。
  - 新建文件夹、重命名（照片连同同名 XMP 评分文件一起改名；子文件夹递归更新目录树）、复制到…、移动到…、移入废纸篓。
  - 列表显示文件夹/照片、星级；点行多选；全选/取消全选；批量操作显示已选数量。
  - 移动有应用内二次确认；废纸篓有确认并明确不会永久删除、XMP 一起移入；重名会拒绝覆盖。
- **应用内文件夹选择器**（`FolderPickerView`）：位置快捷入口（主目录/桌面/下载/文稿 + `/Volumes` 外接卷列表）、路径导航、上一级、新建文件夹、选择当前文件夹；用于顶栏「文件夹」打开源目录，以及「照片」菜单/文件管理的复制/移动目标选择，不再弹 NSOpenPanel 文件选择框（除 ⌘O 菜单命令保留系统面板）。
- AppState 新增 `createManagedFolder`、`renameManagedItem`、`trashManagedItems`、`fileOperationSerial`；`transferPhotos` 支持子文件夹复制/移动及目录重名 `-1/-2` 后缀。
- 自测（/tmp/yuze_fm 两张 ARW，DSC00087 带 4★ XMP）：新建文件夹 ok；重命名 ok、XMP 改名 true、列表更新 true；废纸篓移除 1、失败 0、文件消失、files=1/1；截图 `docs/` 待补（/tmp/yuze_v032_filemanager.png、/tmp/yuze_v032_folderpicker.png）。
- 版本 `0.32.0 (46)`。

## 状态（2026-12-20，v0.31.1）

### v0.31.1（改名 FramePick / 帧择 + 新 Logo）

- 应用正式改名 **帧择 / FramePick**：`Package.swift` 产品/可执行 target = `FramePick`；源码目录 `Sources/FramePick/`，入口 `FramePickApp.swift`；`build/FramePick.app`，CFBundleExecutable `FramePick`，CFBundleDisplayName `帧择`，CFBundleName `帧择`，版本 `0.31.1 (42)`。
- 保留 `CFBundleIdentifier = local.yuze.culler` 以继承原有外接盘/文件夹 TCC 权限与最近文件夹列表；补充 `NSRemovableVolumesUsageDescription`，避免新应用首次访问外接存储时卡在读取。
- 新 Logo（`scripts/make_icon.py` 重写、`Resources/AppIcon.icns` / `AppIcon-1024.png` / `docs/logo.png`）：午夜蓝 squircle + 三张扇形叠放的照片框 + 前面板发光琥珀星 + 蓝白勾角标，表达“从连拍/一组图里择帧”，不再使用羽毛/鸟。
- 文案：空状态 `帧择 / 为摄影人做的快速选图工具 / Sony · Canon · Nikon · Fujifilm · OM System · DNG… · GPU RAW · 极速切图`；日志前缀 FramePick；XMP 错误域 FramePick.XMP。
- 旧 `build/YuZe.app` 已移除；历史 README/NOTES 备份保留。

## 状态（2026-12-19，v0.27.0）

### v0.27.0（对比显示全部自选；退出对比更明确；按星级批量复制/移动）

- 自选对比不再截断为 4 张：选中多少显示多少；≤4 张 2 列，5+ 张 3 列并垂直滚动；自动模式仍取当前起 4 张。自选模式隐藏上一组/下一组，所有格仍共享同步缩放/平移。
- 对比激活时顶栏按钮变 `退出对比`（xmark）；对比中「照片」菜单禁用变暗；新增 Esc 退出对比（PhotoNSView keyCode 53）。
- 批量复制/移动：`AppState.transferPhotos(urls,to,move)`；顶栏「照片」菜单新增 `已选 N 张` 批量项与 `≥N★ 筛选结果（M 张）` 批量项（先用底栏星级筛选，再复制/移动全部筛选结果）；移动确认框显示张数/目标；成功 toast；逐个处理 XMP sidecar、重名 `-1…`。
- 测试：`YUZE_AUTOTEST_TRANSFER_ALL=1` 3 张 ARW+2 XMP 批量复制通过（3/3，notice `已复制 3 张照片`）；5 张自选对比截图 `/tmp/yuze_v027_compare5.png` → `docs/screenshot-compare.png`。版本 `0.27.0 (31)`；v0.26 备份 `_backup/v0.26.0/`。

### v0.26.0（自选对比 + 对比同步缩放/平移）

- 胶片条支持多选：**普通点击**=仅当前；**⇧ + 点击**=从上次点击到当前的连续区间；**⌘ + 点击**=逐张 toggle。选中项橙色描边 + 橙色勾标记（当前仍蓝色描边）。
- 顶栏「对比」按钮在有 ≥2 选中时显示 `对比 N`；进入对比使用自选集合（按文件夹顺序，每页最多4张；未多选则自动取当前起4张）；`自选对比 · N 张` 标题。方向键导航清空多选。
- CompareOverlay 所有格共享 `zoom/pan`：双指捏合（MagnificationGesture）同步缩放 1–8×、拖动同步平移（clamp）；顶部工具 `− 200% + 适应`；切换页/列表重置 fit。点击图像仍选中该张返回单图。
- 截图 `docs/screenshot-compare.png` 更新为 4 张自选、同步 200%（`/tmp/yuze_v026_comparezoom.png`）；版本 `0.26.0 (30)`；v0.25.1 文档备份 `_backup/v0.25.1/`。
- 调试：`YUZE_START_COMPARE_INDICES=16,17,18,19`、`YUZE_COMPARE_ZOOM=2`。

### v0.25.0（连拍对比 + 复制/移动照片）

- **连拍对比**：顶栏「对比」按钮 → 画布显示从当前开始的 2–4 张照片网格（1 列/2 列自适应 2×2），每格 GPU RAW 图（ARW 复用 gpuRawFit，JPG 用全图）+ 文件名 + 星级；顶部上一组/下一组/关闭；点击任一格成为当前照片并回单图；对比时隐藏 EXIF/直方图。截图 `docs/screenshot-compare.png`。
- **复制/移动**：顶栏「照片」菜单 → 复制/移动当前照片到…；NSOpenPanel 选目标文件夹（可新建），移动前 NSAlert 确认；重名自动 `-1,-2…`；同名 XMP sidecar 一起处理；移动后从列表移除并选下一张，复制保留；toast 结果提示。
- 验证：copy/move selftest 通过（ARW+XMP 同步、move 后文件列表 1/1、当前变 DSC00087）；compare 2 张截图正常。版本 `0.25.0 (28)`。

### v0.24.0（对比度档位 −5…+5 + Focus peaking E/D）

- 底栏新增 `− 对比 +0 +`：FRV Variable Contrast 档位 -5…+5，点读数归零；`contrastK = clamp(0.90 + grade*0.08, 0.30, 1.50)`，进入 GPU texture cache key，随 EV/USM 一起重渲染。
- 底栏新增 `峰值`：循环 关 → E 高对比边缘（绿）→ D 细微细节（红）→ both（黄）；`MetalPhotoPresenter` fragment 4 邻居亮度梯度/二阶细节检测，只覆盖显示层（不改 texture/直方图）；阈值 `grad>0.22`（E）、`detail>0.12 && grad>0.04`（D）；100% 截图 `/tmp/yuze_v024_focus.png` 只描出真实边缘，不再满屏噪声。
- 底栏提示精简，1280×800 下 EV、对比、USM、峰值、高光、暗部、EXIF、直方图全部可见。
- 版本 `0.24.0 (27)`；v0.23 文档备份 `_backup/v0.23.0/`；截图 `docs/screenshot-fit.png` 更新为 `/tmp/yuze_v024_fit.png`。

### v0.23.0（曝光 EV 预览 + 高光/暗部溢出提示 + USM 开关）

- 底栏新控件：`− EV +0.00 +`（±0.33EV，范围 −3…+3，点读数归零；只影响预览不改文件）、`USM`（屏幕锐化开/关；关闭时跳过 unsharp Metal pass）、`高光`（激活橙红）、`暗部`（激活蓝）。
- EV 在线性 RGB 乘 `2^EV` 后进入 sRGB/tone/histogram；DecodeService GPU texture cache key 包含 EV/USM，避免误用缓存；Bayer cache 仍按 URL 复用。USM 开关同样进 cache key。
- 溢出提示在 `MetalPhotoPresenter` 的显示 fragment 里做：max(RGB) ≥ 0.985 标红（高光），max(RGB) ≤ 0.025 标蓝（暗部）；不改 GPU texture/直方图；`clipMode` 进入 present 去重。
- 验证：`/tmp/yuze_v023_fit.png`（正常底栏完整显示）；`YUZE_START_EV=1.3 YUZE_CLIP=both` → `/tmp/yuze_v023_clip.png` 可见红/蓝溢出与 `EV +1.30`。版本 `0.23.0 (26)`；v0.22 备份 `_backup/v0.22.0/`。
- 未做：对比度档位、Focus peaking E/D、白平衡预设/旋转/多窗口。

### v0.22.0（星级筛选 + GPU RGB 直方图）

- **星级筛选**：底栏星级后新增筛选菜单（全部照片 / ≥★…≥★★★★★）；非破坏：`allFiles` 保留完整列表，`files` 是评分≥N 的过滤结果；激活时橙色 `≥N★` + `筛选 x/总数`；空结果提示 `没有 ≥N★ 的照片`；评分变化/XMP 异步加载后自动重建；测试 `YUZE_AUTOTEST_FILTER=4/5` 通过（fixture 1 张 4★ → 1/2、0 匹配 → 空提示）。
- **RGB 直方图**：新 `Histogram.swift` + GPU compute `histogram` kernel（finalTex 约 12 万采样，atomic 768 bins，仅读回 3KB）；`GPURawTexture.histogram`；CG/JPEG fallback CPU 192px 采样。图像右上角内 176×84 半透明 RGB 曲线卡（fit 跟随图片右上，手动缩放贴视口右上）；底栏「直方图」开关默认显示。截图 `/tmp/yuze_v022_fit.png` 验证曲线正常。
- 版本 `0.22.0 (25)`；v0.21 文档/截图备份 `_backup/v0.21.0/`；docs/screenshot-fit.png 更新为 v0.22。
- FRV 底部栏/设置分析见 NOTES.md v0.22 段：推荐下一步 H/S 高光/暗部溢出、EV 曝光预览、对比度档位、USM 开关/Focus peaking；面板字号配色、Tab 隐藏、多窗口、白平衡预设等暂不必照搬。

### v0.21.0（去掉 RAW 精解按钮；双指捏合居中；EXIF 紧凑卡片）

- 顶栏移除「RAW 精解」开关按钮：GPU RAW 已为默认常态（rawMode 默认 true）；状态统一 `RAW 色彩`；`YUZE_RAW=0` 仅作相机 JPEG fallback 测试。
- 触控板 pinch（`magnify`）：改为围绕**当前选定中心**缩放（`anchor:nil`；fit 时取图片中心）；⌘+滚轮仍是鼠标锚点缩放。
- EXIF 卡片压到约 **320pt 宽**：单列紧凑行 `相机 / 镜头 / 参数(焦段·光圈·快门·ISO·EV) / 时间`；header 文件名+尺寸紧邻；padding 10×7、行距 3、label 9.5pt/value 11pt；不再 3 列 Grid+Spacer 拉出大空白；仍锚定图片左上角。
- 版本 `0.21.0 (24)`；v0.20 文档备份 `_backup/v0.20.0/`；截图 `docs/screenshot-fit.png` 更新为 v0.21 紧凑界面（DSC00161）。zoom selftest 正常。

### v0.20.0（Bayer texture 复用 + 5-tap cross USM + GPU texture LRU 96）

- `GPURawRenderer` 新增 BayerCacheEntry（r16Uint MTLTexture + 元数据）2 项 LRU：主路径（userInitiated）渲染后保留 unpack 的 Bayer texture，**fit → 100% / zoom 复用同一 Bayer texture**，不再重新 `cb_unpack_raw` + 100MB 上传；prefetch（utility）传 `cacheBayer=false` 不驱逐当前。
- `unsharp` 从 3×3 9 reads Gaussian 改为 5-tap cross（`(4c+N+S+E+W)/8`），全尺寸 sharpen 52ms→31–38ms；观感保持。
- `DecodeService.gpuRawCountLimit` 48→96：fit 2048 texture≈11MB，可缓存整个 63 张 A1 文件夹（在 2GB 预算内），回看命中极快。
- 实测（YUZE_GPU_TIMING=1 DSC00161）：fit→full（zoom actual）full 阶段 `unpack+scan=0ms upload=0ms demosaic=51–95ms sharpen=31–38ms total=82–134ms`（v0.19 同条件 136–153ms）；fit 单帧 91–127ms（含冷页缓存波动）。100% 截图 `/tmp/yuze_v020_100.png` 正常；`raw-status 8660×5784 · RAW 精解`。
- 版本 `0.20.0 (23)`；v0.19.1 文档备份 `_backup/v0.19.1/`；app 已打开观鸟/1。

### v0.19.1（GPU RAW 并发闸门 + CAMetalLayer present 去重）

- `DecodeService` 新增 GPU texture 异步信号量：默认并发 **3**（`YUZE_GPU_WORKERS` 1..6），高优 main 等待队列优先于 utility prefetch；限制同时 unpack+GPU 任务数，避免 hold 时每次 select 重建 prefetch 导致几十个 detached 任务/100MB raw 堆积。`gpuRawTexture` 内先 acquire slot → 再查 cache → renderTexture → finish（release + store）。
- `PhotoNSView.updateImageLayer` 的 CAMetalLayer 分支增加 present 去重：`lastPresentedTexture(weak) / dest / bounds / scale` 相同且 drawableSize 未变、layer 未隐藏时跳过 `nextDrawable + present`；避免 SwiftUI 多次 updateNSView 重复占用 GPU。
- 回归：zoom-in 29% → actual 100% → out 80% → fit 23%，`raw-status RAW 精解`；full GPU timing `unpack+scan 52ms + upload 10 + demosaic 37 + sharpen 52 = 153ms`，readback/cg 0；截图 `docs/screenshot-fit.png` 更新为 v0.19.1 直显 fit（status RAW 色彩 78ms，画面正常）。
- 性能（warm 状态、受系统页缓存/负载影响）：内盘 fast20 最佳曾测 **29.4fps**（3 lanes，2000ms 19 帧 646ms）；加 gate/dedupe 后同目录 11–24fps（测试期间 page cache 被驱逐/后台负载使 unpack+scan 波动到 65–240ms）。外接 <external> warmup 1500ms gate3 16.3fps；cold 7.6fps；zoom hold 7.5fps。下一步继续优化 unpack/upload 流水线与预取/缓存。
- 版本 `0.19.1 (22)`；v0.19.0 文档备份 `_backup/v0.19.0/`。

### v0.19.0（CAMetalLayer 直显 GPU RAW texture——消掉 getBytes→CGImage→Core Animation）

- `GPURawRenderer.renderTexture()` 返回 `GPURawTexture`（MTLTexture + 全尺寸 pixelSize）；颜色管线不变（相机 WB/effectiveMax + FRV S 曲线/hidden exposure/saturation/USM）。旧的 `render` 仅保留为读回 CGImage 的 fallback 包装。
- 新 `MetalPhotoPresenter.swift`：`CAMetalLayer`（bgra8Unorm，sRGB）viewport-sized drawable；全屏三角 + fragment 按 `destOrigin/destSize` 将源 GPU texture 采样到照片显示矩形（fit/zoom/pan 映射统一），框外背景色；不创建大 drawable。
- `DecodeService` 新增 GPU texture LRU/in-flight：`gpuTextureFit`（2048）、`gpuTextureZoom`（2560）、`gpuTextureFull`（全尺寸）。
- `AppState` 新增 `currentGPUImage/currentGPUFitImage`；GPU RAW 主分支、GPU prefetch、zoom settle、100% `ensureFullRawForCurrent` 都使用 GPU texture；CG/JPEG 路径会清 GPU 字段。
- `PhotoCanvasView`/`PhotoNSView` 接收 GPU texture：存在时 `metalLayer` 直显，否则回退原 CGImage/CALayer 路径；修复 `setRatio` guard 只认 CGImage 导致 GPU texture 下点击 100% 无反应的问题；`publishZoomState` 也识别 GPU texture。
- **单帧拆解收益（DSC00161）**：fit 2048 `GPU_TIMING_TEX total=75ms`（readback 0，CG 0；v0.18 95–110ms）；full 8660×5784 `136ms`（v0.18 185–264ms，readback 89ms 消除）。
- **实测**：内盘 20 张 warm GPU RAW fit hold **25.2fps**（v0.18 CG 回读 28.3fps；present 与 compute 共用 GPU）；外接 <external> fit hold 冷 7.2fps、1.5s prefetch 预热后 15.6fps；外部 zoom hold 7.4fps。100% 全尺寸 texture 显示正确（截图 `/tmp/yuze_direct_100.png`），zoom 控件回归通过，RAW OFF 全尺寸 JPEG fallback 仍正常。
- 结论：GPU direct display 底座已打通（无回读、无 CGImage、无 CA 上传）；单帧 latency 明显下降，但持续 hold 仍受 LibRaw unpack(open/unpack 33–57ms) + GPU compute + 外接 SSD 冷读带宽限制。后续：并行管线/更快 demosaic+USM 合并、RAM texture cache 扩大到 FRV RawCache20、GPU 端 prefetch、外盘预读优化。
- 版本 `0.19.0 (21)`；v0.18 文档备份 `_backup/v0.18/`；`docs/screenshot-fit.png` 更新为 v0.19 直显 fit 截图。

### v0.18.0（FRV 式 RAW 常态主路径：并行 unpack + GPU RAW 每帧 + 深预取）

- 用户追问“FRV 也是同样外接 SSD 为什么顺”。诊断：FRV 默认确实是 RAW 常态（白字 R；GPUProcessing2/GPUHalfBayer=0；S 曲线+隐藏曝光+锐化），并靠 **GPU 直接显示 + 10 深预取 + RawCache20/JpegCache30** 隐藏延迟。
- 我们 profiling：warm GPU RAW fit 4320 = unpack+scan 53–57ms、upload 8–11ms、demosaic 6–20ms、sharpen 3–14ms、readback 19–21ms；full readback 87–89ms。瓶颈是全局 LibRaw 锁串行 unpack、4320 输出 50MB 回读、快切默认只用 JPEG 预览。
- 改动：
  1. `cb_unpack_raw` / `cb_free_bayer` 不再持有 `g_libraw_mutex`（独立 handle + 不进入 OpenMP process；压测 4 线程 unpack+scan 58.95 files/s vs 单线程 21.27，无崩溃）；CPU dcraw_process/preview 仍持锁。
  2. `useGpuRaw`/`prefetchGpuRaw` 默认对所有 ARW 启用：**GPU RAW 成为默认每帧主路径**（不再先内嵌预览）；fit 2048px、zoom 2560、settle full；`gpuRawFit` 改回 2048（1280×800 Retina fit 足够清晰，回读 11MB vs 50MB）。
  3. GPU RAW prefetch 加深为 **8 ahead + 1 behind、3 lanes**；in-flight detached tasks 跨取消继续缓存；LRU 最多48项/2GB。
- 实测：内盘 20 张 A1 warm，GPU RAW 主路径 fit hold **28.3fps**（4320 时 19.9）；外接 <external> 观鸟/1 63 张：冷 hold 7.2fps，先 1.5s prefetch 预热后 **16.0fps**，zoom hold 7.7fps（4 lanes 外盘更差 11.1，保持 3 lanes）。单帧首帧 106–240ms；全尺寸 185–264ms `RAW 精解`。
- 仍存差距：外部 SSD 冷读/带宽限制 hold；下一步需要 CAMetalLayer 直显 GPU texture（消除 fit 20ms/full 89ms readback + CGImage/CA 上传）、优化 rawMax scan/open、扩大 RAM RAW cache。当前内盘已接近 30fps RAW 常态；外盘 warm 16fps，冷启动需 prefetch。
- 版本 0.18.0(20)；v0.17 文档备份 `_backup/v0.17/`；色调链（v0.17 S 曲线/隐藏曝光/饱和度/USM）保留；RAW OFF 全尺寸相机 JPEG 保留。

### v0.17.0（GPU RAW 加 FRV 默认色调链路：S 曲线 + 隐藏曝光 + 轻锐化 + 半尺寸 fit 精解）

- FRV 手册 p.114/p.124：默认 RAW 显示 = S 形中间调对比曲线 + Adobe hidden exposure correction + 屏幕锐化，使 RAW 亮度/对比接近相机 JPEG；FRV 默认并非“JPG”，但观感像 JPEG。
- `GPURawRenderer` 在颜色准确的 RAW 转换（相机 WB cam_mul + rgb_cam + effectiveMax + gain）后新增显示阶段（sRGB 域）：
  - `toneGain=0.99`（隐藏曝光基线）、`contrastK=0.90`、`tonePivot=0.42`、`saturation=1.08`；
  - 公式：`tone = clamp(s*0.99)` → `tone + 0.90*tone*(1-tone)*(tone-0.42)` → luma + 1.08*(tone-luma)。
  - 第二 Metal compute pass `unsharp`：3×3 Gaussian 模糊，`out = c + 0.35*(c - blur)`，半径 1px、强度 0.35，显示级锐化（不写入原 RAW 缓存）。
  - DSC00161 统计校准：GPU RAW 原始 lum std 37.9 / sat 0.237 → 加色调后 lum std ~41.4 / sat ~0.296，内嵌相机 JPEG 42.0 / 0.286；观感明显从“平”变成接近 FRV/QuickLook 的对比与饱和。
- `gpuRawFit` 分辨率 2048 → **4320px（约半尺寸，A1 4320×2886）**，停稳 fit 更清晰；仅用于停稳，不影响快切预览。
- 实测（DSC00161）：gpuRaw 4320 **142ms** → `RAW 色彩`；gpuRaw full **264ms** → `RAW 精解`；无 Metal 编译错误；`YUZE_ZOOM_START=actual` → `RAW 精解`。
- 保留：RAW OFF = 全尺寸内嵌相机 JPEG（8640×5760，QuickLook/FRV 的 JPEG 观感）；RAW ON 默认 = GPU RAW + FRV 风格色调。FRV 还支持 `J` 切换 RAW/内嵌 JPEG、深预取/缓存 20 RAW+30 JPEG；我们保留预览快切 + 停稳精解（每帧 GPU RAW 仍受外接盘全集读取与 LibRaw 串行 unpack 限制）。
- 版本 `0.17.0 (19)`；v0.16.2 文档备份 `_backup/v0.16.2/`；截图 `docs/screenshot-fit.png` 更新为 DSC00161 GPU RAW（2560×1600，RAW 色彩，EXIF 卡在图片内左上角）。

### v0.16.2（确认 GPU RAW 对齐 LibRaw；RAW OFF 提供全尺寸相机 JPEG 观感）

- 用户截图 DSC00161.ARW 对比：左羽择较平/淡，右 QuickLook 更艳/锐 → “还是不对呢”。
- 实测当前 GPU RAW vs LibRaw CPU half AHD：mean CPU [92,102.4,85.1] vs GPU [93.3,104.3,86.5]，RMSE **4.6/255**（4330×2892）；GPU RAW 已正确对齐 RAW 显影。
- 提取 DSC00161 内嵌相机 JPEG（8640×5760）与 QuickLook 右图观感一致：饱和/对比更高（RAW sat 0.238/std lum 47.2，JPEG sat 0.287/std 52.2）。QuickLook 显示的是相机内嵌 JPEG（相机色调/锐化），不是 RAW；FRV 默认 RAW 也较暗/平。
- RAW 精解 **OFF**（相机观感）：新增 `scheduleEmbeddedSettle`，停稳后加载**全尺寸内嵌 JPEG**（8640×5760，A1），状态 `相机 JPEG`，fit/100% 都清晰；100% 切换后 80ms 即调度。不再停在 2048/2560 放大发软。
- RAW 精解 **ON**（默认）：GPU RAW（真 RAW 色彩；fit `RAW 色彩`，100% `RAW 精解`）；与 OFF 可一键切换比较。
- 版本 `0.16.2 (18)`；v0.16.1 文档备份 `_backup/v0.16.1/`。
- 待确认：默认用 RAW（当前）还是 QuickLook 相机观感？或给 RAW 加相机风格调色（近似 QuickLook）。

### v0.16.1（缩放/调整窗口尺寸时 EXIF 实时跟随图片左上角）

- 用户反馈“缩放的时候 exif 不固定在照片左上角”。根因：`ContentView` 没有观察 `ViewerController`（只 observe `AppState`）；`fitImageRect` 更新时没有发布者触发 SwiftUI 重排，EXIF 卡停留在旧偏移。窗口 resize 时图片已重新布局，但卡片没跟着动。
- 修复：`YuZeApp` 额外 `.environmentObject(state.viewer)`；`ContentView` 增加 `@EnvironmentObject var viewer: ViewerController`；`exifOverlay` 改用 `viewer.fitImageRect`，因此 `ViewerController.objectWillChange` 会驱动卡片重排。
- `PhotoNSView.updateImageLayer` 对所有缩放状态报告 clamped top-left rect（`x: max(dest.minX,0), y: max(bounds.height-dest.maxY,0), width: dest.width, height: dest.height`）；fit 时为实际图片矩形，手动放大超出视口时左上钳到 0（平移不再频繁刷新 SwiftUI），中间倍率仍有一轴黑边时也能贴住可见图片左上角。
- 实测：`YUZE_RESIZE_WINDOW=900x620` 模拟 live resize，`RESIZE window=(900.0, 620.0) fitRect=(28.064, 0.0, 610.871, 408.0) zoom=14%`（图片实际 x=28.06、宽 610.87，卡片新偏移为 28.06+12=40.06pt、宽 ≤586.87pt）；无截屏（测试时桌面已锁屏）。
- 版本 → `0.16.1 (17)`；v0.16 文档/截图备份 `_backup/v0.16/`；`YUZE_RESIZE_WINDOW=WxH` 为调试用窗口尺寸模拟钩子（默认不启用）。

### v0.16（修复 GPU RAW 色彩偏差：相机 WB + 逐张有效最大值的处理）

用户反馈“你的解 RAW 是不是有问题，色彩差距很大”。复现确认 v0.13–v0.15 的 Metal GPU RAW 管线有两处调色错误，Q 修正如下：

1. **GPU 用了错误的初始白平衡**
   - C 桥接 `cb_unpack_raw` 之前取的是 `libraw_open_file` 后的 `color.pre_mul`。实测 A1 两张不同的照片 `pre_mul` 完全相同 `[2.4968,0.9349,1.2631]`，它是默认/日光 profile；LibRaw CPU 在 `use_camera_wb=1` 时使用的是 **`color.cam_mul` 归一化到 G=1**（A1 DSC00080: `[2.752,1,1.336]`、DSC00087: `[2.699,1,1.378]`、C2 DSC04159: `[2.450,1,1.628]`）。所以 C2/A1 不同光线照片在 GPU 下出现明显偏暖/偏绿。
   - 修复：`cb_unpack_raw` 把相机白平衡乘数归一化写入 `preMul`（`cam_mul[0]/cam_mul[1], 1, cam_mul[2]/cam_mul[1]`），没有 `cam_mul` 才回退 `pre_mul`。
2. **没有复现 LibRaw 的 `adjust_maximum()`（逐张有效最大值）**
   - 读 LibRaw 源码 `adjust_maximum()`：黑电平扣完后若实际最大有效值在 `0.75*maximum ... maximum` 之间，则 `maximum` 改为该实际最大值。LibRaw process 后实测：A1 DSC00080 黑=0、maximum=15871；**DSC00087 maximum=12310**（约 0.776×15871）；C2 DSC04159=15871。GPU 之前固定用 16383-512，所以 DSC00087 比 CPU 暗约 12–29%，而 C2 的 WB 偏差又让它看起来更浅/偏暖。
   - 修复：`cb_unpack_raw` 扫描一次 raw Bayer（50M ushorts）求 rawMax，按 LibRaw 同公式计算 `effectiveMax`；`out.white = effectiveMax + black`，GPURawRenderer 继续用 `invRange = 1/(white-black)` 即 `1/effectiveMax`。GPU 固定增益因 `preMul` 现在 G=1（旧值 G=0.9349 已隐含）从 2.30 调整为 **2.15**。
3. **校验（half-size 4330×2892 GPU 原型 vs LibRaw CPU half AHD 同参数 `bright=2.1/no_auto_bright`）**
   - 修改前：A1 DSC00087 CPU mean `[115.1,134.6,91.4]` vs GPU `[99.3,124.1,83.2]`，RMSE 13.66；C2 CPU `[90.8,102,115.5]` vs GPU `[101.7,106.5,107.6]`，RMSE 14.18（明显 WB/亮度错）。
   - 改为相机 WB（gain=2.15）后：A1 DSC00080 GPU `[104.7,125.7,83.2]` vs CPU `[103,124.3,81.2]` RMSE 5.5；C2 `[96.3,103.8,117.2]` vs CPU `[90.8,102,115.5]`，RMSE 12.15（色调已对齐，残余为双线性 vs AHD）；A1 DSC00087 再加 effectiveMax=12310 的缩放（1/12310 vs 1/15871，提亮约 1.29×）后应与 CPU 对齐（同公式已在 CPU `adjust_maximum()` 实测验证）。
   - 说明：GPU RAW 为双线性去马赛克，CPU 为 AHD；细节/噪点略有差异属正常，颜色/曝光以相机 WB + 有效最大值对齐为准。
4. 保留 v0.15 全部修复：默认 RAW 精解开启（fit 停稳 GPU RAW 2048 / 100% 全尺寸 GPU RAW）、快切预览 + 0.20s 渐变、EXIF 卡锚定在图片实际左上角、缓存/预取/EXIF 延后加载。

### v0.15（默认回 RAW 渲染；EXIF 锚定到图片左上角）

1. **默认恢复 RAW 精解（v0.14 的纯预览默认不对）**
   - 用户指出“不点 RAW 精解就只是看 JPG，不是 FRV 的效果”；v0.14 默认 `rawMode=false` 确实只看内嵌 JPEG。v0.15 `rawMode` 默认恢复 `true`：**打开即 RAW 精解生效**；停稳 fit 显示 GPU Metal RAW 2048（状态 `RAW 色彩`），100% 手动倍率显示 GPU 全尺寸 RAW（状态 `RAW 精解`）。
   - 快切期间仍用内嵌 fit/zoom 预览（2048/2560）保证速度，停稳 260ms 后换成 GPU RAW，保留 0.20s 交叉淡出。原因是每帧 GPU RAW 实测：冷缓存 5.9–8.2fps、暖 OS 页缓存 11.2fps（unpack 32ms 串行 + 100MB GPU 纹理上传 + 回读）；无法做到 FRV 级别 30fps。默认停稳后看到的确实是 GPU RAW，而不是 JPEG。
   - 实测 v0.15（`2026.12.6观鸟/1`）：默认 RAW=1 fit hold 2500ms **30.9 fps** → settle `8660 × 5784 · RAW 色彩 raw=true`；放大 hold 2500ms **30.6 fps** → settle `RAW 精解 raw=true`；`YUZE_ZOOM_START=actual` → `RAW 精解`。默认（无 YUZE_RAW 环境）现在走同一 RAW 流程；AUTOTEST 无显式 YUZE_RAW 仍默认关（测试预览路径）。
   - 100% 视图：默认 RAW 下 `handleZoomModeChange` → `ensureFullRawForCurrent`（GPU full 240ms）→ 真实全尺寸 RAW 替换；不会像 v0.14 默认那样停在 2560 预览上发软。
2. **EXIF 信息卡跟着图片左上角，不再压到黑色区域**
   - 根因：之前 EXIF 卡放在 canvas 左上角（整个 ZStack 的 padding 14），fit 模式图片左右有黑边，卡就跨到黑边上，比例也显宽。
   - `PhotoNSView.updateImageLayer` 在 fit 模式计算实际 `dest`（图片显示矩形，AppKit 坐标），换算为 SwiftUI top-left 坐标（`y = bounds.height - dest.maxY`），通过 `onFitImageRectChanged` 回调 → `ViewerController.fitImageRect`（@Published；仅在变化 >0.5pt 时更新，不动画/pan 时不触发）。
   - `ContentView.exifOverlay`：`anchorX = max(rect.minX, 0) + 12`、`anchorY = max(rect.minY, 0) + 12`；卡片宽度 `min(620, max(240, rect.width - 24))`，保证落在图片内部；手动倍率/放大时图片铺满视口，锚定视口左上角 12pt（图片左上角被裁出屏幕时不会跑到黑区外）。fit 卡片不再外溢黑边/侧栏，宽度随图片可见宽度收紧。
   - 外观仍是 v0.13 的 Lightroom-style label/value 网格（文件名/尺寸 header + 3 行字段）；v0.15 只修锚定/宽度。
3. **保留 v0.14 的缓存优化**：fit LRU 64 / zoom LRU 48 / 各 1GB；方向性预取 3 ahead + 1 behind、3 lanes（10 ahead/5 lanes 实测反慢）；EXIF 延后 100ms 加载（hold 24.7→30.9 fps）。

### v0.14（上一轮：默认纯预览，已在 v0.15 纠正默认）

1. **默认模式就是你看中的“深预取/缓存 + 内嵌预览”**
   - `rawMode` 默认从 `true` 改为 **`false`**：正常打开照片时 fit 用 **2048px 内嵌预览**、手动放大用 **2560px 内嵌预览**，切图期间及停稳后都不再自动换成 GPU RAW——**彻底没有 JPEG→RAW 跳色/渐变**。顶栏「RAW 精解」按钮变成显式的 RAW 开关（点开时才走 v0.13 的 GPU RAW 管线，默认不启用）；`YUZE_RAW=1` 仍可显式测试 RAW 路径。
   - 语义与 FRV 的 `J`（RAW / 内嵌 JPEG 切换）一致：默认快预览；要 RAW 时再按按钮。
2. **缓存放大**
   - `fitPreview` LRU：上限 24→**64 张**，预算 `physical/16`（16GB→1GB，A1 2048px 约 11MB/张）。
   - `zoomPreview` LRU：上限 24→**48 张**，预算 `physical/16`（A1 2560px 约 17MB/张）。
   - GPU RAW LRU 保持 physical/8、最多48项（只在 RAW 开关启用时使用）。
3. **预取深度/泳道做了实测调优**
   - 试过“10 张提前 + 2 张后方 + 5 条并行泳道”（对标 FRV）：**反而更慢**——A1 fit hold 25.2fps（默认）、zoom hold 20.7fps；调成 4 条泳道也未见提升。原因：我们的内嵌预览仍是 CPU ImageIO 解码（A1 2048px 约 50ms/张），更多并发会抢当前帧 CPU/内存带宽；FRV 的深预取+高并发靠 GPU 解码/上传才划算。
   - 最终取实测最优：**方向性预取 3 ahead + 1 behind、3 条泳道**；前进/后退按 `prefetchForward` 方向预取；LRU 仍保持放大后的容量。`YUZE_LANES` 可调。
   - 默认预览 fit hold 2500ms：**30.0 fps**（v0.13 用 5 lanes 时 25.2）；默认 zoom hold：25.3fps；`YUZE_RAW=1` fit hold：**30.4 fps** → GPU settle `RAW 色彩 raw=true`。
4. **EXIF 延后加载，避免每帧刷新拖慢切图**
   - v0.13 的 hold 从 30 掉到 24.7fps，定位到 `loadExif` 每帧都清空/发布 exif，触发额外 SwiftUI 渲染 + ImageIO 元数据工作；v0.14 `loadExif` 先 `sleep 100ms`（可取消），快速连播中自动取消，**停稳后才读/显示当前张 EXIF**；`exifTask` 在切换/打开文件夹/退出时取消。EXIF 卡内容/位置不变（v0.13 的 Lightroom 风格）。
   - 实测恢复：默认预览 fit hold 24.7→**30.0 fps**。

### v0.13（Metal GPU RAW 管线 + Lightroom 风格 EXIF）

1. **真正用上 Mac GPU：Metal Bayer 去马赛克 + RAW 调色**
   - 新 C 桥接 `cb_unpack_raw()`：LibRaw 只做 open + **unpack**（A1 暖缓存约 32ms / C2 约 21ms，不做 CPU AHD 去马赛克），返回 16-bit Bayer 平面 + raw 尺寸/margins/filters、`pre_mul`、`rgb_cam`、black/white。`cb_free_bayer` 释放句柄。
   - 新文件 `Sources/YuZe/GPURawRenderer.swift`：Metal compute kernel `rawDemosaic`：
     * 上传 Bayer 到 `r16Uint` 纹理（shared），GPU 每个输出像素按 CFA 做 RGGB 双线性去马赛克（R/G/B 邻域、G 行按左右色分别处理）；
     * 减去 black=512，归一化；应用相机白平衡 `pre_mul`；乘 `rgb_cam`（camera RGB→线性 sRGB）；固定曝光增益 `2.30` 对齐原 CPU 固定曝光基线（bright=2.1）；sRGB transfer（线性段 12.92 / 幂段 1.055·x^(1/2.4)−0.055）；输出 `rgba8Unorm` 纹理 → `CGImage`。
     * 原型验证 A1 half（4330×2892）GPU kernel + 50MB 回读约 **34ms**；与 CPU LibRaw half AHD 输出对比：均值 CPU [100.5,117.3,80.5] vs GPU2.3 [99.5,118.7,83.2]，全图 **RMSE ≈5.4–5.7/255**；视觉对比几乎一致（GPU 双线性略软）。
   - `DecodeService.gpuRawFit(2048px) / gpuRawZoom(2560px) / gpuRawFull(full visible dims)`：独立 GPU RAW LRU（预算 physical/8 夹 1–2GB、最多 48 项、in-flight 去重）；实际集成后：
     * 停稳 fit：`scheduleRawSettle` 先试 `gpuRawFit`（2048px RAW）→ `applyGPUPreview`，状态 `8660 × 5784 · RAW 色彩`，失败才退回 CPU rawHalf；实测 A1 约 **195ms**（含冷读 ARW 100MB）。
     * 放大停稳 / 100%：`gpuRawFull` 全分辨率 RAW，实测 A1 全尺寸（8660×5784）约 **240ms**（v0.12 CPU full 约 0.67s 暖缓存）；`ensureFullRawForCurrent` 先走 GPU，失败退回 CPU。
   - **为什么快切仍用内嵌预览而不是每帧 GPU RAW**：实测把 GPU RAW 用于每个 fit/zoom 预览帧，虽然 GPU kernel 很快，但每帧都要从外接 SSD 读完整 100MB ARW（725MB/s → 理论上限约 7fps A1；LibRaw unpack 还有一把锁），实测 fit hold **8.2fps**、zoom hold **6.0fps**。FRV 的 30fps 也不可能每帧读完整 RAW：它靠深预取/缓存 + 内嵌 JPEG/缩略预览。因此 v0.13 的架构是：**快速翻图 = 内嵌 2048/2560 预览（30fps）；停稳后 fit/100% 的 RAW 由 Metal GPU 去马赛克渲染**（不再用 CPU AHD），RAW 的 fit 与 full 都走同一 GPU 管线、颜色一致；预览→GPU RAW 保留 0.20s 交叉淡出。
   - 实测（`2026.12.6观鸟/1` A1 63 张）：fit hold 2500ms **26.7 fps**（trace 下 62 帧/2323ms）→ 停稳 `8660 × 5784 · RAW 色彩 raw=true`（GPU 2048）；zoom hold 2500ms **26.7 fps** → 停稳 `8660 × 5784 · RAW 精解 raw=true`（GPU full）；`YUZE_ZOOM_START=actual` 样本 → RAW 精解。
2. **EXIF 改成 Lightroom 风格信息卡**
   - 位置从图像左下角移到**左上角**（Lightroom Loupe Info 的位置），半透明深色圆角卡（maxWidth 620）。
   - 顶部一行：文件名（等宽字体）+ 右对齐 `8660 × 5784 · ARW`；细分隔线；下方 `Grid` label/value 列：
     | 相机 | 镜头 |
     | 焦距 | 光圈 ┃ 快门 |
     | ISO | 曝光补偿 ┃ 拍摄时间 |
   - label 小号灰（opacity .40，10pt），value 白（11pt，opacity .86）；不是原来的圆点串文本。字段值来自 `EXIFService`：相机/镜头/焦距/光圈/快门/ISO/EV/日期/格式；底栏 `EXIF` 按钮切换，默认显示。
   - 截图 `docs/screenshot-fit.png` 已更新为 v0.13：左上角显示 `DSC00080.ARW / 8660 × 5784 · ARW / 相机 SONY ILCE-1 / 镜头 FE 200-600mm F5.6-6.3 G OSS / 焦距 588mm / 光圈 f/6.3 / 快门 1/400s / ISO 1000 / 曝光补偿 EV 0 / 拍摄时间 2026-12-06 15:51:51`。
3. **保留 v0.12**：放大快切（2048/2560 内嵌预览）、0.20s 预览→RAW 渐变、EXIF 读取缓存。

### v0.12（放大后也快切 + JPEG→RAW 柔和过渡 + EXIF 信息）

1. **放大后切图不再每张等全尺寸 RAW**
   - 根因：v0.11 一旦手动倍率（如 82%）就不再算 fit，`useZoomPreview` 不存在，切图走旧的纯 RAW：每张先等 rawHalf，还 `ensureFullRawForCurrent()` 触发全尺寸 RAW（A1 ≈0.67s）；而且即使换成全尺寸 JPEG，50MP RGBA ≈199MB 每帧 Core Animation 上传约 60ms，A1 只有 ~10fps。
   - v0.12 新增 `DecodeService.zoomPreview(for:)`（独立 LRU：2560px fit 预览，`FastFitPreview` 带真实 `pixelSize` 8640×5760 等）：**放大状态切图先显示内嵌 JPEG 预览**，停 260ms 后只给当前张解一次全尺寸 RAW 并换成 `RAW 精解`。不再每步触发全尺寸 RAW。
   - 长按放大连播时用更小的 2048px fit 预览（≈11MB/帧，CA 上传便宜）；单步放大用 2560px 预览（更清晰）；两者停稳后都被全尺寸 RAW 替换。`startPrefetch` 放大时预取 3 路 zoomPreview / 2048 fit 预览，不再预取 rawHalf 邻图。
   - 实测（`2026.12.6观鸟/1` A1）：放大长按 2500ms **26.3–29.4 fps**（v0.11 9.8 fps），停稳 `holdSettled status=8660 × 5784 · RAW 精解 raw=true`；晚霞 C2 放大长按 3000ms **28.0–25.4 fps**（v0.11 16.3），停稳 RAW精解。fit 长按仍 28.7–30.2 fps。
2. **JPEG→RAW 颜色渐变，不再突然跳色**
   - `PhotoNSView` 新增 `transitionLayer`：同一张照片由预览升级为 RAW（`AppState.selectionID` 不变）时，旧 JPEG 预览在 **0.20s easeInEaseOut** 内淡出，露出下方的新 RAW；不同照片之间不使用渐变（`selectionID` 变化直接换图，不会出现两张不同照片叠影）。
   - 注意：这是**缓和颜色差异**，不是把 Sony 机内风格校准成 LibRaw RAW 调色；FRV 之所以没有 JPEG→RAW 跳色，是因为它用 GPU 直接显示 RAW（不需要 JPEG 占位）。我们仍 CPU 为主，所以采用预览优先 + 0.20s 渐变；如果觉得仍想更“RAW 一致”，下一步需要把机内预览做色彩匹配或 GPU RAW 管线。
3. **新增 EXIF 读取与显示**
   - 新文件 `Sources/YuZe/EXIFService.swift`：ImageIO 读取相机 Make/Model、镜头 LensModel、焦距/35mm 等效、光圈、快门、ISO、曝光补偿、原始拍摄时间；actor 异步 + 400 条缓存 + in-flight 去重。首次冷读 Sony ARW 元数据 ~134ms（RawCamera 初始化一次），之后约 2ms，后台读取不阻塞画面。
   - `AppState` 新增 `exif/showExif/selectionID`；`ContentView` 图像区左下角半透明 EXIF 浮层（默认显示）：
     `SONY ILCE-1 · FE 200-600mm F5.6-6.3 G OSS`
     `588mm · f/6.3 · 1/400s · ISO 1000 · EV 0`
     `2026-12-06 15:51:51 · ARW`
     底栏新增 `EXIF` 按钮可隐藏/显示。JPG 同样读取。

### v0.11（学习盯帧/FRV：每一张 fit 都先预览，再 RAW 升级）

1. **不只是长按：单步点按也走极速预览优先**
   - 之前的 v0.10 只有按住方向键 / RAW 关闭时才走 `fitPreview`；单步点按仍等半尺寸 RAW（A1 约 140ms/张）。而 Windows 的盯帧（Yet Another Image Viewer）机内预览优先，源码记录点按中位约 8ms；FRV 也用 GPU/小预览快速出帧。
   - v0.11 把 ARW 适应窗口的**所有**选择（单步/长按/跳胶片条）都改为 `useFastFit = isARW && viewer.isFit`：立即显示 2048px fit 内嵌预览（状态 `W×H · 预览 · timing`；长按显示 `快速预览`），`scheduleRawSettle` 停 **260ms** 后只给当前张解半尺寸 RAW 并替换为 `RAW 色彩`；任何新的选择都会取消旧 settle，latest-wins。
   - 只有已经处于 **100% / 手动倍率** 时才直接用 RAW 路径（半尺寸→全尺寸 RAW）；RAW 开关关闭则手动倍率加载全尺寸 JPEG（`ensureFullPreviewForCurrent`）。
   - fit 模式下 `startPrefetch` 只预取 `fitPreview`（3 路并行 ImageIO），不再预取 rawHalf 邻图，也不再在每次选择时读整个 ARW 做 page-cache read-ahead（`startFilePrefetch` 仅保留给手动倍率的纯 RAW 路径）。省下外接盘 I/O 与 CPU，也避免预取数据挤占预览帧。
2. **实测（用户截图文件夹 `/Volumes/<external>/2026.12.6观鸟/1`，63 张 A1，每张 108.7MB）**
   - 单步点按 `YUZE_AUTOTEST=10 YUZE_RAW=1`：首步 96ms，之后 step 2–10 为 **18–48ms**（状态 `8640 × 5760 · 预览 · 缓存命中`；v0.10 为 118–169ms/张的纯 RAW）；停稳 1.8s 后 `raw-status 8660 × 5784 · RAW 色彩`。
   - 长按 `HOLD=2500ms`：**28.7–30.0 fps**（62 张在 2.07–2.16s 到末尾；v0.10 28.6–28.8）；`holdSettled status=8660 × 5784 · RAW 色彩 raw=true`。
   - 其它文件夹：晚霞 C2 长按 3000ms **29.7 fps**（90 帧）→ settle RAW；观鸟(161) A1 长按 2500ms **30.6 fps**（77 帧）→ settle RAW。
   - RAW 关预览单步：samples 1→2→3 步 66/20/18ms（fit-only，状态普通宽×高）；RAW 开 100% 启动：`first 预览` → `raw-status RAW 精解`；双击顶栏/贴边吸附自测不变。
   - 与盯帧记录（Windows 本机，预读后点按中位约 8ms、长按约 30.0fps）相比：长按同为 **约 30fps**；单步从 ~140ms 压到 **18–48ms**（冷首步约 96ms），仍比盯帧的 8ms 高，剩余在 SwiftUI 渲染与固定 1/60s 帧节奏。下一步可继续压主线程渲染（分离小型 Observable）和做更轻的预览段读取。

### v0.10（上一轮：找到长按卡顿的真正瓶颈）

1. **根因：快切预览时仍在每张解码 50MP 全尺寸 JPEG**
   - v0.9 长按快切走 `DecodeService.images(for:)` 的 `PreviewBundle`：为了以后能立刻 100%，每张都同时解码 full（A1 8640×5760，199MB，约 80–90ms）+ fit（3072px）；但 fit 视图只显示约 1456px 宽，full 这张图在 fit 下根本用不到。结果这个 63 张 A1 文件夹 `RAW=1` 长按只有 10.8 fps，`RAW=0` 预览也只有 11.0 fps —— 瓶颈是 full JPEG，不是 RAW。
   - 新增 `DecodeService.fitPreview(for:)` / `FastFitPreview`：对 ARW 直接从 LibRaw 取内嵌 JPEG，用 ImageIO **只解到 2048px**（A1 benchmark 约 50–55ms，C2 更短），不再解 full；`pixelSize` 仍用 `CBRawPreview.width/height`（A1 8660×5784 / C2 7028×4688… 预览宽高）保证 fit/100% 几何正确。独立 LRU：预算 physical/40（128–512MB）、最多 24 张、in-flight 去重；`clearCache()` 一并清。
   - 3 条预取泳道在快切/RAW 关的 fit 模式下预取 `fitPreview`（3 路并行 ImageIO，不再抢 LibRaw）；full 50MP JPEG 只有真正进入手动倍率时才由 `ensureFullPreviewForCurrent()` 解码（RAW 关时），RAW 开时仍是半尺寸 RAW → 全尺寸 RAW。
   - `select` 在 `ARW && fit && (fastPreviewActive || RAW关)` 时走这一条 fit-only 路径：`currentImage=nil`、`currentFitImage=fitPreview.image`、状态显示完整分辨率 + `快速预览`（长按）或普通预览（RAW 关），100%/手动倍率完全不受影响（RAW off 100% 截图验证正常）。
2. **实测（你截图这个 `/Volumes/<external>/2026.12.6观鸟/1`，63 张 A1，每张 108.7MB）**
   - `YUZE_FOLDER=…/1 YUZE_RAW=1 YUZE_AUTOTEST_HOLD=3000 YUZE_AUTOTEST_HOLD_WAIT=1`：**28.6–28.8 fps**（62 张在 2.16s 跑到文件夹末尾；v0.9 10.6，v0.7 约5）；停稳 `holdSettled status=8660 × 5784 · RAW 色彩 raw=true`。
   - `RAW=0` 预览长按：**30.5 fps**（62 张 2.03s；v0.9 11.0）。单步 RAW 关：首张 85ms，之后 18–79ms（多数缓存命中）。
   - 其它文件夹回归：晚霞 C2 RAW 长按 3000ms **28.5 fps**（86 帧）→ settle RAW；观鸟 161 张 A1 长按 2500ms **29.3 fps**（74 帧）→ settle RAW；单步纯 RAW（samples）仍 140/136/101ms、状态 RAW 色彩；RAW 开 100% → RAW 精解。
3. **说明**：`RAW 精解` 开着时，长按连播仍显示 `快速预览`（此时是机内 JPEG 色彩、fit 预览 2048px 放大到窗口），松手停 320ms 后只给停住那张换 RAW（约 0.4–0.5s 内到位），**单步/点按仍直接 RAW**；RAW 关则一直预览、进入 100% 才加载全尺寸 JPEG。触控板逻辑沿用 v0.9 的 `NSScrollView` 实测符号（x/y 都 `-=`）。

### v0.9（触控方向按 Quick Look 实测对齐 + 第一轮切图优化）

1. **触控板方向：直接用系统 `NSScrollView` 做了符号实测**
   - 离屏 `NSScrollView`（flipped document）投递合成滚轮事件：`scrollingDeltaX = +10` → clip `bounds.origin.x` 500→490（内容**右移**）；`scrollingDeltaY = +10` → `bounds.origin.y` 500→490（内容**下移**）。即标准滚动视图里 **内容位移 = 负的 delta**（两个轴都一样）。
   - 所以改为 `center.x -= Δx / pointsPerPixel`、`center.y -= Δy / pointsPerPixel`（v0.8 横向 `+=` 仍然是反的；纵向 `-=` 保留）。
   - 自然滚动 ON：手指右→左时 Δx 为负 → 图片**左移**，与系统 Quick Look 的拖拽方向一致；上下同理。⌘+滚轮/捏合以指针为中心缩放不变。**仍需实机最后确认。**
2. **切图卡顿优化（晚霞 578 张 A7 C II / 观鸟 A1，外接 <external>）**
   - **后台文件 read-ahead**：`AppState.filePrefetchTask` 仅做 I/O，顺序把后面几张 ARW 读进 macOS 页缓存，与 LibRaw 当前帧的 CPU 解码重叠；不并发调用 LibRaw（保持 v0.7 的互斥安全）。C2 的 `rawHalfDone` 由 120–178ms 降到 50–81ms；纯 RAW 路径长按模拟 C2 5.2→8.9 fps、A1 4.5→6.7 fps。
   - **长按连播改自适应快切**：按住方向键（`isRepeat`）时 `fastPreviewActive=true`，连播画面走双尺寸内嵌 JPEG 预览包（3 泳道并行），状态栏显示 `W × H · 快速预览`；松手后停 **320ms** → 只对停住的这一张解半尺寸 RAW → 整张一次性换成 `RAW 色彩`。**单步/点按仍是纯 RAW 路径**（`RAW 色彩`，不出现 JPEG 占位）；停稳 RAW 后邻图预取也恢复为 rawHalf。
     * 长按模拟 2000–3000ms：C2 **14.9–15.4 fps**（v0.7 5.2）；A1 **10.3 fps**（v0.7 4.5）。`YUZE_AUTOTEST_HOLD_WAIT=1` 验证松手后 `holdSettled status=7028×4688 · RAW 色彩 raw=true`。
     * RAW 关掉时预览连播 17.7–18.3 fps。快切时看到的是机内 JPEG 色彩；停稳后一次性切换成 RAW，不再每张来回闪。
   - **少做无用渲染**：`isLoading` 改为内部非 `@Published` 标志；新增 `showLoadingBadge`（仅文件夹首帧显示）；`index` 与图像状态在解码成功时同批更新，避免先渲染“新索引旧图”再渲染一次；`minFrameInterval` 1/30→1/60。
   - 试过用 LibRaw 内嵌预览生成胶片条缩略图，但与串行 LibRaw 争锁使 A1 长按掉到 4.8–5.1 fps，**已回退**（保留 ImageIO 缩略图）。
   - 与 FastRawViewer 的差距：连播上限约 C2 15 fps / A1 10 fps（预览包/胶片条/主线程渲染限制）；停稳后 RAW 升级约 0.4–0.5s。若要求“始终 RAW 且接近 30fps”，需把 LibRaw 换成非 OpenMP 构建并做多路并行 RAW 解码（下一步）。
3. **v0.8 其它修复保留**：贴边半屏/铺满/四分屏、窗口最小 720×460、窄窗顶栏自适应、双击顶栏 AppKit monitor（窗口坐标 84pt 命中，含原生 title-bar）、无“读取中”徽章、LibRaw 互斥与安全退出。

### v0.8（第二轮反馈；其中横向触控符号已在 v0.9 更正）

1. **触控板方向与系统 Quick Look 对齐**
   - （**v0.9 已更正**：横向也应为 `-=`；此条保留作历史）v0.8 当时写的是横向 `center.x += Δx / pointsPerPixel`、纵向 `center.y -= Δy / pointsPerPixel`。
   - 依据 AppKit 自然滚动语义（`scrollingDelta` 已被系统按自然滚动反转）：两指右移照片右移、两指上移照片上移，和系统 Quick Look / `NSScrollView` 一致。`⌘`+滚轮/捏合以指针为中心缩放、鼠标滚轮平移同时保留。真实触控板仍需你实机确认。
2. **拖动窗口贴边自动排布（半屏 / 铺满 / 四分屏）**
   - 顶栏拖动松手时由 `TopBarMonitor` 调 `WindowChrome.snapToEdge(for:mouse:)`：靠近屏幕**左/右边缘 → 左/右半屏**；靠近**顶边 → 铺满可见桌面**；**四个角 → 对应 1/4 屏**；其他位置不变。吸附前记录 `savedFrame`，之后双击顶栏可还原。
   - 同步把窗口最小尺寸从 `960×620` 放宽到 `720×460`（否则半屏宽 855 会被 `minWidth 960` 卡住，实测已确认修复：吸附后 `frame=(0,82,855,991)`，正好左半屏）。
   - 布局适配：`PillButtonStyle` 强制单行不换行；顶栏用 `ViewThatFits`，窄窗自动切紧凑模式（隐藏文件名、分隔线，缩短文件夹菜单）；底栏/胶片条在 855×496 四分之一屏下仍完整显示（见 `docs/screenshot-snap.png`）。
3. **切图不再出现「读取中」**
   - 之前 RAW 模式 `currentImage == nil`（只有 `currentFitImage=rawHalf`），`isLoading && currentImage == nil` 条件恒真，所以每切一张都弹 `读取中…` 徽章。
   - v0.8 改为只有 `isLoading && currentImage == nil && currentFitImage == nil` 才显示徽章。切图期间保留上一张画面直到新 `rawHalf` / 预览包就绪，不再在画面上盖“读取中”。
4. **顶栏双击依然无效的真正原因（已修）**
   - v0.7 monitor 用 `contentView.bounds.height - 72` 判定区域；在隐藏标题栏的窗口上，这个 macOS 版本的 `contentView` **不包含最顶部原生 title-bar 那一截**，所以你双击最上方空白（约 0–28pt）时完全没命中。
   - v0.8 改用窗口坐标：`window.convertPoint(toScreen: event.locationInWindow)`，命中 `window.frame.maxY - 84 ... maxY` 且距左缘 > 84pt（避开红黄绿灯）。这 84pt 覆盖原生 title-bar + SwiftUI 顶栏全部空白区域。
   - 新增端到端自测 `YUZE_AUTOTEST_DOUBLECLICK=1`：向 `NSApp` 事件队列真实投递双击 `NSEvent`（无需辅助功能权限），走完 local monitor → `toggleZoom()` 全链路。实测 `before=(750,83,960,990)` → `after=(0,82,1710,991)`（= visibleFrame）→ 再双击还原 `(750,83,960,990)`；`YUZE_TRACE=1` 同时打印 `TopBarMonitor doubleClick -> toggleZoom`。
   - 新增 `YUZE_AUTOTEST_SNAP=1` 程序化验证吸附几何：left=`(0,82,855,991)`、right=`(855,82,855,991)`、top=`(0,82,1710,991)`、topLeft=`(0,577,855,496)`、bottomRight=`(855,82,855,495)`、center=`nil`；实际 `snapToEdge` 后窗口为 `(0,82,855,991)`。真实鼠标拖动/双击仍需你实机确认。

### v0.7（上一轮反馈的修复，保留）

1. **RAW 模式不再闪：fit 从一开始就只显示 RAW**
   - v0.6 的问题：切一张新图先用内嵌 JPEG 占位 → 停 120ms 再换成半尺寸 RAW；快速切图时每张都经历 JPEG→RAW 替换，所以看起来“疯狂闪烁”。
   - v0.7 的流程：**RAW 精解开启（默认）时，fit 主画面直接就是半尺寸 RAW**（A1 4330×2892，C2 3514×2344）；RAW 模式下**不再**解内嵌 JPEG、不再有 JPEG 占位。状态栏直接显示 `8660 × 5784 · RAW 色彩`。
   - 3 条预取泳道在 RAW 模式下预取邻图的 `rawHalf`（顺序：下一张 → 下下 → 下三 → 上一张；RAW 模式实际用 1 条有序泳道，原因见下）。
   - 只有进入 **100% / 任意手动倍率**（Z、双击、捏合、+/−、⌘滚轮）时才在后台解 **全尺寸 RAW**；未完成时先放大显示同色的 `rawHalf` 垫底，完成后换全尺寸（同一套 RAW 显影，**不再出现 RAW→JPEG 色彩跳变**）；状态 `8660 × 5784 · RAW 精解`。
   - 关闭「RAW 精解」开关 → ARW 回到内嵌 JPEG 预览路径（双尺寸预览包，最快）；再打开 → 按新主路径重载当前图。JPG 始终走预览包。
   - RAW 参数不变：相机白平衡、sRGB、8-bit、AHD、`no_auto_bright=1`、`bright=2.1`、gamma `1/2.4, 12.92`。
   - **速度取舍（实测）**：RAW 优先切 A1（外接盘）约 260–280ms/张 ≈ 4–5 fps；A7 C II 逐张等待约 91–98ms/张 ≈ 10 fps（长按模拟两项分别约 4.5 / 5.5 fps）。主要成本是每张必须从外接盘读完整 ARW 传感器数据。RAW 关掉时仍是预览路径（此前 A1 ≈11 fps、C2 ≈16 fps）。要最快连播请关「RAW 精解」，要原色默认开着。
2. **放大后触控板平移方向改正**
   - 水平符号改回 `center.x += scrollingDeltaX / pointsPerPixel`（与纵向 `center.y += scrollingDeltaY / pointsPerPixel` 一致）。
   - 自然滚动 ON（`com.apple.swipescrolldirection=1`）：手指右移 → 照片右移；手指上滑 → 照片上移。适应窗口时双指上下仍是切图（一次手势一张），捏合/⌘滚轮以指针为中心缩放。
   - 触控板真实事件无法从脚本注入，**方向需你实机确认**。
3. **顶栏双击改 AppKit local event monitor（不再依赖 SwiftUI 手势）**
   - 新增 `Sources/YuZe/TopBarMonitor.swift`：AppDelegate 启动时 `NSEvent.addLocalMonitorForEvents([.leftMouseDown, .leftMouseDragged, .leftMouseUp])`，在事件进入 SwiftUI 前检查顶栏区域（x > 84 避开红黄绿灯；距顶 ≤ 72pt）。
     * `clickCount == 2` → `WindowChrome.toggleZoom()`（铺满 `screen.visibleFrame` / 再双击恢复），事件吞掉；
     * 单击放行（按钮/菜单照常响应）；按下后拖动超过 4pt → 用全局鼠标位移移动窗口，拖动期间吞掉事件。
   - 顶栏背景恢复为纯 `.background(bar)`，不再挂 SwiftUI `.onTapGesture` / `DragGesture`。
   - 已程序化验证 `toggleZoom()`：`1280×800 @(195,160)` → 铺满 `1710×991 @(0,82)`（= visibleFrame）→ 还原 `1280×800 @(195,160)`；启动日志确认 `TopBarMonitor installed`。**真实双击/拖动需你实机确认。**
4. **顺带修掉 v0.6 偶发崩溃（重要）**
   - 本机 Homebrew LibRaw 带 OpenMP，**多个 LibRaw 实例并发解码会段错误**（系统崩溃报告：`libomp __kmpc_critical_with_hint` / `LibRaw::copy_bayer` / `decodeRawFull`）。v0.6 的 3 泳道 RAW 预取触发了它。
   - 修复：`birdcull_raw.c` 用一把 `pthread_mutex` 串行化所有 LibRaw 入口（`cb_extract_preview` / `cb_decode_raw`）；RAW 预取改为 1 条有序泳道。ImageIO JPEG 解码与 ImageIO 缩略图仍并行。
   - 自测退出原来 `exit(0)` 时 libomp 析构也会崩：自测改用 `_exit`；正常退出走 AppDelegate `applicationShouldTerminate` → `prepareToQuit()` 取消任务后 `_exit(0)`。已清除旧的系统崩溃恢复提示记录；修复后多轮 RAW 连播/放大测试无新崩溃报告。

### 更早版本保留的能力

- **v0.6**：RAW 开关默认开启；1280×800 默认窗；`Z`/`+`/`-` 等快捷键；触控板适应窗口滑动切图。
- **v0.5 打星**：`1`–`5` 设 1–5 星、`0` 清除；底部 5 颗可点星；胶片条 `★ N`；写 Adobe 兼容 `<文件名>.xmp` 边车（不改原图）；读已有 `xmp:Rating`（element/attribute），已有 XMP 只改 Rating，其它字段保留。
- **v0.5 左侧目录树**：/Volumes 盘从卷根（如 <external>）列出所有文件夹，点文件夹直接看；三角展开子目录（懒加载）；当前高亮并自动滚动；顶栏按钮显示/隐藏；空文件夹也能换目录。顶栏文件夹名菜单（上级/子文件夹/最近 8 个/Finder）与最近文件夹继续保留。
- **v0.5 窗口**：红叉 = 退出 App；Dock 重新单击 = 自动回到最近文件夹；关闭/隐藏后无残留“点不开”的 Dock 图标。
- **v0.4 Logo**：深墨蓝→青绿 superellipse 方底、金色羽毛 + 冰蓝对焦框 + 右上小星；`docs/logo.png`、`Resources/AppIcon.icns`（16–1024）；空状态页显示；脚本 `scripts/make_icon.py`。
- **v0.3 流畅切图**：三泳道并行预取（下 1/2/3 + 上 1）、latest-wins、同 URL in-flight 去重、LRU 缓存（预览包用物理内存/10，最多 6 包）；双尺寸预览包（full 全尺寸 JPEG + fit ≈3072px）；Core Animation 图层 GPU 合成；切图不清屏不闪“读取中”；长按按帧推进连播（重复按键只排队 1 帧、每帧至少 1/30 秒、等当前帧显示完）；停止后不跳到末尾。
- 触控板捏合连续缩放；`Z` 适应↔100%；双击画面以点击点进 100%；`+`/`-` 缩放；⌘O/拖入/文件夹按钮打开目录；胶片条点击跳图。

### 快捷键（v0.27）

| 操作 | 键 / 手势 |
|---|---|
| 上一张 / 下一张 | `←` / `→`、`↑` / `↓`；适应窗口时鼠标滚轮/触控板双指上下（一次手势一张）。**fit 下点按/长按都先显示内嵌预览（立即），停稳 260ms 后当前张自动升级 RAW；100% 手动倍率直接走 RAW** |
| 设置 1–5 星 / 清除评分 | `1`–`5` / `0`；点底部星；点当前星清除 |
| 缩小 / 放大 | `-` / `+`（或 `=`）、工具栏 `− / +`、双指捏合 |
| 以指针为中心缩放 | `⌘` + 滚轮 |
| 适应 ↔ 100% | `Z`、双击画面、工具栏「适应 / 100%」 |
| 平移（手动倍率时） | 拖拽画面 / 双指滑动 / 鼠标滚轮（照片跟手） |
| 打开文件夹 | `⌘O`、工具栏「文件夹」、拖入文件夹 |
| 目录树选择 / 展开 | 点左侧文件夹名 / 点三角；顶栏按钮隐藏侧栏 |
| 上级文件夹 | 顶栏 `↑` 或目录菜单 |
| 胶片条跳转 | 点击缩略图 |
| RAW 渲染 | GPU RAW 常态默认（顶栏不再有开关；`YUZE_RAW=0` 可测相机 JPEG fallback）；100% 自动全尺寸 GPU RAW |
| EXIF 信息卡 | 默认显示在图像左上角（Lightroom 风格 label/value 网格）；底栏 `EXIF` 按钮切换显示/隐藏 |
| 窗口铺满 / 还原 | **双击顶栏空白处**（红黄绿灯右侧，包括最上方原生 title-bar 区域） |
| 窗口贴边排布 | 按住顶栏拖动：松手时靠**左/右边缘=半屏**、靠**顶边=铺满**、靠**四角=1/4 屏** |
| 移动窗口 | 按住顶栏空白处拖动（松手未贴边则停在当前位置） |
| 关闭窗口 | 红叉 = 退出 App；Dock 再单击回最近文件夹 |

### 性能口径（M5 MacBook Air 16GB / macOS 27.2.1 / 外接 <external> 盘）

- fit 单步/点按（v0.12 预览优先，观鸟 A1）：首步约 83–97ms（冷），之后 **8–48ms/张**（状态 `预览`/`缓存命中`）；停稳 260ms 后当前张升级 RAW（约 0.4–0.5s 内状态 `RAW 色彩`）。
- fit 长按（v0.12）：`2026.12.6观鸟/1` A1 **28.7–30.2 fps**、观鸟 A1 30.6 fps、晚霞 C2 29.7 fps。
- 放大长按（v0.12 zoomPreview）：A1 `观鸟/1` **26.3–29.4 fps**（v0.11 9.8），晚霞 C2 **25.4–28.0 fps**（v0.11 16.3）；停稳后全尺寸 RAW 替换，状态 `RAW 精解`（`holdSettled raw=true`）。单步放大先 2560px 预览（~30–54ms），停稳升级全尺寸 RAW。
- EXIF：后台读取；首次冷 ARW ~134ms，之后 ~2ms；EXIF 浮层默认显示，底栏 EXIF 按钮可切换。

### 已知限制 / 下一步

- **未做**：按星级过滤、色标/拒绝、废纸篓删除+撤回、**复制/移动到目标文件夹**（带 XMP，给 DxO PureRAW → Lightroom）、双图对比、EXIF 面板、连拍分组、设置面板、正式签名/公证、通用二进制。
- RAW 色彩为 LibRaw 标准显影（相机白平衡+sRGB+固定曝光基线），不是索尼机内风格；与机内 JPEG 有差异是正常的。若要调色后成片仍应进 DxO/LR。
- 长按连播现已 ≈28–30 fps（接近 30fps 上限）；快切时看的是内嵌 JPEG 的 2048px 预览，停稳后一次性换 RAW（约 0.4–0.5s）。若要求“始终 RAW 且 30fps”，仍需换非 OpenMP LibRaw 并做多路并行 RAW 解码。
- 触控板真实方向/速度、顶栏双击/拖动是否顺手，无自动化真实输入权限，需要你实机确认后反馈。
- 打星要求目录可写（写 `<basename>.xmp`）；写失败只在终端日志提示，暂无弹窗。
- JPG 打星同样写同名 XMP 边车（不写内嵌元数据）；不修改 ARW/JPG。
- 首次访问外接盘弹一次系统隐私授权，点允许即可。
- 当前 ad-hoc 签名、arm64 only，依赖 Homebrew `libraw 0.22.3`（带 libomp，rpath `/opt/homebrew/lib`）。

### 开发自测入口

- `YUZE_FOLDER=<dir> YUZE_AUTOTEST=10 [YUZE_AUTOTEST_PAUSE=ms] [YUZE_RAW=1|0]`：逐张等待计时
- `YUZE_AUTOTEST=0 YUZE_AUTOTEST_HOLD=2000 [YUZE_RAW=1]`：模拟长按连播 fps
- `YUZE_AUTOTEST_HOLD_WAIT=1`：长按测试结束后再等 0.9s，打印 `holdSettled status=... raw=...`（验证停下后当前张已升级 RAW）
- `YUZE_AUTOTEST_RATE=4`：首图打 4 星并写 XMP
- `YUZE_RAW=1|0`：强制 RAW 精解开/关（普通启动默认开；AUTOTEST 默认关，除非显式指定）
- `YUZE_AUTOTEST_WINDOW=1`：验证顶栏双击铺满/还原的窗口 frame
- `YUZE_AUTOTEST_DOUBLECLICK=1`：向 `NSApp` 投递合成双击事件，端到端验证 `TopBarMonitor` → `toggleZoom`；`YUZE_AUTOTEST_SNAP=1`：打印贴边吸附目标并实际吸附一次左半屏后还原
- `YUZE_ZOOM_START=actual`：首图后切 100%；`YUZE_AUTOTEST_ZOOM=1`：验证缩放倍率
- `YUZE_EMPTY=1` 跳过自动打开最近文件夹；`YUZE_AUTO_CLOSE=1` 验证关窗退出
- `YUZE_NO_FILM=1` 隐藏胶片条；`YUZE_TRACE=1` 跟踪预取/解码耗时（并打印 `TopBarMonitor installed`）
- `YUZE_LANES=1..4`：调试预取泳道数（RAW 模式默认 1，预览默认 3）

## 环境要求

- Apple Silicon Mac（本机 arm64 构建）；macOS 14+（本机 27.2.1）
- Xcode / Swift 6.4.2
- Homebrew `libraw 0.22.3`：`brew install libraw`（回滚：`brew uninstall libraw`）

## 构建 / 运行

```bash
cd 02_编程/mac-bird-cull
./scripts/build_app.sh          # swift build -c release + 组装 build/YuZe.app + ad-hoc 签名
open build/YuZe.app             # 无参数自动回到最近文件夹；⌘O 选新文件夹
open build/YuZe.app --args "/Volumes/<external>/2026.11.29观鸟"
```

## 目录

```
02_编程/mac-bird-cull/
├── Package.swift
├── README.md / NOTES.md
├── Resources/Info.plist                 # v0.27.0 (31)，CFBundleIconFile=AppIcon
│   ├── AppIcon.icns / AppIcon-1024.png / AppIcon.iconset/
├── Sources/
│   ├── CLibRaw/                         # C 桥接：cb_extract_preview() / cb_decode_raw()；pthread_mutex 串行化 LibRaw
│   └── YuZe/
│       ├── YuZeApp.swift                # @main + AppDelegate（monitor 安装/关窗退出/reopen/安全退出）
│       ├── TopBarMonitor.swift          # AppKit local event monitor：顶栏双击铺满、拖动窗口、松手贴边吸附
│       ├── AppState.swift               # 目录树/预取/按帧连播/评分/RAW 主路径/100% 全尺寸 RAW
│       ├── DecodeService.swift          # fit-only 2048px 快预览 LRU、预览双尺寸包、rawHalf LRU、RAW 全/半尺寸解码
│       ├── ThumbnailService.swift       # 胶片条缩略图（ImageIO）
│       ├── XMPRating.swift              # Adobe 兼容 XMP 边车读写
│       ├── EXIFService.swift            # EXIF 读取（ImageIO 元数据，actor 缓存）
│       ├── GPURawRenderer.swift         # Metal Bayer 去马赛克 + WB/矩阵/曝光/gamma（GPU RAW）
│       ├── PhotoCanvasView.swift        # CALayer 显示、pixelSize 几何、缩放/平移、触控板/滚轮/键盘
│       └── ContentView.swift            # 顶栏（ViewThatFits 紧凑布局）/目录树/胶片条/星级/空状态/WindowChrome（toggleZoom+snapTarget/snapToEdge）
├── scripts/build_app.sh · make_icon.py
├── docs/logo.png · screenshot-fit.png · screenshot-100.png · screenshot-snap.png · screenshot-tree.png · screenshot-empty.png · screenshot-raw.png
├── build/YuZe.app
├── bench/                               # 解码基准（LibRaw/ImageIO + 影调对比）
└── _backup/v0.6/ · v0.7/ · v0.8/ · v0.9/ · v0.10/ · v0.11/ · v0.12/ · v0.13/ · v0.14/ · v0.15/ · v0.16/   # 旧版 README/NOTES/截图备份
```

## 下一步（按优先级）

1. **选片闭环**：按星级过滤（未标记/≥N 星）、色标/拒绝、删除到废纸篓 + 撤回。
2. **交付闭环**：把留用照片（连同 XMP）复制/移动到目标文件夹给 DxO PureRAW → Lightroom。
3. 打磨：RAW 与机内 JPEG 色彩对齐、双图对比、EXIF、连拍分组、设置面板。
