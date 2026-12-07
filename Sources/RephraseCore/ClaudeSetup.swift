import Foundation

/// Time limits for the setup steps.
public struct SetupTiming: Sendable {
    public var statusTimeout: Duration
    public var installTimeout: Duration
    public var loginTimeout: Duration

    public init(statusTimeout: Duration, installTimeout: Duration, loginTimeout: Duration) {
        self.statusTimeout = statusTimeout
        self.installTimeout = installTimeout
        self.loginTimeout = loginTimeout
    }

    public static let standard = SetupTiming(
        statusTimeout: .seconds(10), installTimeout: .seconds(600), loginTimeout: .seconds(600))
}

/// Runs what the status line at the top of the menu stands for: the check of Claude Code, the
/// installation followed by the browser login if Claude Code has none, and stopping that login.
/// It feeds each event to `ClaudeSetupStatus`, which decides what the line says.
///
/// Calls may overlap (menu clicks, the menu opening again): only one install or login runs at a
/// time, no check starts beside them, and only one check's result counts. A check that an install
/// or login made obsolete may still be waiting for its answer while the next one runs.
@MainActor
public final class ClaudeSetup {
    public private(set) var status = ClaudeSetupStatus() {
        didSet { if status != oldValue { onChange?(status) } }
    }

    /// Called after every change of `status`.
    public var onChange: ((ClaudeSetupStatus) -> Void)?

    private let locate: @Sendable () -> ClaudeLocation
    private let runner: any CommandRunning
    private let installer: any ClaudeInstalling
    private let timing: SetupTiming

    /// An install or login runs, from the click on: before a login, `status.isWorking` stays false
    /// until the lookup for `claude` is back, and that takes a moment.
    private var isSettingUp = false
    /// The check whose result still counts, if one runs. An install or login drops it: what it
    /// finds predates them, and it must not keep their own check from running.
    private var runningCheck: Int?
    private var checksStarted = 0
    private var installTask: Task<InstallError?, Never>?
    private var loginTask: Task<ProcessOutcome, Never>?
    /// Rephrase quits: nothing starts any more.
    private var isStopped = false

    public init(
        locate: @escaping @Sendable () -> ClaudeLocation, runner: any CommandRunning, installer: any ClaudeInstalling,
        timing: SetupTiming = .standard
    ) {
        self.locate = locate
        self.runner = runner
        self.installer = installer
        self.timing = timing
    }

    /// Looks for `claude` and asks it about the login. Spends no tokens: `auth status` is local.
    /// Does nothing while an install or login runs, while another check does, or after `stop()`.
    public func check() async {
        guard !isStopped, !isSettingUp, runningCheck == nil else { return }
        checksStarted += 1
        let id = checksStarted
        runningCheck = id
        let result = await checkResult(at: find())
        guard runningCheck == id else { return }
        runningCheck = nil
        status.apply(check: result)
    }

    /// Install and log in are ignored while one of them runs. `.editSettings` is the app's to
    /// carry out (it opens config.json) and does nothing here.
    public func perform(_ action: SetupAction) async {
        guard !isStopped else { return }
        switch action {
        case .check:
            guard !isSettingUp else { return }
            // A click wants to see that something happens. Should a quiet check already be under
            // way, `check()` returns at once, and that check's answer replaces "Checking…".
            status.checkStarted()
            await check()
        case .install, .logIn:
            guard !isSettingUp else { return }
            isSettingUp = true
            runningCheck = nil
            let loggedIn = if action == .install { await installThenLogIn() } else { await logIn() }
            isSettingUp = false
            if loggedIn { await check() }
        case .editSettings:
            break
        }
    }

    /// Stops the browser login, if one runs; the line goes back to "Log In…".
    public func cancelLogin() {
        loginTask?.cancel()
    }

    /// For when Rephrase quits: stops a running install or login, so that neither the download
    /// nor `claude` outlives it, and starts nothing after that.
    public func stop() {
        isStopped = true
        installTask?.cancel()
        loginTask?.cancel()
    }

    public func rephraseFinished(_ outcome: RunOutcome) {
        status.apply(rephrase: outcome)
    }

    // MARK: Steps

    /// Returns whether a login followed the install and succeeded.
    private func installThenLogIn() async -> Bool {
        status.installStarted()
        let task = Task { [installer, deadline = timing.installTimeout] in
            await Self.install(with: installer, deadline: deadline)
        }
        installTask = task
        let failure = await task.value
        installTask = nil
        if let failure {
            status.installFailed(failure.reason)
            return false
        }
        let location = await find()
        guard case .found(let claude) = location else {
            // The line still says "Installing…", which no check result may replace.
            status.installFailed("Claude Code still can't be found after setup")
            return false
        }
        status.installSucceeded()
        let result = await checkResult(at: location)
        // A login Claude Code already has stays as it is: only a click on "Log In…" replaces it.
        guard result == .notLoggedIn else {
            status.apply(check: result)
            return false
        }
        return await logIn(with: claude)
    }

    /// Returns whether the login succeeded.
    private func logIn() async -> Bool {
        let location = await find()
        guard case .found(let claude) = location else {
            // A click asked for this, so it replaces a failure that a quiet check would keep.
            status.apply(lookupAfterClick: await checkResult(at: location))
            return false
        }
        return await logIn(with: claude)
    }

    /// Runs the browser login with the `claude` just found; returns whether it succeeded.
    private func logIn(with claude: URL) async -> Bool {
        guard !isStopped else { return false }
        let (runner, timeout) = (runner, timing.loginTimeout)
        let task = Task {
            await runner.run(claude, arguments: ["auth", "login", "--claudeai"], workingDirectory: nil, timeout: timeout)
        }
        // Set before the line says "Waiting…", so that Cancel Login always finds it.
        loginTask = task
        status.loginStarted()
        let outcome = await task.value
        loginTask = nil
        let result = Self.loginResult(from: outcome)
        status.loginEnded(result)
        return result == .succeeded
    }

    /// For a found `claude`, its answer to `auth status`.
    private func checkResult(at location: ClaudeLocation) async -> ClaudeCheckResult {
        switch location {
        case .found(let claude):
            let outcome = await runner.run(
                claude, arguments: ["auth", "status", "--json"], workingDirectory: nil, timeout: timing.statusTimeout)
            return Self.checkResult(from: outcome)
        case .notInstalled: return .notInstalled
        case .configuredPathMissing: return .configuredPathMissing
        case .configuredPathUntrusted: return .configuredPathUntrusted
        }
    }

    /// Off the main actor: `locate` checks the signature of a large binary, which takes up to a second.
    @concurrent
    private nonisolated func find() async -> ClaudeLocation {
        locate()
    }

    /// Cancels the installation once `deadline` has passed, and waits until it has stopped, so
    /// that no second one can start beside it. The deadline names the cause: whatever the
    /// cancelled installer throws then is only a consequence.
    private static func install(with installer: any ClaudeInstalling, deadline: Duration) async -> InstallError? {
        await withTaskGroup(of: InstallError?.self) { group in
            group.addTask {
                do throws(InstallError) {
                    try await installer.install()
                    return nil
                } catch {
                    return error
                }
            }
            group.addTask {
                try? await Task.sleep(for: deadline)
                return .timedOut
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    // MARK: Outcomes

    private static func checkResult(from outcome: ProcessOutcome) -> ClaudeCheckResult {
        switch outcome {
        case .finished(_, let stdout, let stderr):
            // Logged out exits with 1, and still answers.
            guard let auth = ClaudeAuthStatus.parse(stdout) else {
                return .failed(reason(from: stderr, else: "claude auth status gave an unexpected answer"))
            }
            return auth.loggedIn ? .ready(email: auth.email) : .notLoggedIn
        case .launchFailed(let message):
            return .failed(reason(from: message, else: "claude auth status couldn't start"))
        case .timedOut:
            return .failed("claude auth status didn't answer in time")
        case .cancelled:
            return .failed("the check was cancelled")
        }
    }

    private static func loginResult(from outcome: ProcessOutcome) -> LoginResult {
        switch outcome {
        case .finished(status: 0, _, _):
            .succeeded
        case .finished(let code, let stdout, let stderr):
            .failed(reason(from: stderr, stdout, else: "claude auth login exited with code \(code)"))
        case .launchFailed(let message):
            .failed(reason(from: message, else: "claude auth login couldn't start"))
        case .timedOut, .cancelled:
            .gaveUp
        }
    }

    /// One line from the first output that has one, else `fallback`: the menu never reads
    /// "Couldn't log in: . Try Again…".
    private static func reason(from outputs: String..., else fallback: String) -> String {
        outputs.lazy.map(ClaudeSetupStatus.reason(from:)).first { !$0.isEmpty } ?? fallback
    }
}
