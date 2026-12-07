import Testing
@testable import RephraseCore

@Test func startsCheckingAndPulses() {
    let status = ClaudeSetupStatus()
    #expect(status.state == .checking)
    #expect(status.pulses)
    #expect(!status.isWorking)
}

@Test func launchCheckResultReplacesChecking() {
    var status = ClaudeSetupStatus()
    status.apply(check: .ready(email: "a@b.c"))
    #expect(status.state == .ready(email: "a@b.c"))
    #expect(!status.pulses)
}

@Test func failedQuietCheckKeepsTheLastState() {
    var status = ClaudeSetupStatus()
    status.apply(check: .ready(email: "a@b.c"))
    status.apply(check: .failed("x"))
    #expect(status.state == .ready(email: "a@b.c"))
}

@Test func failedLaunchCheckShowsTheReason() {
    var status = ClaudeSetupStatus()
    status.apply(check: .failed("x"))
    #expect(status.state == .checkFailed("x"))
    status.apply(check: .failed("y"))
    #expect(status.state == .checkFailed("y"))
    status.apply(check: .notLoggedIn)
    #expect(status.state == .notLoggedIn)
}

@Test func rephraseRejectingTheLoginBeatsTheLocalCheck() {
    var status = ClaudeSetupStatus()
    status.apply(check: .ready(email: "a@b.c"))
    status.apply(rephrase: .aborted(.notLoggedIn))
    #expect(status.state == .notLoggedIn)
    status.apply(check: .ready(email: "a@b.c"))
    #expect(status.state == .notLoggedIn)
    status.apply(rephrase: .replaced)
    #expect(status.state == .ready(email: "a@b.c"))
}

@Test func aHeldResultForgetsTheRejectionToo() {
    var status = ClaudeSetupStatus()
    status.apply(check: .ready(email: "a@b.c"))
    status.apply(rephrase: .aborted(.notLoggedIn))
    status.apply(rephrase: .resultHeld)
    #expect(status.state == .ready(email: "a@b.c"))
    status.apply(check: .ready(email: "a@b.c"))
    #expect(status.state == .ready(email: "a@b.c"))
}

@Test func rephraseOutcomesWithoutNewsChangeNothing() {
    var status = ClaudeSetupStatus()
    status.apply(check: .ready(email: nil))
    status.apply(rephrase: .ignoredBusy)
    status.apply(rephrase: .aborted(.timedOut))
    status.apply(rephrase: .aborted(.nothingSelected))
    #expect(status.state == .ready(email: nil))
    status.apply(rephrase: .aborted(.notLoggedIn))
    status.apply(rephrase: .ignoredBusy)
    status.apply(rephrase: .aborted(.timedOut))
    #expect(status.state == .notLoggedIn)
}

@Test func successfulLoginForgetsTheRejection() {
    var status = ClaudeSetupStatus()
    status.apply(check: .ready(email: "a@b.c"))
    status.apply(rephrase: .aborted(.notLoggedIn))
    status.loginStarted()
    status.loginEnded(.succeeded)
    #expect(status.state == .checking)
    status.apply(check: .ready(email: nil))
    #expect(status.state == .ready(email: nil))
}

@Test func failuresKeepTheirReasonUntilReady() {
    var status = ClaudeSetupStatus()
    status.installStarted()
    status.installFailed("r")
    #expect(status.state == .installFailed("r"))
    status.apply(check: .notInstalled)
    #expect(status.state == .installFailed("r"))
    status.apply(check: .ready(email: nil))
    #expect(status.state == .ready(email: nil))

    status.loginStarted()
    status.loginEnded(.failed("r"))
    #expect(status.state == .loginFailed("r"))
    status.apply(check: .notLoggedIn)
    #expect(status.state == .loginFailed("r"))
    status.apply(check: .ready(email: nil))
    #expect(status.state == .ready(email: nil))
}

@Test func aNewAttemptReplacesAFailure() {
    var status = ClaudeSetupStatus()
    status.installFailed("r")
    status.installStarted()
    #expect(status.state == .installing)
    status.installFailed("r")
    status.loginStarted()
    #expect(status.state == .waitingForLogin)
    status.loginEnded(.failed("r"))
    status.loginStarted()
    #expect(status.state == .waitingForLogin)
}

@Test func nothingInterruptsInstallOrLogin() {
    var installing = ClaudeSetupStatus()
    installing.installStarted()
    #expect(installing.isWorking)
    #expect(installing.pulses)
    installing.apply(check: .notInstalled)
    installing.apply(check: .ready(email: "a@b.c"))
    installing.apply(rephrase: .aborted(.notLoggedIn))
    installing.apply(rephrase: .aborted(.claudeNotFound))
    #expect(installing.state == .installing)

    var waiting = ClaudeSetupStatus()
    waiting.loginStarted()
    #expect(waiting.isWorking)
    #expect(waiting.pulses)
    waiting.apply(check: .notInstalled)
    waiting.apply(check: .ready(email: "a@b.c"))
    waiting.apply(rephrase: .aborted(.notLoggedIn))
    waiting.apply(rephrase: .replaced)
    #expect(waiting.state == .waitingForLogin)
}

@Test func gaveUpLoginOffersLoginAgain() {
    var status = ClaudeSetupStatus()
    status.loginStarted()
    status.loginEnded(.gaveUp)
    #expect(status.state == .notLoggedIn)
    #expect(!status.isWorking)
}

@Test func rephraseErrorsMapToStates() {
    var status = ClaudeSetupStatus()
    status.apply(rephrase: .aborted(.claudeNotFound))
    #expect(status.state == .notInstalled)
    status.apply(rephrase: .aborted(.claudePathMissing))
    #expect(status.state == .configuredPathMissing)
    status.apply(rephrase: .aborted(.claudeUntrusted("/tmp/claude")))
    #expect(status.state == .configuredPathUntrusted)
}

@Test func menuLines() {
    func line(_ state: ClaudeSetupState) -> (String, SetupAction?) { (state.menuTitle, state.action) }

    #expect(line(.checking) == ("Checking Claude Code…", nil))
    #expect(line(.ready(email: "a@b.c")) == ("✓ Claude Code connected (a@b.c)", nil))
    #expect(line(.ready(email: nil)) == ("✓ Claude Code connected", nil))
    #expect(line(.notInstalled) == ("⚠ Claude Code isn't installed. Set Up…", .install))
    #expect(line(.notLoggedIn) == ("⚠ Claude Code isn't logged in. Log In…", .logIn))
    #expect(line(.configuredPathMissing) == ("⚠ claudePath in config.json points to nothing", nil))
    #expect(line(.configuredPathUntrusted) == ("⚠ claudePath in config.json isn't signed by Anthropic", nil))
    #expect(line(.checkFailed("r")) == ("⚠ Couldn't check Claude Code: r. Try Again…", .check))
    #expect(line(.installing) == ("Installing Claude Code…", nil))
    #expect(line(.waitingForLogin) == ("Waiting for login in your browser…", nil))
    #expect(line(.installFailed("r")) == ("⚠ Couldn't install Claude Code: r. Try Again…", .install))
    #expect(line(.loginFailed("r")) == ("⚠ Couldn't log in: r. Try Again…", .logIn))
}

@Test func extraMenuItems() {
    let all: [ClaudeSetupState] = [
        .checking, .ready(email: "a@b.c"), .ready(email: nil), .notInstalled, .notLoggedIn,
        .configuredPathMissing, .configuredPathUntrusted, .checkFailed("r"), .installing,
        .waitingForLogin, .installFailed("r"), .loginFailed("r"),
    ]
    #expect(all.filter(\.offersCancelLogin) == [.waitingForLogin])
    #expect(all.filter(\.offersInstallGuide) == [.installFailed("r")])
}

@Test func reasonIsOneCleanLine() {
    #expect(ClaudeSetupStatus.reason(
        from: "Login failed: Couldn't save your login. If your Mac's keychain is locked, unlock it and log in again.\n"
    ) == "Couldn't save your login. If your Mac's keychain is locked, unlock it and log in again")
    #expect(ClaudeSetupStatus.reason(from: "\u{1B}]8;;\u{07}first\n\nsecond line.\n") == "second line")
    #expect(ClaudeSetupStatus.reason(from: String(repeating: "a", count: 300)) == String(repeating: "a", count: 200))
}

@Test func reasonOfNothingIsEmpty() {
    #expect(ClaudeSetupStatus.reason(from: "") == "")
    #expect(ClaudeSetupStatus.reason(from: " \n\t\n") == "")
}
