import SwiftUI

/// In-app keyboard shortcut reference (Help → 键盘快捷键… / ⌘/).
struct ShortcutsView: View {
    let onClose: () -> Void
    private let groups: [(String, [(String, String)])] = [
        ("浏览与缩放", [
            ("← / → / ↑ / ↓", "上一张 / 下一张"),
            ("Space / Shift+Space", "下一张 / 上一张"),
            ("Z 或双击画面", "适应窗口 ↔ 100%"),
            ("+ / −", "放大 / 缩小（仅画面获得焦点时；⌘+ / ⌘− 留给系统）"),
            ("滚轮 / 双指捏合", "缩放；放大后拖动画布平移"),
            ("Esc", "退出对比模式"),
            ("⌘O", "打开应用内文件夹选择器"),
            ("⌘A", "全选当前胶片条（遵循筛选）"),
        ]),
        ("选片标记（写入 XMP sidecar）", [
            ("0 – 5", "打 0–5 星；0 清除"),
            ("P / X / U", "保留 / 拒绝 / 清除旗标"),
            ("R / Y / G / B / V", "红 / 黄 / 绿 / 蓝 / 紫颜色标签（再按同色取消）"),
            ("⌘Z", "撤销最近一次移动 / 重命名 / 移入废纸篓"),
        ]),
        ("显示调整（仅显示，不写 RAW）", [
            ("[ / ]", "曝光 EV −0.33 / +0.33"),
            (", / .", "对比度 −1 / +1 档"),
            ("M", "切换 USM 锐化"),
            ("I", "显示 / 隐藏 EXIF 信息卡片"),
            ("H", "显示 / 隐藏 RGB 直方图"),
            ("F", "显示 / 隐藏相机对焦点"),
            ("L", "显示 / 隐藏左侧目录栏"),
            ("T", "显示 / 隐藏底部胶片条"),
            ("C", "进入 / 退出对比模式"),
        ]),
        ("鼠标与面板", [
            ("右键缩略图", "发送到 DxO PureRAW / 复制到… / 移动到… / 在 Finder 中显示"),
            ("⌘/", "打开本快捷键说明"),
            ("配置菜单", "高质量优先、放大切图跟随对焦点、启用连拍分组、检查更新、恢复默认界面与设置…"),
        ]),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "keyboard").font(.system(size: 18)).foregroundStyle(Color.accentColor)
                Text("键盘快捷键").font(.system(size: 16, weight: .semibold))
                Spacer()
                Button("关闭", action: onClose).keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 16).padding(.vertical, 12)
            Divider().overlay(Color.white.opacity(0.08))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("普通按键需要画布获得焦点；打开对话框、文件夹选择器、文件管理输入框或正在输入文字时不生效。").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    ForEach(groups, id: \.0) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.0).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.32))
                            ForEach(Array(group.1.enumerated()), id: \.offset) { _, row in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text(row.0).font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.9)).frame(width: 170, alignment: .leading)
                                    Text(row.1).font(.system(size: 12)).foregroundStyle(.white.opacity(0.68))
                                    Spacer(minLength: 0)
                                }.padding(.vertical, 3)
                            }
                        }.padding(12)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.08)))
                    }
                }.padding(16)
            }
        }
        .frame(width: 720, height: 640)
        .background(Color(red: 0.055, green: 0.062, blue: 0.082))
        .preferredColorScheme(.dark)
    }
}
