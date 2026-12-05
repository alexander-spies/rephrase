import Foundation

public enum ResponseCleaner {
    private static let quotePairs: [(Character, Character)] = [("\"", "\""), ("“", "”")]
    /// A draft wrapped in any of these is a quotation on purpose, so the output keeps its quotes.
    private static let draftQuotePairs = quotePairs + [("„", "“"), ("»", "«"), ("«", "»")]

    public static func clean(_ output: String, draft: String) -> String {
        var text = output.trimmingCharacters(in: .whitespacesAndNewlines)

        if text.hasPrefix("<draft>"), text.hasSuffix("</draft>") {
            text = String(text.dropFirst("<draft>".count).dropLast("</draft>".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let trimmedDraft = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let draftWrapped = draftQuotePairs.contains { trimmedDraft.first == $0.0 && trimmedDraft.last == $0.1 }
        if !draftWrapped, text.count >= 2,
           let (open, close) = quotePairs.first(where: { text.first == $0.0 && text.last == $0.1 }) {
            let inner = text.dropFirst().dropLast()
            // `"A" and "B"` starts and ends with quotes too, but they belong to two quotations.
            if !inner.contains(open), !inner.contains(close) {
                text = String(inner).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return text
    }
}
