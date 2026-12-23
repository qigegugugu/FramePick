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
    ]
}
