import Foundation

public enum PromptBuilder {
    public static func systemPrompt(basePrompt: String, examples: String) -> String {
        let base = basePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = base.isEmpty ? DefaultPrompt.text : basePrompt

        let cleanedExamples = examples
            .replacingOccurrences(of: "(?s)<!--.*?-->", with: "", options: [.regularExpression])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedExamples.isEmpty else { return prompt }

        return prompt
            + "\n\nMatch the voice of these messages written by the author. Do not copy their content."
            + "\n<examples>\n\(cleanedExamples)\n</examples>"
    }

    public static func userMessage(draft: String) -> String {
        "<draft>\n\(draft)\n</draft>"
    }
}
