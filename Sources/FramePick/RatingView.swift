import SwiftUI

/// Unified rating language: SF Symbol stars (no emoji glyphs), rating-amber only.
/// compact = one star + monospaced number, always visible for burst culling.
/// footer = the five-star inspect/edit row.
struct RatingView: View {
    enum Variant { case compact, footer }
    let rating: Int
    var variant: Variant = .compact
    var onSet: ((Int) -> Void)?
    var starSize: CGFloat = 12
    var hitSize: CGSize = CGSize(width: 17, height: 20)

    var body: some View {
        switch variant {
        case .compact:
            if rating > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(AppTheme.Colors.rating)
                    Text("\(rating)")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(AppTheme.Colors.rating)
                        .monospacedDigit()
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(AppTheme.Colors.canvas.opacity(0.72)))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(rating) 星")
            }
        case .footer:
            HStack(spacing: 1) {
                ForEach(1...5, id: \.self) { i in
                    if let onSet = onSet {
                        Button(action: { onSet(i == rating ? 0 : i) }) {
                            starImage(i)
                                .frame(width: hitSize.width, height: hitSize.height)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(i == rating ? "清除评分" : "设为 \(i) 星")
                    } else {
                        starImage(i).frame(width: hitSize.width, height: hitSize.height)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(rating) 星")
        }
    }

    private func starImage(_ i: Int) -> some View {
        Image(systemName: i <= rating ? "star.fill" : "star")
            .font(.system(size: starSize, weight: .semibold))
            .foregroundStyle(i <= rating ? AppTheme.Colors.rating : AppTheme.Colors.ratingEmpty)
    }
}
