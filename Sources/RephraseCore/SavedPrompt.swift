/// One prompt from the prompts folder. The title is its file name without `.md`.
public struct SavedPrompt: Equatable, Sendable {
    public let title: String
    public let text: String

    public init(title: String, text: String) {
        self.title = title
        self.text = text
    }
}
