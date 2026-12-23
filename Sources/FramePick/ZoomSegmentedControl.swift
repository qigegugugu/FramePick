import SwiftUI

/// Topbar/compare zoom as one raised segment: − | percentage | + | 适应 | 100%.
/// Active fit/actual is neutral (never a permanent light primary). Percentage uses
/// monospaced digits. Caller keeps its existing zoom math and closures.
struct ZoomSegmentedControl: View {
    let percentText: String
    let isFit: Bool
    let isActual: Bool
    let onZoomOut: () -> Void
    let onZoomIn: () -> Void
    let onFit: () -> Void
    let onActual: () -> Void
    var compact: Bool = false
    var outHelp: String = "缩小（-）"
    var inHelp: String = "放大（+）"
    var fitHelp: String = "适应窗口（Z 切换）"
    var actualHelp: String = "100% 查看（Z / 双击 / ⌘+滚轮）"

    var body: some View {
        HStack(spacing: 0) {
            ZoomSegmentButton(help: outHelp, action: onZoomOut) { Image(systemName: "minus") }
            divider
            Text(percentText)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(AppTheme.Colors.textSecondary)
                .monospacedDigit()
                .frame(minWidth: compact ? 38 : 44, minHeight: 28)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .help("当前缩放：\(percentText)")
            divider
            ZoomSegmentButton(help: inHelp, action: onZoomIn) { Image(systemName: "plus") }
            divider
            ZoomSegmentButton(help: fitHelp, action: onFit, active: isFit) { Text("适应") }
            divider
            ZoomSegmentButton(help: actualHelp, action: onActual, active: isActual) { Text("100%") }
        }
        .background(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous).fill(AppTheme.Colors.raised))
        .overlay(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous).stroke(AppTheme.Colors.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
    }

    private var divider: some View {
        Rectangle().fill(AppTheme.Colors.hairline.opacity(0.9)).frame(width: 1, height: 16).allowsHitTesting(false)
    }
}

private struct ZoomSegmentButton<Label: View>: View {
    let help: String
    let action: () -> Void
    var active: Bool = false
    @ViewBuilder let label: () -> Label
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            label()
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? AppTheme.Colors.textPrimary : AppTheme.Colors.textSecondary)
                .frame(minWidth: 28, minHeight: 28)
                .padding(.horizontal, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(active ? AppTheme.Colors.textPrimary.opacity(0.10) : (hovered ? Color.white.opacity(0.08) : Color.clear))
        .onHover { hovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
