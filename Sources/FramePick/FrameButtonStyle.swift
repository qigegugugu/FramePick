import SwiftUI

/// One button grammar for P1: 28px tall, 6px radius, 28×28 icon hit area.
/// primary is the single strongest contextual action only; blue is reserved for
/// keyboard focus rings / current workspace markers, never ordinary buttons.
struct FrameButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, icon }
    var kind: Kind = .secondary
    var active: Bool = false
    var horizontal: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        FrameButtonBody(kind: kind, active: active, horizontal: horizontal, configuration: configuration)
    }

    private struct FrameButtonBody: View {
        let kind: Kind
        let active: Bool
        let horizontal: CGFloat
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(foreground)
                .padding(.horizontal, kind == .icon ? 0 : horizontal)
                .padding(.vertical, 0)
                .frame(width: kind == .icon ? 28 : nil, height: 28)
                .background(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous).fill(fill))
                .overlay(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous).stroke(stroke, lineWidth: active ? 1.5 : 1))
                .contentShape(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous))
                .onHover { hovered = $0 }
                .opacity(isEnabled ? 1 : 0.35)
        }

        private var foreground: Color {
            if kind == .primary { return AppTheme.Colors.app }
            if active { return AppTheme.Colors.textPrimary }
            return AppTheme.Colors.textSecondary
        }

        private var fill: Color {
            if kind == .primary {
                if configuration.isPressed { return Color(red: 200.0/255, green: 208.0/255, blue: 219.0/255) } // #C8D0DB
                if hovered { return Color(red: 238.0/255, green: 242.0/255, blue: 247.0/255) } // #EEF2F7
                return Color(red: 221.0/255, green: 227.0/255, blue: 236.0/255) // #DDE3EC
            }
            if active { return AppTheme.Colors.raised }
            if configuration.isPressed { return Color.white.opacity(0.12) }
            if hovered { return Color.white.opacity(0.08) }
            return kind == .icon ? .clear : Color.white.opacity(0.035)
        }

        private var stroke: Color {
            if kind == .primary { return .clear }
            if active { return AppTheme.Colors.multiBorder.opacity(0.62) }
            return AppTheme.Colors.hairline.opacity(0.72)
        }
    }
}
