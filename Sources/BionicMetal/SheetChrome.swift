import SwiftUI

/// Default scheme: amber phosphor on a very dark, almost-black grey.
enum AppTheme {
    static let canvas = Color(red: 11 / 255, green: 11 / 255, blue: 10 / 255)
    static let surface = Color(red: 16 / 255, green: 15 / 255, blue: 13 / 255)
    static let elevated = Color(red: 27 / 255, green: 25 / 255, blue: 21 / 255)
    static let separator = Color(red: 1.0, green: 0.69, blue: 0.0).opacity(0.18)
    static let accent = Color(red: 1.0, green: 0.69, blue: 0.0)          // #FFB000
    static let focus = accent
    /// Selection is shown by highlight, not by marker characters.
    static let selection = Color(red: 1.0, green: 0.69, blue: 0.0).opacity(0.22)

    /// Text tones with a contrast floor: informational text never drops below
    /// ~0.62 white, which keeps amber-on-near-black legible (the old 0.45
    /// values failed comfortably-contrast checks).
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.78)
    static let textTertiary = Color.white.opacity(0.62)

    /// One type scale for the whole chrome. Monospaced, sized for a compact
    /// desktop UI: micro is metadata, label is controls, body is reading,
    /// heading is section titles.
    enum Text {
        static let micro = Font.system(size: 10, weight: .regular,
                                       design: .monospaced)
        static let label = Font.system(size: 11, weight: .regular,
                                       design: .monospaced)
        static let labelStrong = Font.system(size: 11, weight: .semibold,
                                             design: .monospaced)
        static let body = Font.system(size: 12, weight: .regular,
                                      design: .monospaced)
        static let heading = Font.system(size: 13, weight: .semibold,
                                         design: .monospaced)
        static let title = Font.system(size: 16, weight: .bold)
    }

    /// Minimum hit target for icon-only controls (Apple guidance is 44 pt for
    /// touch; 28 pt is the practical macOS pointer floor and keeps toolbars
    /// compact).
    static let hitTarget: CGFloat = 28
}

struct SheetTitle: View {
    let systemImage: String
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(AppTheme.accent)
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .monospaced))
        }
    }
}
