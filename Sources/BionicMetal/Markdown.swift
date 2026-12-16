import AppKit
import CoreText

/// Colour palettes for rendered text. Colour only - no scanlines/effects.
struct MarkdownTheme {
    var body: NSColor
    var dim: NSColor
    var code: NSColor
    var accent: NSColor

    static let highContrast = MarkdownTheme(
        body: .white,
        dim: NSColor(calibratedWhite: 0.85, alpha: 1.0),
        code: NSColor(calibratedRed: 0.55, green: 0.95, blue: 1.0, alpha: 1.0),
        accent: NSColor(calibratedRed: 0.30, green: 0.95, blue: 1.0, alpha: 1.0))

    /// Amber phosphor - conversation panel.
    static let amberCRT = MarkdownTheme(
        body: NSColor(calibratedRed: 1.00, green: 0.69, blue: 0.00, alpha: 1.0),
        dim: NSColor(calibratedRed: 0.72, green: 0.45, blue: 0.00, alpha: 1.0),
        code: NSColor(calibratedRed: 1.00, green: 0.85, blue: 0.38, alpha: 1.0),
        accent: NSColor(calibratedRed: 1.00, green: 0.55, blue: 0.10, alpha: 1.0))

    /// Green phosphor - thinking / tool panel.
    static let greenCRT = MarkdownTheme(
        body: NSColor(calibratedRed: 0.22, green: 1.00, blue: 0.40, alpha: 1.0),
        dim: NSColor(calibratedRed: 0.13, green: 0.62, blue: 0.26, alpha: 1.0),
        code: NSColor(calibratedRed: 0.62, green: 1.00, blue: 0.70, alpha: 1.0),
        accent: NSColor(calibratedRed: 0.00, green: 1.00, blue: 0.58, alpha: 1.0))
}

/// Minimal hand-rolled Markdown -> NSAttributedString (no dependencies).
/// Block support only: # headings (1-3), bullet lists, fenced code blocks,
/// quotes and paragraphs. Inline markup is intentionally NOT interpreted -
/// `**bold**` renders literally. Base typeface is Atkinson Hyperlegible Mono.
enum MarkdownRenderer {
    static let bodyColor = MarkdownTheme.highContrast.body
    static let dimColor = MarkdownTheme.highContrast.dim
    static let codeColor = MarkdownTheme.highContrast.code
    static let accentColor = MarkdownTheme.highContrast.accent

    /// Default typeface + size for chat content and Markdown documents.
    static let familyName = "Atkinson Hyperlegible Mono"
    static let baseSize: CGFloat = 16

    /// Atkinson Hyperlegible Mono with a graceful fallback to the system
    /// monospaced face.
    static func mono(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        // The installed family is variable-weight and name lookup lands on its
        // thinnest instance, so pick the 'wght' axis explicitly through
        // CoreText (NSFontDescriptor.variation is ignored for this family).
        let wght: CGFloat = weight == .semibold ? 600
            : (weight == .bold || weight == .heavy || weight == .black ? 700 : 400)
        let axis = NSNumber(value: 0x7767_6874)          // 'wght'
        let base = CTFontDescriptorCreateWithNameAndSize(familyName as CFString, size)
        let varied = CTFontDescriptorCreateCopyWithVariation(base, axis, wght)
        return NSFont(descriptor: varied as NSFontDescriptor, size: size)
            ?? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }

    static func bold(_ font: NSFont) -> NSFont {
        mono(font.pointSize, weight: .bold)
    }

    static func italic(_ font: NSFont) -> NSFont {
        NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
    }

    static func attributed(from markdown: String, baseSize: CGFloat = baseSize,
                           theme: MarkdownTheme = .highContrast,
                           indent: CGFloat = 0) -> NSAttributedString {
        let out = NSMutableAttributedString()
        var inCode = false

        for raw in markdown.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                inCode.toggle()
                continue
            }
            if inCode {
                out.append(attributedLine(raw, font: mono(max(11, baseSize - 2)),
                                          color: theme.code, indent: 14 + indent,
                                          spacing: 1))
                continue
            }
            if trimmed.isEmpty {
                out.append(NSAttributedString(string: "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: baseSize * 0.45)]))
                continue
            }
            if trimmed.hasPrefix("### ") {
                out.append(heading(String(trimmed.dropFirst(4)), size: baseSize + 2,
                                   weight: .semibold, theme: theme, indent: indent))
            } else if trimmed.hasPrefix("## ") {
                out.append(heading(String(trimmed.dropFirst(3)), size: baseSize + 5,
                                   weight: .bold, theme: theme, indent: indent))
            } else if trimmed.hasPrefix("# ") {
                out.append(heading(String(trimmed.dropFirst(2)), size: baseSize + 9,
                                   weight: .bold, theme: theme, indent: indent))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                out.append(attributedLine("-  " + trimmed.dropFirst(2),
                                          font: mono(baseSize), color: theme.body,
                                          indent: 16 + indent, spacing: 3))
            } else if trimmed.hasPrefix("> ") {
                out.append(attributedLine(String(trimmed.dropFirst(2)),
                                          font: italic(mono(baseSize)), color: theme.dim,
                                          indent: 16 + indent, spacing: 3))
            } else {
                out.append(attributedLine(trimmed, font: mono(baseSize),
                                          color: theme.body, indent: indent, spacing: 3))
            }
        }
        return out
    }

    private static func heading(_ text: String, size: CGFloat,
                                weight: NSFont.Weight,
                                theme: MarkdownTheme,
                                indent: CGFloat = 0) -> NSAttributedString {
        attributedLine(text, font: mono(size, weight: weight),
                       color: theme.body, indent: indent, spacing: 8)
    }

    private static func attributedLine(_ text: String, font: NSFont, color: NSColor,
                                       indent: CGFloat, spacing: CGFloat) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .left          // responses are always left-justified
        // 1.45x line box: 20 pt text on black needs air between rows for
        // comfortable scanning while streaming.
        style.minimumLineHeight = font.pointSize * 1.45
        style.maximumLineHeight = font.pointSize * 1.45
        style.lineSpacing = spacing
        style.firstLineHeadIndent = indent
        style.headIndent = indent
        let line = NSMutableAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: style,
        ])
        line.append(NSAttributedString(string: "\n", attributes: [
            .font: font, .paragraphStyle: style,
        ]))
        return line
    }
}
