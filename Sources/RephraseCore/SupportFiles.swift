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

    public var promptsDirectory: URL { directory.appending(path: "prompts", directoryHint: .isDirectory) }
    public var examplesURL: URL { directory.appending(path: "examples.md") }
    public var configURL: URL { directory.appending(path: "config.json") }

    /// The built-in prompt's file name, without `.md`, and its title when no prompt file is left.
    public static let defaultPromptTitle = "English for Teams"
    /// The title an older version's `prompt.md` gets in the new prompts folder.
    static let migratedPromptTitle = "My Prompt"

    /// The single prompt of versions before the prompts folder. Read once to seed the folder, never written.
    private var oldPromptURL: URL { directory.appending(path: "prompt.md") }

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

    /// Creates missing files with defaults. Existing files stay untouched. The prompts folder gets
    /// its first prompt only when the folder itself is missing: emptying it is the user's choice.
    /// That prompt is the text of an older version's `prompt.md`, if it holds one, else the built-in prompt.
    public func ensureDefaults() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: promptsDirectory.path) {
            try FileManager.default.createDirectory(at: promptsDirectory, withIntermediateDirectories: true)
            let oldPrompt = read(oldPromptURL)
            if oldPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                try createIfMissing(promptsDirectory.appending(path: "\(Self.defaultPromptTitle).md"), DefaultPrompt.text)
            } else {
                try createIfMissing(promptsDirectory.appending(path: "\(Self.migratedPromptTitle).md"), oldPrompt)
            }
        }
        try createIfMissing(examplesURL, Self.examplesTemplate)
        try createIfMissing(configURL, Self.configTemplate)
    }

    /// Every visible `.md` file in the prompts folder with text in it, sorted like Finder sorts names.
    /// Folders, other files and files that aren't UTF-8 are left out. A missing folder gives none.
    /// The folder and its files may be symlinks, e.g. to share prompts through a synced folder.
    public func readPrompts() -> [SavedPrompt] {
        // Listing a symlinked folder by its link fails with ENOTDIR, so resolve it first.
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: promptsDirectory.resolvingSymlinksInPath(), includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )) ?? []
        return urls
            .filter { $0.pathExtension.lowercased() == "md" }
            // Checked on the link's target: a link to a folder or a FIFO must stay out like the real thing.
            .filter { (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .compactMap { url in
                guard let text = try? String(contentsOf: url, encoding: .utf8),
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { return nil }
                return SavedPrompt(title: url.deletingPathExtension().lastPathComponent, text: text)
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public func readExamples() -> String { read(examplesURL) }

    private func createIfMissing(_ url: URL, _ content: String) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    private func read(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }
}
