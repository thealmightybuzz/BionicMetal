import AppKit
import CoreText

/// Minimal hand-rolled Markdown → NSAttributedString (no dependencies).
/// Block support: # headings (1-3), bullet lists (- / *), fenced code blocks,
/// quotes, plain paragraphs. Inline support: **bold**, *italic*, `code`,
/// [links](url) and ~~strike~~. The base typeface is Atkinson Hyperlegible
/// Mono 16 pt (falls back to the system monospaced face when unavailable),
/// and every line is explicitly left-aligned.
enum MarkdownRenderer {
    // High-contrast palette on solid black.
    static let bodyColor = NSColor.white
    static let dimColor = NSColor(calibratedWhite: 0.85, alpha: 1.0)
    static let codeColor = NSColor(calibratedRed: 0.55, green: 0.95, blue: 1.0, alpha: 1.0)
    static let accentColor = NSColor(calibratedRed: 0.30, green: 0.95, blue: 1.0, alpha: 1.0)

    /// Default typeface + size for chat content and Markdown documents.
    static let familyName = "Atkinson Hyperlegible Mono"
    static let baseSize: CGFloat = 16

    /// Atkinson Hyperlegible Mono with a graceful fallback to the system
    /// monospaced face (the installed family is a variable-weight font, so
    /// regular resolves at the default axis).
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

    static func attributed(from markdown: String, baseSize: CGFloat = baseSize)
        -> NSAttributedString {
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
                                          color: codeColor, indent: 14, spacing: 1))
                continue
            }
            if trimmed.isEmpty {
                out.append(NSAttributedString(string: "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: baseSize * 0.45)]))
                continue
            }
            if trimmed.hasPrefix("### ") {
                out.append(heading(String(trimmed.dropFirst(4)), size: baseSize + 2,
                                   weight: .semibold))
            } else if trimmed.hasPrefix("## ") {
                out.append(heading(String(trimmed.dropFirst(3)), size: baseSize + 5,
                                   weight: .bold))
            } else if trimmed.hasPrefix("# ") {
                out.append(heading(String(trimmed.dropFirst(2)), size: baseSize + 9,
                                   weight: .bold))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                out.append(attributedLine("•  " + trimmed.dropFirst(2),
                                          font: mono(baseSize), color: bodyColor,
                                          indent: 16, spacing: 3))
            } else if trimmed.hasPrefix("> ") {
                out.append(attributedLine(String(trimmed.dropFirst(2)),
                                          font: italic(mono(baseSize)), color: dimColor,
                                          indent: 16, spacing: 3))
            } else {
                out.append(attributedLine(trimmed, font: mono(baseSize),
                                          color: bodyColor, indent: 0, spacing: 3))
            }
        }
        return out
    }

    private static func heading(_ text: String, size: CGFloat,
                                weight: NSFont.Weight) -> NSAttributedString {
        attributedLine(text, font: mono(size, weight: weight),
                       color: NSColor.white, indent: 0, spacing: 8)
    }

    // MARK: - Inline markdown

    /// `code` | [label](url) | **bold** | __bold__ | ~~strike~~ | *italic* | _italic_
    private static let inlinePattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(`[^`\\n]+`)|(\\[[^\\]\\n]+\\]\\([^)\\n]+\\))|(\\*\\*[^*\\n]+\\*\\*)"
            + "|(__[^_\\n]+__)|(~~[^~\\n]+~~)|(\\*[^*\\n]+\\*)|(_[^_\\n]+_)")

    /// Renders one line of text with inline Markdown applied.
    static func inline(_ text: String, font: NSFont, color: NSColor) -> NSAttributedString {
        let plainAttributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: color,
        ]
        guard let re = inlinePattern, !text.isEmpty else {
            return NSAttributedString(string: text, attributes: plainAttributes)
        }
        let ns = text as NSString
        let out = NSMutableAttributedString()
        var cursor = 0
        for match in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if match.range.location > cursor {
                out.append(NSAttributedString(
                    string: ns.substring(with: NSRange(location: cursor,
                                                       length: match.range.location - cursor)),
                    attributes: plainAttributes))
            }
            out.append(styledToken(ns.substring(with: match.range), font: font, color: color))
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            out.append(NSAttributedString(string: ns.substring(from: cursor),
                                          attributes: plainAttributes))
        }
        return out
    }

    private static func styledToken(_ token: String, font: NSFont,
                                    color: NSColor) -> NSAttributedString {
        if token.hasPrefix("`") {
            let body = String(token.dropFirst().dropLast())
            return NSAttributedString(string: body, attributes: [
                .font: mono(font.pointSize), .foregroundColor: codeColor,
            ])
        }
        if token.hasPrefix("["), let close = token.firstIndex(of: "]"),
           let openParen = token[close...].firstIndex(of: "(") {
            let labelStart = token.index(after: token.startIndex)
            let label = String(token[labelStart..<close])
            let urlText = String(token[token.index(after: openParen)..<token.index(before: token.endIndex)])
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: accentColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ]
            if let url = URL(string: urlText) {
                attrs[.link] = url
            }
            return NSAttributedString(string: label, attributes: attrs)
        }
        if token.hasPrefix("**") || token.hasPrefix("__") {
            let body = String(token.dropFirst(2).dropLast(2))
            return inline(body, font: bold(font), color: color)
        }
        if token.hasPrefix("~~") {
            let body = String(token.dropFirst(2).dropLast(2))
            let struck = NSMutableAttributedString(string: body, attributes: [
                .font: font, .foregroundColor: color,
            ])
            struck.addAttribute(.strikethroughStyle,
                                value: NSUnderlineStyle.single.rawValue,
                                range: NSRange(location: 0, length: struck.length))
            return struck
        }
        let body = String(token.dropFirst().dropLast())
        return inline(body, font: italic(font), color: color)
    }

    private static func attributedLine(_ text: String, font: NSFont, color: NSColor,
                                       indent: CGFloat, spacing: CGFloat) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .left          // responses are always left-justified
        style.lineSpacing = spacing
        style.firstLineHeadIndent = indent
        style.headIndent = indent
        let line = NSMutableAttributedString(
            attributedString: inline(text, font: font, color: color))
        if line.length > 0 {
            line.addAttribute(.paragraphStyle, value: style,
                              range: NSRange(location: 0, length: line.length))
        }
        line.append(NSAttributedString(string: "\n", attributes: [
            .font: font, .paragraphStyle: style,
        ]))
        return line
    }
}
