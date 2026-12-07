import Foundation
import Testing
@testable import RephraseCore

private func prompt(_ name: String, _ text: String, in files: SupportFiles) throws {
    try FileManager.default.createDirectory(at: files.promptsDirectory, withIntermediateDirectories: true)
    try text.write(to: files.promptsDirectory.appending(path: name), atomically: true, encoding: .utf8)
}

@Test func ensureDefaultsCreatesFilesButNeverOverwrites() throws {
    let files = SupportFiles(directory: tempDir())
    try files.ensureDefaults()
    #expect(files.readPrompts() == [SavedPrompt(title: "English for Teams", text: DefaultPrompt.text)])
    #expect(!FileManager.default.fileExists(atPath: files.directory.appending(path: "prompt.md").path))
    try FileManager.default.removeItem(at: files.promptsDirectory.appending(path: "English for Teams.md"))
    try files.ensureDefaults()
    #expect(files.readPrompts().isEmpty)
    #expect(RephraseConfig.load(from: files.configURL).config == .default)
}

@Test func newPromptsFolderStartsWithTheOldPromptFile() throws {
    let files = SupportFiles(directory: tempDir())
    let old = files.directory.appending(path: "prompt.md")
    try "MY OWN PROMPT".write(to: old, atomically: true, encoding: .utf8)
    try files.ensureDefaults()
    #expect(files.readPrompts() == [SavedPrompt(title: "My Prompt", text: "MY OWN PROMPT")])
    #expect(try String(contentsOf: old, encoding: .utf8) == "MY OWN PROMPT")
    try FileManager.default.removeItem(at: files.promptsDirectory.appending(path: "My Prompt.md"))
    try files.ensureDefaults()
    #expect(files.readPrompts().isEmpty)
}

@Test func emptyOldPromptFileGivesTheBuiltInPrompt() throws {
    let files = SupportFiles(directory: tempDir())
    try "  \n".write(to: files.directory.appending(path: "prompt.md"), atomically: true, encoding: .utf8)
    try files.ensureDefaults()
    #expect(files.readPrompts() == [SavedPrompt(title: "English for Teams", text: DefaultPrompt.text)])
}

@Test func readsPromptsSortedLikeFinder() throws {
    let files = SupportFiles(directory: tempDir())
    for name in ["10 Shorten.md", "2 Formal.md", "b.md", "A.md"] { try prompt(name, "x", in: files) }
    #expect(files.readPrompts().map(\.title) == ["2 Formal", "10 Shorten", "A", "b"])
}

@Test func readPromptsSkipsWhatIsNoPrompt() throws {
    let files = SupportFiles(directory: tempDir())
    try prompt("Upper.MD", "keep", in: files)
    try prompt(".hidden.md", "x", in: files)
    try prompt("notes.txt", "x", in: files)
    try prompt("empty.md", "  \n", in: files)
    try FileManager.default.createDirectory(at: files.promptsDirectory.appending(path: "Folder.md"), withIntermediateDirectories: true)
    try Data([0x4B, 0xFC, 0x72]).write(to: files.promptsDirectory.appending(path: "latin1.md"))
    #expect(files.readPrompts() == [SavedPrompt(title: "Upper", text: "keep")])
}

@Test func followsSymlinkedPromptsFolderAndFiles() throws {
    let shared = tempDir()
    try "from the linked folder".write(to: shared.appending(path: "Shared.md"), atomically: true, encoding: .utf8)
    let realFile = tempDir().appending(path: "real.md")
    try "from the linked file".write(to: realFile, atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: shared.appending(path: "Linked.md"), withDestinationURL: realFile)
    try FileManager.default.createSymbolicLink(at: shared.appending(path: "Folder.md"), withDestinationURL: tempDir())
    let files = SupportFiles(directory: tempDir())
    try FileManager.default.createSymbolicLink(at: files.directory.appending(path: "prompts"), withDestinationURL: shared)
    #expect(files.readPrompts() == [
        SavedPrompt(title: "Linked", text: "from the linked file"),
        SavedPrompt(title: "Shared", text: "from the linked folder"),
    ])
}

@Test func missingPromptsFolderReadsAsNoPrompts() {
    #expect(SupportFiles(directory: tempDir()).readPrompts().isEmpty)
}

@Test func defaultExamplesFileCountsAsEmpty() throws {
    let files = SupportFiles(directory: tempDir())
    try files.ensureDefaults()
    #expect(!files.readExamples().isEmpty)
    #expect(PromptBuilder.systemPrompt(basePrompt: "BASE", examples: files.readExamples()) == "BASE")
}

@Test func missingFilesReadAsEmptyString() {
    let files = SupportFiles(directory: tempDir())
    #expect(files.readExamples() == "")
}
