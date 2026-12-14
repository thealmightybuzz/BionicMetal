import Foundation

/// Technical values are displayed without locale grouping separators.
enum TechnicalFormat {
    static func port(_ value: Int) -> String {
        String(value)
    }

    static func count(_ value: Int) -> String {
        String(value)
    }
}

enum SplitGeometry {
    static let minimumFraction = 0.25
    static let maximumFraction = 0.75

    static func clamp(_ value: Double) -> Double {
        min(maximumFraction, max(minimumFraction, value))
    }

    static func fraction(starting: Double, translation: Double,
                         totalWidth: Double) -> Double {
        guard totalWidth > 0 else { return clamp(starting) }
        return clamp(starting + translation / totalWidth)
    }
}
