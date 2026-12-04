import Foundation
import Testing
@testable import RephraseCore

@Test func ensureDefaultsCreatesFilesButNeverOverwrites() throws {
    let files = SupportFiles(directory: tempDir())
    try files.ensureDefaults()
    #expect(files.readPrompt() == DefaultPrompt.text)
    try "MINE".write(to: files.promptURL, atomically: true, encoding: .utf8)
    try files.ensureDefaults()
    #expect(files.readPrompt() == "MINE")
    #expect(RephraseConfig.load(from: files.configURL).config == .default)
}

@Test func defaultExamplesFileCountsAsEmpty() throws {
    let files = SupportFiles(directory: tempDir())
    try files.ensureDefaults()
    #expect(!files.readExamples().isEmpty)
    #expect(PromptBuilder.systemPrompt(basePrompt: "BASE", examples: files.readExamples()) == "BASE")
}

@Test func missingFilesReadAsEmptyString() {
    let files = SupportFiles(directory: tempDir())
    #expect(files.readPrompt() == "")
    #expect(files.readExamples() == "")
}
