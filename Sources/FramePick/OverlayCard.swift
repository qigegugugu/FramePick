import SwiftUI

/// Shared floating-card surface: raised, 1px hairline, 6px radius, 12px padding,
/// restrained shadow. No gradient/glass. Used by EXIF/histogram and review overlays.
extension View {
    func overlayCard(padding: CGFloat = 12, showShadow: Bool = true) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                    .fill(AppTheme.Colors.raised.opacity(0.94))
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.Radius.control, style: .continuous)
                    .stroke(AppTheme.Colors.hairline, lineWidth: 1)
            )
            .shadow(color: .black.opacity(showShadow ? 0.30 : 0), radius: showShadow ? 6 : 0, x: 0, y: 2)
    }
}
