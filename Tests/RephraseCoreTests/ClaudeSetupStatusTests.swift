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

@Test func aClickedCheckShowsCheckingUntilItsResult() {
    var status = ClaudeSetupStatus()
    status.apply(check: .failed("x"))
    status.checkStarted()
    #expect(status.state == .checking)
    #expect(status.pulses)
    status.apply(check: .failed("y"))
    #expect(status.state == .checkFailed("y"))

    var installing = ClaudeSetupStatus()
    installing.installStarted()
    installing.checkStarted()
    #expect(installing.state == .installing)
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
    status.apply(rephrase: .cancelled)
    status.apply(rephrase: .aborted(.timedOut))
    status.apply(rephrase: .aborted(.nothingSelected))
    #expect(status.state == .ready(email: nil))
    status.apply(rephrase: .aborted(.notLoggedIn))
    status.apply(rephrase: .ignoredBusy)
    status.apply(rephrase: .cancelled)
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

@Test func aQuietCheckThatFindsClaudeEndsAnInstallFailure() {
    var status = ClaudeSetupStatus()
    status.installStarted()
    status.installFailed("r")
    status.apply(check: .notLoggedIn)
    #expect(status.state == .notLoggedIn)

    // Also when the local check finds a login that a rephrase saw rejected.
    var rejected = ClaudeSetupStatus()
    rejected.apply(check: .ready(email: "a@b.c"))
    rejected.apply(rephrase: .aborted(.notLoggedIn))
    rejected.apply(check: .notInstalled)
    rejected.installStarted()
    rejected.installFailed("r")
    rejected.apply(check: .ready(email: "a@b.c"))
    #expect(rejected.state == .notLoggedIn)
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

@Test func aLookupAfterAClickReplacesAFailure() {
    var status = ClaudeSetupStatus()
    status.loginStarted()
    status.loginEnded(.failed("r"))
    status.apply(lookupAfterClick: .notInstalled)
    #expect(status.state == .notInstalled)

    status.installStarted()
    status.installFailed("r")
    status.apply(lookupAfterClick: .configuredPathMissing)
    #expect(status.state == .configuredPathMissing)

    status.installFailed("r")
    status.apply(lookupAfterClick: .failed("x"))
    #expect(status.state == .checkFailed("x"))

    status.loginStarted()
    status.loginEnded(.failed("r"))
    status.apply(lookupAfterClick: .ready(email: "a@b.c"))
    #expect(status.state == .ready(email: "a@b.c"))
}

@Test func aLookupAfterAClickKeepsTheRejectionAndWaitsForInstallOrLogin() {
    var status = ClaudeSetupStatus()
    status.apply(check: .ready(email: "a@b.c"))
    status.apply(rephrase: .aborted(.notLoggedIn))
    status.loginStarted()
    status.loginEnded(.failed("r"))
    status.apply(lookupAfterClick: .ready(email: "a@b.c"))
    #expect(status.state == .notLoggedIn)

    status.installStarted()
    status.apply(lookupAfterClick: .notInstalled)
    #expect(status.state == .installing)
    status.loginStarted()
    status.apply(lookupAfterClick: .notInstalled)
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

@Test func aFinishedInstallChecksBeforeAnyLogin() {
    var status = ClaudeSetupStatus()
    status.installStarted()
    status.installSucceeded()
    #expect(status.state == .checking)
    #expect(status.pulses)
    #expect(!status.isWorking)
    status.apply(check: .ready(email: "a@b.c"))
    #expect(status.state == .ready(email: "a@b.c"))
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
    #expect(line(.configuredPathMissing) == ("⚠ claudePath in config.json points to nothing. Edit Settings…", .editSettings))
    #expect(line(.configuredPathUntrusted)
        == ("⚠ claudePath in config.json isn't signed by Anthropic. Edit Settings…", .editSettings))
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

@Test func failuresSurviveRephraseErrors() {
    var install = ClaudeSetupStatus()
    install.installFailed("r")
    install.apply(rephrase: .aborted(.claudeNotFound))
    #expect(install.state == .installFailed("r"))
    install.apply(rephrase: .aborted(.claudePathMissing))
    #expect(install.state == .installFailed("r"))
    install.apply(rephrase: .aborted(.claudeUntrusted("/tmp/claude")))
    #expect(install.state == .installFailed("r"))
    #expect(install.state.offersInstallGuide)

    var login = ClaudeSetupStatus()
    login.loginStarted()
    login.loginEnded(.failed("r"))
    login.apply(rephrase: .aborted(.notLoggedIn))
    #expect(login.state == .loginFailed("r"))
    login.apply(check: .ready(email: "a@b.c"))
    #expect(login.state == .loginFailed("r"))
}

@Test func aRejectedLoginDoesNotWipeALoginFailure() {
    var status = ClaudeSetupStatus()
    status.apply(check: .ready(email: "a@b.c"))
    status.apply(rephrase: .aborted(.notLoggedIn))
    status.loginStarted()
    status.loginEnded(.failed("r"))
    status.apply(check: .ready(email: "a@b.c"))
    #expect(status.state == .loginFailed("r"))
    status.loginStarted()
    status.loginEnded(.gaveUp)
    status.apply(check: .ready(email: "a@b.c"))
    #expect(status.state == .notLoggedIn)
}

@Test func aRejectionDuringLoginIsNotForgotten() {
    var status = ClaudeSetupStatus()
    status.apply(check: .ready(email: "a@b.c"))
    status.loginStarted()
    status.apply(rephrase: .aborted(.notLoggedIn))
    #expect(status.state == .waitingForLogin)
    status.loginEnded(.gaveUp)
    status.apply(check: .ready(email: "a@b.c"))
    #expect(status.state == .notLoggedIn)
}

@Test func aRejectionDuringInstallIsForgottenOnceALoginSucceeds() {
    var status = ClaudeSetupStatus()
    status.installStarted()
    status.apply(rephrase: .aborted(.notLoggedIn))
    #expect(status.state == .installing)
    status.loginStarted()
    status.loginEnded(.succeeded)
    #expect(status.state == .checking)
    status.apply(check: .ready(email: nil))
    #expect(status.state == .ready(email: nil))
}

@Test func reasonDropsEscapeSequencesWithTheirBodies() {
    #expect(ClaudeSetupStatus.reason(from: "\u{1B}[31mError: boom\u{1B}[0m\n") == "Error: boom")
    #expect(ClaudeSetupStatus.reason(from: "\u{1B}[1;38;5;196mred\u{1B}[0m text.") == "red text")
    #expect(ClaudeSetupStatus.reason(from: "\u{1B}]8;;https://x.test\u{1B}\\link\u{1B}]8;;\u{1B}\\ here") == "link here")
    #expect(ClaudeSetupStatus.reason(from: "\u{1B}]0;title\u{07}done") == "done")
    // Unterminated: the damage stops at the line break.
    #expect(ClaudeSetupStatus.reason(from: "first\n\u{1B}]8;;never ends\nlast line") == "last line")
    #expect(ClaudeSetupStatus.reason(from: "a\u{1B}") == "a")
}

@Test func reasonNeverEndsInAPeriodOrSpaceAfterTheCap() {
    let cutAtPeriod = String(repeating: "a", count: 199) + "." + String(repeating: "b", count: 50)
    #expect(ClaudeSetupStatus.reason(from: cutAtPeriod) == String(repeating: "a", count: 199))
    let cutAtSpace = String(repeating: "a", count: 199) + " " + String(repeating: "b", count: 50)
    let reason = ClaudeSetupStatus.reason(from: cutAtSpace)
    #expect(reason == String(repeating: "a", count: 199))
    #expect(reason.count <= 200)
    let cutAtMixture = String(repeating: "a", count: 196) + " . ." + String(repeating: "b", count: 50)
    #expect(ClaudeSetupStatus.reason(from: cutAtMixture) == String(repeating: "a", count: 196))
}
