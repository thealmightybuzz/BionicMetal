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
