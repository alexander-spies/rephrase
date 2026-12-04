import Foundation

public enum ResponseCleaner {
    private static let quotePairs: [(Character, Character)] = [("\"", "\""), ("“", "”")]

    public static func clean(_ output: String, draft: String) -> String {
        var text = output.trimmingCharacters(in: .whitespacesAndNewlines)

        if text.hasPrefix("<draft>"), text.hasSuffix("</draft>") {
            text = String(text.dropFirst("<draft>".count).dropLast("</draft>".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let trimmedDraft = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        for (open, close) in quotePairs {
            let draftWrapped = trimmedDraft.first == open && trimmedDraft.last == close
            if !draftWrapped, text.count >= 2, text.first == open, text.last == close {
                text = String(text.dropFirst().dropLast())
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        return text
    }
}
