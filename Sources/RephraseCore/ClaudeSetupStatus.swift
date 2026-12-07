import Foundation

/// What the top line of the menu says about Claude Code.
public enum ClaudeSetupState: Equatable, Sendable {
    case checking
    case ready(email: String?)
    case notInstalled
    case notLoggedIn
    case configuredPathMissing
    case configuredPathUntrusted
    case checkFailed(String)
    case installing
    case waitingForLogin
    case installFailed(String)
    case loginFailed(String)
}

/// What a local check of Claude Code found.
public enum ClaudeCheckResult: Equatable, Sendable {
    case ready(email: String?)
    case notInstalled
    case notLoggedIn
    case configuredPathMissing
    case configuredPathUntrusted
    case failed(String)
}

public enum LoginResult: Equatable, Sendable {
    case succeeded
    case failed(String)
    /// The user cancelled, or the browser login timed out.
    case gaveUp
}

/// What clicking the status line does.
public enum SetupAction: Equatable, Sendable {
    case install, logIn, check
}

extension ClaudeSetupState {
    public var menuTitle: String {
        switch self {
        case .checking: "Checking Claude Code…"
        case .ready(let email?): "✓ Claude Code connected (\(email))"
        case .ready(nil): "✓ Claude Code connected"
        case .notInstalled: "⚠ Claude Code isn't installed. Set Up…"
        case .notLoggedIn: "⚠ Claude Code isn't logged in. Log In…"
        case .configuredPathMissing: "⚠ claudePath in config.json points to nothing"
        case .configuredPathUntrusted: "⚠ claudePath in config.json isn't signed by Anthropic"
        case .checkFailed(let reason): "⚠ Couldn't check Claude Code: \(reason). Try Again…"
        case .installing: "Installing Claude Code…"
        case .waitingForLogin: "Waiting for login in your browser…"
        case .installFailed(let reason): "⚠ Couldn't install Claude Code: \(reason). Try Again…"
        case .loginFailed(let reason): "⚠ Couldn't log in: \(reason). Try Again…"
        }
    }

    /// What clicking the line does; nil when the line is only information.
    public var action: SetupAction? {
        switch self {
        case .notInstalled, .installFailed: .install
        case .notLoggedIn, .loginFailed: .logIn
        case .checkFailed: .check
        case .checking, .ready, .configuredPathMissing, .configuredPathUntrusted, .installing, .waitingForLogin: nil
        }
    }

    /// A menu item to stop waiting for the browser login.
    public var offersCancelLogin: Bool { self == .waitingForLogin }

    /// A menu item that opens the install guide, for when the installation itself failed.
    public var offersInstallGuide: Bool {
        if case .installFailed = self { true } else { false }
    }
}

/// Pure state machine behind the status line at the top of the menu. A coordinator feeds it
/// check results, rephrase outcomes and install or login events. While Rephrase installs or
/// waits for a login nothing else may change the line. A rephrase that Claude rejected for
/// its login outranks a local check that still finds credentials, until a rephrase works or a
/// login succeeds.
public struct ClaudeSetupStatus: Equatable, Sendable {
    public private(set) var state: ClaudeSetupState = .checking
    /// A rephrase ran into a login that Claude refused although the local check was fine.
    private var loginRejected = false
    private var lastEmail: String?

    public init() {}

    /// The line shows that something is going on.
    public var pulses: Bool {
        switch state {
        case .checking, .installing, .waitingForLogin: true
        default: false
        }
    }

    /// Rephrase itself is installing or logging in.
    public var isWorking: Bool {
        switch state {
        case .installing, .waitingForLogin: true
        default: false
        }
    }

    public mutating func apply(check result: ClaudeCheckResult) {
        guard !isWorking else { return }
        switch result {
        case .ready(let email):
            lastEmail = email
            state = loginRejected ? .notLoggedIn : .ready(email: email)
        case .failed(let reason):
            // A quiet check that fails must not wipe out what the menu knows already.
            switch state {
            case .checking, .checkFailed: state = .checkFailed(reason)
            default: break
            }
        case .notInstalled: replaceUnlessFailed(with: .notInstalled)
        case .notLoggedIn: replaceUnlessFailed(with: .notLoggedIn)
        case .configuredPathMissing: replaceUnlessFailed(with: .configuredPathMissing)
        case .configuredPathUntrusted: replaceUnlessFailed(with: .configuredPathUntrusted)
        }
    }

    public mutating func apply(rephrase outcome: RunOutcome) {
        guard !isWorking else { return }
        switch outcome {
        case .aborted(.notLoggedIn):
            loginRejected = true
            state = .notLoggedIn
        case .aborted(.claudeNotFound):
            state = .notInstalled
        case .aborted(.claudePathMissing):
            state = .configuredPathMissing
        case .aborted(.claudeUntrusted):
            state = .configuredPathUntrusted
        case .replaced, .resultHeld:
            loginRejected = false
            if state == .notLoggedIn { state = .ready(email: lastEmail) }
        case .ignoredBusy, .aborted:
            break
        }
    }

    public mutating func installStarted() { state = .installing }

    public mutating func installFailed(_ reason: String) { state = .installFailed(reason) }

    public mutating func loginStarted() { state = .waitingForLogin }

    public mutating func loginEnded(_ result: LoginResult) {
        switch result {
        case .succeeded:
            loginRejected = false
            state = .checking
        case .failed(let reason):
            state = .loginFailed(reason)
        case .gaveUp:
            state = .notLoggedIn
        }
    }

    /// An install or login failure keeps its reason until a check finds Claude Code ready or
    /// the user tries again.
    private mutating func replaceUnlessFailed(with new: ClaudeSetupState) {
        switch state {
        case .installFailed, .loginFailed: break
        default: state = new
        }
    }

    /// One short line out of whatever a failed command printed, for the menu.
    public static func reason(from output: String) -> String {
        let lines = ResponseCleaner.withoutControls(output).components(separatedBy: .newlines)
        var line = lines.last { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        line = line.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("Login failed: ") { line.removeFirst("Login failed: ".count) }
        line = line.trimmingCharacters(in: .whitespaces)
        while line.hasSuffix(".") { line.removeLast() }
        line = line.trimmingCharacters(in: .whitespaces)
        return String(line.prefix(200))
    }
}
