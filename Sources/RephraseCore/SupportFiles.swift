import Foundation

public struct SupportFiles: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Application Support/Rephrase`. Accessing it creates nothing.
    public static var standard: SupportFiles {
        SupportFiles(
            directory: URL.applicationSupportDirectory
                .appending(path: "Rephrase", directoryHint: .isDirectory)
        )
    }

    public var promptURL: URL { directory.appending(path: "prompt.md") }
    public var examplesURL: URL { directory.appending(path: "examples.md") }
    public var configURL: URL { directory.appending(path: "config.json") }

    private static let examplesTemplate = """
        <!--
        Paste 5–10 English messages you wrote yourself here, separated by blank lines.
        Rephrase picks up your tone from them. While this comment is all the file holds, the default style applies.
        -->

        """

    private static var configTemplate: String {
        """
        {
          "hotkey" : "\(RephraseConfig.defaultHotkeyText)",
          "model" : "\(RephraseConfig.default.model)",
          "timeoutSeconds" : \(Int(RephraseConfig.default.timeoutSeconds))
        }

        """
    }

    /// Creates missing files with defaults. Existing files stay untouched.
    public func ensureDefaults() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try createIfMissing(promptURL, DefaultPrompt.text)
        try createIfMissing(examplesURL, Self.examplesTemplate)
        try createIfMissing(configURL, Self.configTemplate)
    }

    public func readPrompt() -> String { read(promptURL) }
    public func readExamples() -> String { read(examplesURL) }

    private func createIfMissing(_ url: URL, _ content: String) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    private func read(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }
}
