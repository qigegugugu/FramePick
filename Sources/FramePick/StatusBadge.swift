import SwiftUI

/// Default state is not rendered at all (no green "ready" lollipop). Only exceptional
/// states are surfaced, keeping the filmstrip quiet.
struct StatusBadge: View {
    enum Kind { case loading, warning, error }
    let kind: Kind

    var body: some View {
        switch kind {
        case .loading:
            ProgressView().controlSize(.small).scaleEffect(0.55)
        case .warning, .error:
            Circle()
                .fill(kind == .warning ? AppTheme.Colors.warning : AppTheme.Colors.danger)
                .frame(width: 6, height: 6)
                .overlay(Circle().stroke(AppTheme.Colors.focusFrameUnder.opacity(0.8), lineWidth: 1))
        }
    }
}
