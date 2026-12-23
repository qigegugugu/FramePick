import Foundation

enum AppLanguage: String { case zhHans = "zh-Hans", en }
/// P2-2b minimal localization resource (equivalent to a small string catalog).
/// Only the first-batch key paths are translated; untranslated long-tail strings
/// deliberately remain Chinese (documented as 中文原文).
enum L10n {
    static var language: AppLanguage {
        if let v = ProcessInfo.processInfo.environment["FRAMEPICK_LANGUAGE"] {
            return v.lowercased().hasPrefix("en") ? .en : .zhHans
        }
        let code = Locale.preferredLanguages.first ?? "zh-Hans"
        return code.lowercased().hasPrefix("zh") ? .zhHans : .en
    }

    static func t(_ key: String) -> String { t(key, language: language) }

    static func t(_ key: String, language: AppLanguage) -> String {
        guard language == .en else { return key }
        return en[key] ?? key
    }

    private static let en: [String: String] = [
        "照片": "Photo",
        "配置": "Settings",
        "发送到 DxO PureRAW": "Send to DxO PureRAW",
        "打开文件夹…": "Open Folder…",
        "撤销上一步文件操作": "Undo Last File Operation",
        "全选照片": "Select All Photos",
        "连拍分组审阅…": "Burst Group Review…",
        "当前照片 · 原文件": "Current Photo · Original",
        "当前照片 · 副本（原片不动）": "Current Photo · Copy (Original Untouched)",
        "所有保留（Pick）· 原文件": "All Picked · Originals",
        "所有保留（Pick）· 副本（原片不动）": "All Picked · Copies (Originals Untouched)",
        "在 Finder 中显示 DxO PureRAW 副本目录": "Reveal DxO PureRAW Copy Folder in Finder",
        "在 Finder 中显示配置目录": "Reveal Settings Folder in Finder",
        "键盘快捷键…": "Keyboard Shortcuts…",
        "检查更新…": "Check for Updates…",
        "恢复默认界面与设置…": "Restore Default Interface & Settings…",
        "导出配置…": "Export Settings…",
        "导入配置…": "Import Settings…",
        "清空磁盘缩略图缓存": "Clear Disk Thumbnail Cache",
        "键盘快捷键": "Keyboard Shortcuts",
        "关闭": "Close",
        "取消": "Cancel",
        "恢复默认": "Restore Defaults",
        "正在读取文件夹…": "Reading folder…",
        "正在读取…": "Loading…",
        "正在生成 full": "Generating full…",
        "文件管理": "File Manager",
        "上一张": "Previous",
        "下一张": "Next",
        "对比": "Compare",
        "适应": "Fit",
        "直方图": "Histogram",
        "对焦点": "Focus Point",
        "传输": "Transfer",
        "显示 / 隐藏左侧目录树": "Show / Hide Folder Tree",
        "显示 / 隐藏底部照片栏（胶片条）": "Show / Hide Filmstrip",
        "文件夹": "Folder",
        "上级文件夹": "Parent Folder",
        "浏览与缩放": "Browse & Zoom",
        "选片标记（写入 XMP sidecar）": "Photo Marks (XMP sidecar)",
        "显示调整（仅显示，不写 RAW）": "Display Adjustments (display only, RAW untouched)",
        "鼠标与面板": "Mouse & Panels",
        "上一张 / 下一张": "Previous / Next photo",
        "下一张 / 上一张": "Next / Previous photo",
        "适应窗口 ↔ 100%": "Fit ↔ 100%",
        "放大 / 缩小（仅画面获得焦点时；⌘+ / ⌘− 留给系统）": "Zoom in / out (image focused; ⌘+ / ⌘− reserved for system)",
        "缩放；放大后拖动画布平移": "Zoom; drag to pan when zoomed",
        "退出对比模式": "Exit Compare",
        "打开应用内文件夹选择器": "Open in-app folder picker",
        "全选当前胶片条（遵循筛选）": "Select all photos in filmstrip (filter-aware)",
        "打 0–5 星；0 清除": "Rate 0–5 stars; 0 clears",
        "保留 / 拒绝 / 清除旗标": "Pick / Reject / Clear flag",
        "红 / 黄 / 绿 / 蓝 / 紫颜色标签（再按同色取消）": "Red / Yellow / Green / Blue / Purple label (press again to clear)",
        "撤销最近一次移动 / 重命名 / 移入废纸篓": "Undo last move / rename / trash",
        "曝光 EV −0.33 / +0.33": "Exposure EV −0.33 / +0.33",
        "对比度 −1 / +1 档": "Contrast −1 / +1 step",
        "切换 USM 锐化": "Toggle USM sharpening",
        "显示 / 隐藏 EXIF 信息卡片": "Show / hide EXIF card",
        "显示 / 隐藏 RGB 直方图": "Show / hide RGB histogram",
        "显示 / 隐藏相机对焦点": "Show / hide camera AF point",
        "显示 / 隐藏左侧目录栏": "Show / hide folder sidebar",
        "显示 / 隐藏底部胶片条": "Show / hide filmstrip",
        "进入 / 退出对比模式": "Enter / exit Compare",
        "右键缩略图": "Right-click thumbnail",
        "发送到 DxO PureRAW / 复制到… / 移动到… / 在 Finder 中显示": "Send to DxO PureRAW / Copy to… / Move to… / Reveal in Finder",
        "打开本快捷键说明": "Open this shortcut reference",
        "配置菜单": "Settings menu",
        "高质量优先、放大切图跟随对焦点、启用连拍分组、检查更新、恢复默认界面与设置…": "Quality-first, follow AF when zoomed, burst grouping, check updates, restore defaults…",
        "确认连拍打组标记？": "Mark this burst group?",
        "恢复默认界面与设置？": "Restore default interface and settings?",
        "正在复制/移动照片，仍要退出？": "Photos are being copied/moved. Quit anyway?",
        "退出前收尾未完成": "Cleanup before quit did not finish",
        "打开下载页面": "Open Download Page",
        "稍后": "Later",
        "返回应用": "Back to App",
        "仍然退出": "Quit Anyway",
        "继续等待": "Keep Waiting",
        "取消传输并退出": "Cancel Transfer and Quit",
        "移动": "Move",
        "标为拒绝": "Mark as Rejected",
        "屏幕锐化（USM）开关；只在显示层生效": "Screen sharpening (USM); display only",
        "对焦峰值：关 → 高对比边缘（绿 E）→ 细微细节（红 D）→ 两者": "Focus peaking: Off → High-contrast edges (E) → Fine detail (D) → Both",
        "高光溢出提示：显示为红色": "Highlight clipping indicator: shown in red",
        "暗部溢出提示：显示为蓝色": "Shadow clipping indicator: shown in blue",
        "显示 / 隐藏 EXIF 信息": "Show / hide EXIF information",
        "显示 / 隐藏 RGB 直方图。数据来源：RAW 分析视图": "Show / hide RGB histogram. Source: RAW analysis view",
    ]
}
