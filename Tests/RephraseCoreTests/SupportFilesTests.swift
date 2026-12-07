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
