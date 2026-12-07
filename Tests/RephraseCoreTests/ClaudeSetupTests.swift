import Foundation
import Testing
@testable import RephraseCore

private let claude = URL(filePath: "/x/claude")
private let statusArguments = ["auth", "status", "--json"]
private let loginArguments = ["auth", "login", "--claudeai"]

/// What `claude auth status --json` prints (as in ClaudeAuthStatusTests), with its line break.
private let loggedIn = #"{"loggedIn": true, "authMethod": "claude.ai", "apiProvider": "firstParty", "email": "alex@example.com", "orgName": "Org", "subscriptionType": "team"}"# + "\n"
private let loggedOut = #"{"loggedIn": false, "authMethod": "none", "apiProvider": "firstParty"}"# + "\n"

private let connected = ProcessOutcome.finished(status: 0, stdout: loggedIn, stderr: "")
private let loginSucceeded = ProcessOutcome.finished(status: 0, stdout: "Opening browser to sign in…\nLogin successful.\n", stderr: "")

/// Answers `auth login` with `login` and everything else, i.e. `auth status`, with `status`.
private func answering(
    status: @escaping FakeCommandRunner.Answer = { _ in connected },
    login: @escaping FakeCommandRunner.Answer = { _ in loginSucceeded }
) -> FakeCommandRunner {
    FakeCommandRunner { call in
        if call.arguments == loginArguments { return await login(call) }
        return await status(call)
    }
}

/// A run of `/x/claude` (which doesn't exist, so it isn't executable).
private func run(_ arguments: [String], _ timeout: Duration) -> FakeCommandRunner.Call {
    FakeCommandRunner.Call(
        executable: claude, arguments: arguments, workingDirectory: nil, timeout: timeout, executableWasExecutable: false)
}

@MainActor
private final class SetupHarness {
    let locator: FakeLocator
    let runner: FakeCommandRunner
    let installer: FakeInstaller
    let setup: ClaudeSetup
    /// Every state `onChange` reported, in order.
    private(set) var states: [ClaudeSetupState] = []

    init(
        locator: FakeLocator = FakeLocator(.found(claude)), runner: FakeCommandRunner = answering(),
        installer: FakeInstaller = FakeInstaller(), timing: SetupTiming = .standard
    ) {
        self.locator = locator
        self.runner = runner
        self.installer = installer
        setup = ClaudeSetup(locate: { locator.locate() }, runner: runner, installer: installer, timing: timing)
        setup.onChange = { [unowned self] status in states.append(status.state) }
    }

    var state: ClaudeSetupState { setup.status.state }
}

@MainActor
struct ClaudeSetupTests {
    // MARK: Check

    @Test func launchCheckReportsConnected() async {
        let h = SetupHarness()
        await h.setup.check()
        #expect(h.state == .ready(email: "alex@example.com"))
        #expect(h.runner.calls == [run(statusArguments, .seconds(10))])
    }

    @Test func loggedOutExitCodeOneIsNotLoggedIn() async {
        let h = SetupHarness(runner: answering(status: { _ in .finished(status: 1, stdout: loggedOut, stderr: "") }))
        await h.setup.check()
        #expect(h.state == .notLoggedIn)
    }

    @Test(arguments: [
        (ClaudeLocation.notInstalled, ClaudeSetupState.notInstalled),
        (.configuredPathMissing, .configuredPathMissing),
        (.configuredPathUntrusted(path: "/Users/a/claude"), .configuredPathUntrusted),
    ])
    func missingClaudeRunsNothing(location: ClaudeLocation, expected: ClaudeSetupState) async {
        let h = SetupHarness(locator: FakeLocator(location))
        await h.setup.check()
        #expect(h.state == expected)
        #expect(h.runner.calls.isEmpty)
    }

    @Test func unreadableStatusIsACheckFailure() async {
        let h = SetupHarness(runner: answering(status: { _ in .finished(status: 0, stdout: "garbage", stderr: "") }))
        await h.setup.check()
        guard case .checkFailed(let reason) = h.state else {
            Issue.record("expected checkFailed, got \(h.state)")
            return
        }
        #expect(!reason.isEmpty)
    }

    @Test(arguments: [
        (ProcessOutcome.timedOut, "claude auth status didn't answer in time"),
        (.cancelled, "the check was cancelled"),
        (.launchFailed("Permission denied."), "Permission denied"),
        (.finished(status: 1, stdout: "", stderr: "error: unknown option '--json'\n"), "error: unknown option '--json'"),
        (.finished(status: 0, stdout: "garbage", stderr: ""), "claude auth status gave an unexpected answer"),
    ])
    func failedCheckSaysWhy(outcome: ProcessOutcome, reason: String) async {
        let h = SetupHarness(runner: answering(status: { _ in outcome }))
        await h.setup.check()
        #expect(h.state == .checkFailed(reason))
    }

    @Test func findsClaudeOffTheMainThread() async {
        let h = SetupHarness()
        await h.setup.check()
        await h.setup.perform(.logIn)
        // The check, the lookup for the login and the check after it.
        #expect(h.locator.calls == 3)
        #expect(h.locator.callsOnMainThread == 0)
    }

    @Test func aSecondCheckWhileOneRunsAddsNoStatusCall() async throws {
        let gate = Gate()
        let h = SetupHarness(runner: answering(status: { _ in
            await gate.wait()
            return connected
        }))
        let returned = Counter()
        let first = Task { await h.setup.check(); returned.increment() }
        try #require(await eventually { h.runner.calls.count == 1 })
        let second = Task { await h.setup.check(); returned.increment() }
        let secondReturnedAtOnce = await eventually { returned.value == 1 }
        gate.open()
        await first.value
        await second.value
        #expect(secondReturnedAtOnce)
        #expect(h.runner.calls.count == 1)
        #expect(h.state == .ready(email: "alex@example.com"))
    }

    @Test func tryAgainShowsCheckingUntilTheAnswerIsIn() async throws {
        let gate = Gate()
        let statusCalls = Counter()
        let h = SetupHarness(runner: answering(status: { _ in
            guard statusCalls.increment() > 1 else { return .timedOut }
            await gate.wait()
            return connected
        }))
        await h.setup.check()
        let failed = ClaudeSetupState.checkFailed("claude auth status didn't answer in time")
        #expect(h.state == failed)
        let click = Task { await h.setup.perform(.check) }
        try #require(await eventually { h.runner.calls.count == 2 })
        #expect(h.state == .checking)
        #expect(h.setup.status.pulses)
        gate.open()
        await click.value
        #expect(h.states == [failed, .checking, .ready(email: "alex@example.com")])
    }

    @Test func aQuietCheckKeepsTheLineUntilTheAnswerIsIn() async throws {
        let gate = Gate()
        let statusCalls = Counter()
        let h = SetupHarness(runner: answering(status: { _ in
            guard statusCalls.increment() > 1 else { return .timedOut }
            await gate.wait()
            return connected
        }))
        await h.setup.check()
        let quiet = Task { await h.setup.check() }
        try #require(await eventually { h.runner.calls.count == 2 })
        let failed = ClaudeSetupState.checkFailed("claude auth status didn't answer in time")
        #expect(h.state == failed)
        gate.open()
        await quiet.value
        #expect(h.states == [failed, .ready(email: "alex@example.com")])
    }

    @Test func tryAgainDuringAQuietCheckShowsItsAnswer() async throws {
        let gate = Gate()
        let statusCalls = Counter()
        let h = SetupHarness(runner: answering(status: { _ in
            guard statusCalls.increment() > 1 else { return .timedOut }
            await gate.wait()
            return .timedOut
        }))
        await h.setup.check()
        let quiet = Task { await h.setup.check() }
        try #require(await eventually { h.runner.calls.count == 2 })
        // Returns at once: the quiet check already asks, and its answer now counts as the click's.
        await h.setup.perform(.check)
        #expect(h.state == .checking)
        gate.open()
        await quiet.value
        #expect(h.state == .checkFailed("claude auth status didn't answer in time"))
        #expect(h.runner.calls.count == 2)
    }

    @Test func aCheckFromBeforeALoginDoesNotOverrideIt() async throws {
        let gate = Gate()
        let statusCalls = Counter()
        let h = SetupHarness(runner: answering(status: { _ in
            guard statusCalls.increment() == 1 else { return connected }
            await gate.wait()
            return .finished(status: 1, stdout: loggedOut, stderr: "")
        }))
        let early = Task { await h.setup.check() }
        try #require(await eventually { h.runner.calls.count == 1 })
        // The login ends, and its own check runs, while the early check still waits for its answer.
        await h.setup.perform(.logIn)
        #expect(h.state == .ready(email: "alex@example.com"))
        gate.open()
        await early.value
        #expect(h.state == .ready(email: "alex@example.com"))
        #expect(h.runner.calls.map(\.arguments) == [statusArguments, loginArguments, statusArguments])
    }

    // MARK: Install

    @Test func setUpInstallsThenLogsIn() async {
        let locator = FakeLocator(.notInstalled)
        let statusCalls = Counter()
        let h = SetupHarness(
            locator: locator,
            runner: answering(status: { _ in
                statusCalls.increment() == 1 ? .finished(status: 1, stdout: loggedOut, stderr: "") : connected
            }),
            installer: FakeInstaller { locator.location = .found(claude) })
        await h.setup.check()
        await h.setup.perform(.install)
        #expect(h.installer.installs == 1)
        #expect(h.runner.calls == [
            run(statusArguments, .seconds(10)), run(loginArguments, .seconds(600)), run(statusArguments, .seconds(10)),
        ])
        #expect(h.states == [
            .notInstalled, .installing, .checking, .waitingForLogin, .checking, .ready(email: "alex@example.com"),
        ])
    }

    @Test func setUpKeepsAnExistingLogin() async {
        let locator = FakeLocator(.notInstalled)
        let h = SetupHarness(locator: locator, installer: FakeInstaller { locator.location = .found(claude) })
        await h.setup.check()
        await h.setup.perform(.install)
        #expect(h.runner.calls == [run(statusArguments, .seconds(10))])
        #expect(h.states == [.notInstalled, .installing, .checking, .ready(email: "alex@example.com")])
    }

    @Test func setUpLeavesALoginThatClaudeRejectedToAClick() async {
        let locator = FakeLocator(.found(claude))
        let h = SetupHarness(locator: locator, installer: FakeInstaller { locator.location = .found(claude) })
        await h.setup.check()
        h.setup.rephraseFinished(.aborted(.notLoggedIn))
        locator.location = .notInstalled
        await h.setup.check()
        #expect(h.state == .notInstalled)
        await h.setup.perform(.install)
        // The local check still finds the old login: replacing it takes a click on "Log In…".
        #expect(h.state == .notLoggedIn)
        #expect(h.runner.calls.map(\.arguments) == [statusArguments, statusArguments])
    }

    @Test func setUpWhoseCheckFailsSaysSo() async {
        let locator = FakeLocator(.notInstalled)
        let h = SetupHarness(
            locator: locator, runner: answering(status: { _ in .timedOut }),
            installer: FakeInstaller { locator.location = .found(claude) })
        await h.setup.check()
        await h.setup.perform(.install)
        #expect(h.state == .checkFailed("claude auth status didn't answer in time"))
        #expect(h.runner.calls.map(\.arguments) == [statusArguments])
    }

    @Test func installThatLeavesNothingToFindIsAFailure() async {
        let h = SetupHarness(locator: FakeLocator(.notInstalled))
        await h.setup.check()
        await h.setup.perform(.install)
        #expect(h.state == .installFailed("Claude Code still can't be found after setup"))
        #expect(h.runner.calls.isEmpty)
    }

    @Test func failedInstallKeepsItsReason() async {
        let h = SetupHarness(
            locator: FakeLocator(.notInstalled),
            installer: FakeInstaller { () async throws(InstallError) in throw .notSigned })
        await h.setup.check()
        await h.setup.perform(.install)
        #expect(h.state == .installFailed("the download isn't signed by Anthropic"))
        #expect(h.runner.calls.isEmpty)
    }

    @Test func claudeInstalledAnotherWayEndsAFailedInstall() async {
        let locator = FakeLocator(.notInstalled)
        let h = SetupHarness(
            locator: locator, runner: answering(status: { _ in .finished(status: 1, stdout: loggedOut, stderr: "") }),
            installer: FakeInstaller { () async throws(InstallError) in throw .notSigned })
        await h.setup.check()
        await h.setup.perform(.install)
        #expect(h.state == .installFailed("the download isn't signed by Anthropic"))
        locator.location = .found(claude)
        await h.setup.check()
        #expect(h.state == .notLoggedIn)
    }

    @Test func installTakingTooLongIsCancelled() async throws {
        let h = SetupHarness(
            locator: FakeLocator(.notInstalled), installer: FakeInstaller(answer: FakeInstaller.untilCancelled),
            timing: SetupTiming(statusTimeout: .seconds(10), installTimeout: .milliseconds(50), loginTimeout: .seconds(600)))
        await h.setup.check()
        let install = Task { await h.setup.perform(.install) }
        // Awaited only once cancelled: an installer the deadline misses would wait for good.
        try #require(await eventually { h.installer.cancellations == 1 })
        await install.value
        #expect(h.state == .installFailed("it took longer than 10 minutes"))
        #expect(h.runner.calls.isEmpty)
    }

    @Test func secondSetUpWhileInstallingIsIgnored() async {
        let gate = Gate()
        let h = SetupHarness(locator: FakeLocator(.notInstalled), installer: FakeInstaller { await gate.wait() })
        await h.setup.check()
        let returned = Counter()
        let first = Task { await h.setup.perform(.install); returned.increment() }
        let second = Task { await h.setup.perform(.install); returned.increment() }
        // One of them installs and waits at the gate; the other must return without installing.
        let oneReturnedAtOnce = await eventually { returned.value == 1 }
        gate.open()
        await first.value
        await second.value
        #expect(oneReturnedAtOnce)
        #expect(h.installer.installs == 1)
    }

    // MARK: Login

    @Test func failedLoginShowsClaudesReason() async {
        let h = SetupHarness(runner: answering(login: { _ in
            .finished(
                status: 1, stdout: "Opening browser to sign in…\n",
                stderr: "Login failed: Couldn't save your login. If your Mac's keychain is locked, unlock it and log in again.\n")
        }))
        await h.setup.perform(.logIn)
        #expect(h.state == .loginFailed("Couldn't save your login. If your Mac's keychain is locked, unlock it and log in again"))
        // No check after a failed login.
        #expect(h.runner.calls == [run(loginArguments, .seconds(600))])
    }

    @Test func loginFailingWithoutOutputNamesTheExitCode() async {
        let h = SetupHarness(runner: answering(login: { _ in .finished(status: 3, stdout: "", stderr: "") }))
        await h.setup.perform(.logIn)
        #expect(h.state == .loginFailed("claude auth login exited with code 3"))
    }

    @Test func loginThatCannotStartSaysWhy() async {
        let h = SetupHarness(runner: answering(login: { _ in .launchFailed("Permission denied.") }))
        await h.setup.perform(.logIn)
        #expect(h.state == .loginFailed("Permission denied"))
    }

    @Test func cancelLoginEndsTheProcessAndOffersLoginAgain() async throws {
        let h = SetupHarness(runner: answering(login: FakeCommandRunner.untilCancelled))
        let login = Task { await h.setup.perform(.logIn) }
        try #require(await eventually { h.runner.calls.count == 1 })
        #expect(h.state == .waitingForLogin)
        h.setup.cancelLogin()
        // Awaited only once cancelled: a login the cancel misses would wait for good.
        try #require(await eventually { h.runner.cancellations == 1 })
        await login.value
        #expect(h.state == .notLoggedIn)
        // No check after a cancelled login.
        #expect(h.runner.calls.count == 1)
    }

    @Test func cancelLoginOnlyStopsARunningLogin() async {
        let h = SetupHarness()
        await h.setup.check()
        h.setup.cancelLogin()
        #expect(h.state == .ready(email: "alex@example.com"))
        await h.setup.perform(.logIn)
        #expect(h.runner.cancellations == 0)
        #expect(h.state == .ready(email: "alex@example.com"))
    }

    @Test func loginTimeoutOffersLoginAgain() async {
        let h = SetupHarness(runner: answering(login: { _ in .timedOut }))
        await h.setup.perform(.logIn)
        #expect(h.state == .notLoggedIn)
    }

    @Test func logInWithClaudeGoneOffersSetUp() async {
        let locator = FakeLocator(.found(claude))
        let h = SetupHarness(locator: locator, runner: answering(status: { _ in .finished(status: 1, stdout: loggedOut, stderr: "") }))
        await h.setup.check()
        locator.location = .notInstalled
        await h.setup.perform(.logIn)
        #expect(h.state == .notInstalled)
        #expect(h.runner.calls.map(\.arguments) == [statusArguments])
    }

    @Test(arguments: [
        (ClaudeLocation.notInstalled, ClaudeSetupState.notInstalled),
        (.configuredPathMissing, .configuredPathMissing),
    ])
    func tryAgainAfterAFailedLoginWithClaudeGoneSaysSo(location: ClaudeLocation, expected: ClaudeSetupState) async {
        let locator = FakeLocator(.found(claude))
        let h = SetupHarness(
            locator: locator, runner: answering(login: { _ in .finished(status: 1, stdout: "", stderr: "Login failed: r\n") }))
        await h.setup.perform(.logIn)
        #expect(h.state == .loginFailed("r"))
        locator.location = location
        await h.setup.perform(.logIn)
        #expect(h.state == expected)
        #expect(h.states == [.waitingForLogin, .loginFailed("r"), expected])
        #expect(h.runner.calls.map(\.arguments) == [loginArguments])
    }

    @Test func checksDoNotRunDuringLogin() async throws {
        let gate = Gate()
        let h = SetupHarness(runner: answering(login: { _ in
            await gate.wait()
            return loginSucceeded
        }))
        let login = Task { await h.setup.perform(.logIn) }
        try #require(await eventually { h.runner.calls.count == 1 })
        await h.setup.check()
        await h.setup.perform(.check)
        #expect(h.runner.calls.map(\.arguments) == [loginArguments])
        gate.open()
        await login.value
    }

    @Test func aSecondLogInWhileOneRunsIsIgnored() async {
        let gate = Gate()
        let h = SetupHarness(runner: answering(login: { _ in
            await gate.wait()
            return loginSucceeded
        }))
        let returned = Counter()
        // The second starts while the first still looks for claude, before the line says "Waiting…".
        let first = Task { await h.setup.perform(.logIn); returned.increment() }
        let second = Task { await h.setup.perform(.logIn); returned.increment() }
        let oneReturnedAtOnce = await eventually { returned.value == 1 }
        gate.open()
        await first.value
        await second.value
        #expect(oneReturnedAtOnce)
        #expect(h.runner.calls.map(\.arguments) == [loginArguments, statusArguments])
    }

    @Test func editSettingsIsLeftToTheApp() async {
        let h = SetupHarness(locator: FakeLocator(.configuredPathMissing))
        await h.setup.check()
        await h.setup.perform(.editSettings)
        // Opening config.json is the app's job: no lookup, no process, no new line.
        #expect(h.locator.calls == 1)
        #expect(h.runner.calls.isEmpty)
        #expect(h.installer.installs == 0)
        #expect(h.states == [.configuredPathMissing])
    }

    // MARK: Quitting

    @Test func stopCancelsARunningInstall() async throws {
        let h = SetupHarness(locator: FakeLocator(.notInstalled), installer: FakeInstaller(answer: FakeInstaller.untilCancelled))
        await h.setup.check()
        let install = Task { await h.setup.perform(.install) }
        try #require(await eventually { h.installer.installs == 1 })
        h.setup.stop()
        // Awaited only once cancelled: an installer the stop misses would wait for good.
        try #require(await eventually { h.installer.cancellations == 1 })
        await install.value
        #expect(h.runner.calls.isEmpty)
    }

    @Test func stopCancelsARunningLogin() async throws {
        let h = SetupHarness(runner: answering(login: FakeCommandRunner.untilCancelled))
        let login = Task { await h.setup.perform(.logIn) }
        try #require(await eventually { h.runner.calls.count == 1 })
        h.setup.stop()
        try #require(await eventually { h.runner.cancellations == 1 })
        await login.value
        // Nothing starts after a stop.
        await h.setup.check()
        await h.setup.perform(.check)
        await h.setup.perform(.logIn)
        await h.setup.perform(.install)
        #expect(h.runner.calls.map(\.arguments) == [loginArguments])
        #expect(h.installer.installs == 0)
    }

    @Test func stopDuringTheCheckAfterAnInstallStartsNoLogin() async throws {
        let gate = Gate()
        let locator = FakeLocator(.notInstalled)
        let h = SetupHarness(
            locator: locator,
            runner: answering(status: { _ in
                await gate.wait()
                return .finished(status: 1, stdout: loggedOut, stderr: "")
            }),
            installer: FakeInstaller { locator.location = .found(claude) })
        await h.setup.check()
        let install = Task { await h.setup.perform(.install) }
        try #require(await eventually { h.runner.calls.count == 1 })
        h.setup.stop()
        gate.open()
        await install.value
        #expect(h.runner.calls.map(\.arguments) == [statusArguments])
    }

    // MARK: Rephrase outcomes

    @Test func rephraseOutcomesReachTheStatus() async {
        let h = SetupHarness()
        await h.setup.check()
        h.setup.rephraseFinished(.aborted(.notLoggedIn))
        #expect(h.state == .notLoggedIn)
        #expect(h.states == [.ready(email: "alex@example.com"), .notLoggedIn])
    }
}
