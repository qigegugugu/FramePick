import SwiftUI

/// P0 lightweight design-token layer. Only tokens are introduced here; OverlayCard,
/// FrameToast and complete button styles migrate in P1/P2. No external design system.
enum AppTheme {
    enum Colors {
        static let canvas = Color(red: 0.043, green: 0.051, blue: 0.063)       // #0B0D10
        static let app = Color(red: 0.067, green: 0.078, blue: 0.098)          // #111419
        static let raised = Color(red: 0.090, green: 0.106, blue: 0.133)       // #171B22
        static let hairline = Color(red: 0.165, green: 0.188, blue: 0.227)     // #2A303A
        static let textPrimary = Color(red: 0.906, green: 0.922, blue: 0.941)  // #E7EBF0
        static let textSecondary = Color(red: 0.604, green: 0.643, blue: 0.698) // #9AA4B2
        static let rating = Color(red: 0.898, green: 0.690, blue: 0.298)       // #E5B04C
        static let ratingEmpty = Color(red: 0.290, green: 0.322, blue: 0.376)  // #4A5260
        /// Folder glyphs only — never buttons, links or selection fills.
        static let folderIcon = Color(red: 0.498, green: 0.608, blue: 0.714)   // #7F9BB6
        static let focusRing = Color(red: 0.298, green: 0.553, blue: 1.0)      // #4C8DFF
        static let focusFrame = Color(red: 0.949, green: 0.961, blue: 0.973)   // #F2F5F8
        static let focusFrameUnder = Color(red: 0.031, green: 0.039, blue: 0.051) // #080A0D
        static let multiBorder = Color(red: 0.722, green: 0.761, blue: 0.812)  // #B8C2CF
        static let warning = Color(red: 0.816, green: 0.545, blue: 0.388)      // #D08B63
        static let danger = Color(red: 0.847, green: 0.384, blue: 0.384)       // #D86262
        static let success = Color(red: 0.247, green: 0.686, blue: 0.529)      // #3FAF87
    }

    enum Fonts {
        static let primary = Font.system(size: 13, weight: .semibold)
        static let secondary = Font.system(size: 11.5, weight: .medium)
        static let hint = Font.system(size: 10.5, weight: .regular)
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
    }

    enum Radius {
        static let chip: CGFloat = 4
        static let control: CGFloat = 6
        static let overlay: CGFloat = 8
    }

    enum Stroke {
        static let hairline: CGFloat = 1
        static let selected: CGFloat = 1.5
        static let focusRing: CGFloat = 2
    }
}
