import SwiftUI

enum AppTheme {
    static let canvas = Color.black
    static let surface = Color(red: 18 / 255, green: 18 / 255, blue: 18 / 255)
    static let elevated = Color(red: 30 / 255, green: 30 / 255, blue: 30 / 255)
    static let separator = Color.white.opacity(0.14)
    static let focus = Color.cyan
}

struct SheetTitle: View {
    let systemImage: String
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(.cyan)
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .monospaced))
        }
    }
}
