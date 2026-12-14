import AppKit

/// Minimal hand-rolled Markdown → NSAttributedString (no dependencies).
/// Supports: # headings (1-3), bullet lists (- / *), fenced code blocks, quotes,
/// plain paragraphs. Inline emphasis is intentionally out of scope.
enum MarkdownRenderer {
    // High-contrast palette on solid black.
    static let bodyColor = NSColor.white
    static let dimColor = NSColor(calibratedWhite: 0.85, alpha: 1.0)
    static let codeColor = NSColor(calibratedRed: 0.55, green: 0.95, blue: 1.0, alpha: 1.0)
    static let accentColor = NSColor(calibratedRed: 0.30, green: 0.95, blue: 1.0, alpha: 1.0)

    static func attributed(from markdown: String, baseSize: CGFloat = 16) -> NSAttributedString {
        let out = NSMutableAttributedString()
        var inCode = false

        for raw in markdown.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                inCode.toggle()
                continue
            }
            if inCode {
                out.append(attributedLine(raw, font: NSFont.monospacedSystemFont(
                    ofSize: max(11, baseSize - 2), weight: .regular),
                    color: codeColor, indent: 14, spacing: 1))
                continue
            }
            if trimmed.isEmpty {
                out.append(NSAttributedString(string: "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: baseSize * 0.45)]))
                continue
            }
            if trimmed.hasPrefix("### ") {
                out.append(heading(String(trimmed.dropFirst(4)), size: baseSize + 2, weight: .semibold))
            } else if trimmed.hasPrefix("## ") {
                out.append(heading(String(trimmed.dropFirst(3)), size: baseSize + 5, weight: .bold))
            } else if trimmed.hasPrefix("# ") {
                out.append(heading(String(trimmed.dropFirst(2)), size: baseSize + 9, weight: .bold))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                out.append(attributedLine("•  " + trimmed.dropFirst(2), font: NSFont.systemFont(
                    ofSize: baseSize), color: bodyColor, indent: 16, spacing: 3))
            } else if trimmed.hasPrefix("> ") {
                let italic = NSFontManager.shared.convert(
                    NSFont.systemFont(ofSize: baseSize), toHaveTrait: .italicFontMask)
                out.append(attributedLine(String(trimmed.dropFirst(2)),
                    font: italic, color: dimColor, indent: 16, spacing: 3))
            } else {
                out.append(attributedLine(trimmed, font: NSFont.systemFont(ofSize: baseSize),
                                          color: bodyColor, indent: 0, spacing: 3))
            }
        }
        return out
    }

    private static func heading(_ text: String, size: CGFloat,
                                weight: NSFont.Weight) -> NSAttributedString {
        attributedLine(text, font: NSFont.systemFont(ofSize: size, weight: weight),
                       color: NSColor.white, indent: 0, spacing: 8)
    }

    private static func attributedLine(_ text: String, font: NSFont, color: NSColor,
                                       indent: CGFloat, spacing: CGFloat) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = spacing
        style.firstLineHeadIndent = indent
        style.headIndent = indent
        return NSAttributedString(string: text + "\n", attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ])
    }
}
