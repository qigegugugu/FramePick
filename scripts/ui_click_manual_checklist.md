# FramePick UI 人工点击回归清单（v0.38.0）

## 边界：动作级 selftest ≠ 鼠标点击测试

- `scripts/ui_regression.sh` 是**外观截图基线**（800px 参考图、平均绝对 RGB 差阈值 18），只能发现布局/主题回归。
- `scripts/ui_click_regression.sh` 通过 `YUZE_AUTOTEST_*` hooks 执行**与按钮绑定的 AppState/FileManager 动作**（marks、undo、cancel、xmpConflict、filemanager），并验证 ⌘O 对应 `requestSourceFolderPicker()` → ContentView `FolderPickerView(opening:true)` 弹出。它是**动作级 selftest，不是物理鼠标点击/拖拽或完整 XCUITest**。
- **长期方案（v0.40.0 起）**：物理 UI 点击自动化是已知限制，不是待办 TODO；采用动作级 selftest + 外观截图 + 本人工清单长期维护。AppleScript System Events 在本机被拒绝辅助访问 (`-1728`)；按约定不获取权限、不使用 CUA 绕过、不新增 XCUITest；只有未来分发/多人使用需要时再评估 XCUITest。
- CI (`scripts/ci_regression.sh`) 会运行动作级 hook 与 perf 软检查；失败/差异仅报告（非阻塞），**不应把 CI rc=0 解读为“物理 UI 点击已通过”**。

## 准备

```bash
cd mac-bird-cull
./scripts/build_app.sh
open build/FramePick.app --args "/tmp/yuze_fm"   # 或任意测试文件夹
```

测试夹具：`/tmp/yuze_fm`（子目录 + 图片）、`/tmp/yuze_fast6`（20 张 ARW 副本）；若 `/tmp/yuze_marks` 等不存在可复制 `DSC00080.ARW/DSC00087.ARW` 重建。

## 清单（约 2–3 分钟）

1. **文件管理拖拽复制/移动确认**
   - 顶栏「文件管理」→ 勾选一张照片并拖到某个文件夹行（高亮）→ 松手应出 `将 N 项放到“文件夹”`：可选 `复制到这里` / `移动到…`（再二次确认）/ `取消`。
   - 分别确认复制与移动后的列表/TOAST/侧栏树刷新；取消不改变磁盘。右键菜单复制/移动同路径也应验证。
2. **批量进度取消**
   - 勾选 ≥2 项 → `复制到…` 选目标 → 底部出现进度条 + 完成/总数 + `取消`。
   - 在复制较大文件过程中点 `取消` → 期望 toast `已取消：复制完成 N 项…`，未完成项不再复制，已完成的保留（可撤销若为移动）。
3. **Undo 按钮 / ⌘Z**
   - 重命名/移动/废纸篓一项 → 点工具条「撤销」或 `⌘Z` → 恢复原路径、提示 `已撤销…`。
   - 原路径被其他文件占用或废纸篓被清空时，应显示明确无法恢复提示，不覆盖现有文件。
4. **XMP 同步冲突确认按钮**
   - 用外部工具改某张同名 `.xmp` 的 Rating/Label/pick 后打开该文件夹 → 「照片」菜单 → `XMP 同步助手…` → 重新扫描应列出一行“应用：… XMP：…”冲突。
   - 点 `从 XMP 读回` → 应出现二次确认条 → 点 `确认从 XMP 回读` → 冲突数归零、胶片条星级/颜色更新。
   - 再制造冲突 → 点 `把应用标记写入 XMP` → 确认条 → `确认以应用为准写入` → sidecar 最终为应用值，未知字段保留、冲突数归零。
5. **⌘O / 顶栏文件夹 → 应用内选择器导航**
   - 按 `⌘O`（或点顶栏「文件夹」）→ 应弹出应用内选择器（标题 `打开文件夹`，非系统 NSOpenPanel）。
   - 点进一个子文件夹 / 左侧位置（主目录、<external>、<external> 等）→ 底部路径更新 → `打开这个文件夹` 后主窗口切换目录。
   - 动作级 selftest 已覆盖弹出与请求路径：`YUZE_AUTOTEST_PICKER_REQUEST=1` 日志 `SELFTEST pickerRequest serial=1`，截图 `/tmp/framepick-ui-click/picker-open.png`。

## 动作级自动化（可重复）

```bash
FRAMEPICK_UI_CLICK_OUT=/tmp/framepick-ui-click ./scripts/ui_click_regression.sh
FRAMEPICK_UI_OUT=/tmp/framepick-ui-regress ./scripts/ui_regression.sh
# 可选 full/zoom 计时（样片缺失跳过）：
YUZE_RAW=1 YUZE_GPU_TIMING=1 YUZE_FOLDER=/tmp/yuze_sample_fuji YUZE_AUTOTEST=0 YUZE_AUTOTEST_FULLRAW=1 ./build/FramePick.app/Contents/MacOS/FramePick
```

未覆盖（明确）：真实拖拽手势/释放、物理鼠标点击进度取消/Undo/XMP 确认按钮、选择器内真实点选/新建文件夹、VoiceOver/AX 树完整性。以上需人工或后续 XCUITest 工程。
