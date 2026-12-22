import SwiftUI

/// P2 application toast: fixed top safe area (caller supplies the safe-area container),
/// max width 480, raised card + hairline + light shadow. Error gets a close button;
/// success/info countdowns are handled by AppState (3.2s / error 6s).
struct FrameToast: View {
    enum Kind { case info, success, error }
    let message: String
    var kind: Kind = .info
    var onClose: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(accent)
            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(AppTheme.Colors.textPrimary.opacity(0.95))
                .lineLimit(2)
                .truncationMode(.middle)
                .help(message)
            Spacer(minLength: 4)
            if kind == .error, let onClose = onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(FrameButtonStyle(kind: .icon))
                .help("关闭提示")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous).fill(AppTheme.Colors.raised.opacity(0.98)))
        .overlay(RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous).stroke(AppTheme.Colors.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.30), radius: 6, x: 0, y: 2)
    }

    private var icon: String {
        switch kind {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private var accent: Color {
        switch kind {
        case .info: return AppTheme.Colors.textSecondary
        case .success: return AppTheme.Colors.success
        case .error: return AppTheme.Colors.danger
        }
    }
}
