import SwiftUI

/// Compare-selected corner badge: dark tray + white check + neutral keyline so it
/// remains visible on white feathers / bright backgrounds. Intentionally no ring.
struct SelectionBadge: View {
    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(AppTheme.Colors.focusFrame)
            .frame(width: 16, height: 16)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(AppTheme.Colors.canvas.opacity(0.92)))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(AppTheme.Colors.multiBorder.opacity(0.8), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 2)
            .accessibilityHidden(true)
    }
}
