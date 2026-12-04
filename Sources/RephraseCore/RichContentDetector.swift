import AppKit
import Foundation

/// What a copied selection contains that is lost when the rewritten plain text is pasted back.
public struct RichContentFindings: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let mention = RichContentFindings(rawValue: 1 << 0)
    public static let formatting = RichContentFindings(rawValue: 1 << 1)
}

public enum RichContentDetector {
    private static let mentionPatterns: [NSRegularExpression] = compile([
        #"schema\.skype\.com/Mention"#,
        #"<at[\s>]"#,
        #"itemtype="[^"]*mention"#,
        #"data-mention"#,
        #"class="[^"]*\bmention\b"#,
    ])

    private static let formattingPatterns: [NSRegularExpression] = compile([
        #"<(b|strong|i|em|u|code|pre|ul|ol|blockquote)[\s>]"#,
        #"<a\s[^>]*href="#,
        #"font-weight:\s*(bold|[6-9]00)"#,
    ])

    /// Never throws: unparsable input yields an empty set.
    public static func inspect(html: String?, rtf: Data?) -> RichContentFindings {
        var findings: RichContentFindings = []
        if let html, !html.isEmpty {
            if matchesAny(mentionPatterns, in: html) { findings.insert(.mention) }
            if matchesAny(formattingPatterns, in: html) { findings.insert(.formatting) }
        }
        if let rtf, !rtf.isEmpty, rtfHasFormatting(rtf) {
            findings.insert(.formatting)
        }
        return findings
    }

    private static func compile(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }

    private static func matchesAny(_ regexes: [NSRegularExpression], in text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return regexes.contains { $0.firstMatch(in: text, options: [], range: range) != nil }
    }

    private static func rtfHasFormatting(_ data: Data) -> Bool {
        guard let attributed = try? NSAttributedString(
            data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil
        ) else { return false }
        var found = false
        attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, _, stop in
            if let font = attributes[.font] as? NSFont,
               !font.fontDescriptor.symbolicTraits.isDisjoint(with: [.bold, .italic]) {
                found = true
            } else if let underline = attributes[.underlineStyle] as? Int, underline != 0 {
                found = true
            } else if attributes[.link] != nil {
                found = true
            }
            if found { stop.pointee = true }
        }
        return found
    }
}
