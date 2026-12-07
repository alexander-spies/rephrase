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
    /// Opens config.json, as the menu's "Edit Settings…" does: claudePath needs fixing there.
    case editSettings
}

extension ClaudeSetupState {
    public var menuTitle: String {
        switch self {
        case .checking: "Checking Claude Code…"
        case .ready(let email?): "✓ Claude Code connected (\(email))"
        case .ready(nil): "✓ Claude Code connected"
        case .notInstalled: "⚠ Claude Code isn't installed. Set Up…"
        case .notLoggedIn: "⚠ Claude Code isn't logged in. Log In…"
        case .configuredPathMissing: "⚠ claudePath in config.json points to nothing. Edit Settings…"
        case .configuredPathUntrusted: "⚠ claudePath in config.json isn't signed by Anthropic. Edit Settings…"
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
        case .configuredPathMissing, .configuredPathUntrusted: .editSettings
        case .checking, .ready, .installing, .waitingForLogin: nil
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
/// login succeeds. An install or login failure keeps its reason as long as it still applies.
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

    /// A check that a click asked for: unlike a quiet one, it shows "Checking…" (and the icon
    /// pulses) until its result is in.
    public mutating func checkStarted() {
        guard !isWorking else { return }
        state = .checking
    }

    public mutating func apply(check result: ClaudeCheckResult) {
        guard !isWorking else { return }
        switch result {
        case .ready(let email):
            lastEmail = email
            if loginRejected {
                replaceUnlessLoginFailed(with: .notLoggedIn)
            } else {
                state = .ready(email: email)
            }
        case .failed(let reason):
            // A quiet check that fails must not wipe out what the menu knows already.
            switch state {
            case .checking, .checkFailed: state = .checkFailed(reason)
            default: break
            }
        case .notInstalled: replaceUnlessFailed(with: .notInstalled)
        case .notLoggedIn: replaceUnlessLoginFailed(with: .notLoggedIn)
        case .configuredPathMissing: replaceUnlessFailed(with: .configuredPathMissing)
        case .configuredPathUntrusted: replaceUnlessFailed(with: .configuredPathUntrusted)
        }
    }

    /// What the lookup found when a click (Log In…, Try Again…) asked for it. Unlike a quiet check
    /// it replaces an install or login failure as well: the user tried again, and the old reason
    /// no longer says what's wrong. A remembered rejected login still keeps "connected" away.
    public mutating func apply(lookupAfterClick result: ClaudeCheckResult) {
        guard !isWorking else { return }
        switch result {
        case .ready(let email):
            lastEmail = email
            state = loginRejected ? .notLoggedIn : .ready(email: email)
        case .failed(let reason): state = .checkFailed(reason)
        case .notInstalled: state = .notInstalled
        case .notLoggedIn: state = .notLoggedIn
        case .configuredPathMissing: state = .configuredPathMissing
        case .configuredPathUntrusted: state = .configuredPathUntrusted
        }
    }

    public mutating func apply(rephrase outcome: RunOutcome) {
        // The line stays as it is while Rephrase installs or logs in, but the rejection counts:
        // stale credentials must not turn into "connected" once the login is over.
        if case .aborted(.notLoggedIn) = outcome { loginRejected = true }
        guard !isWorking else { return }
        switch outcome {
        case .aborted(.notLoggedIn):
            replaceUnlessFailed(with: .notLoggedIn)
        case .aborted(.claudeNotFound):
            replaceUnlessFailed(with: .notInstalled)
        case .aborted(.claudePathMissing):
            replaceUnlessFailed(with: .configuredPathMissing)
        case .aborted(.claudeUntrusted):
            replaceUnlessFailed(with: .configuredPathUntrusted)
        case .replaced, .resultHeld:
            loginRejected = false
            if state == .notLoggedIn { state = .ready(email: lastEmail) }
        case .ignoredBusy, .cancelled, .aborted:
            break
        }
    }

    public mutating func installStarted() { state = .installing }

    public mutating func installFailed(_ reason: String) { state = .installFailed(reason) }

    /// The installation went through. The check that follows decides whether a login is needed,
    /// and the line says "Checking…" until it has.
    public mutating func installSucceeded() { state = .checking }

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

    /// An install or login failure keeps its reason until a check finds Claude Code ready (and
    /// no rejected login is remembered) or the user tries again. Neither a quiet check nor a
    /// rephrase outcome may replace it with a vaguer line.
    private mutating func replaceUnlessFailed(with new: ClaudeSetupState) {
        switch state {
        case .installFailed, .loginFailed: break
        default: state = new
        }
    }

    /// For a check that found Claude Code without a login: a failed install's reason no longer
    /// applies then (it got installed some other way), a failed login's still does.
    private mutating func replaceUnlessLoginFailed(with new: ClaudeSetupState) {
        if case .loginFailed = state { return }
        state = new
    }

    /// One short line out of whatever a failed command printed, for the menu.
    public static func reason(from output: String) -> String {
        let text = ResponseCleaner.withoutControls(withoutEscapeSequences(output))
        var line = text.components(separatedBy: .newlines)
            .last { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        line = line.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("Login failed: ") { line.removeFirst("Login failed: ".count) }
        line = withoutTrailingPeriods(line.trimmingCharacters(in: .whitespaces))
        return capped(line)
    }

    /// At most 200 characters, without trailing periods or spaces: a cut can land right behind one.
    static func capped(_ reason: String) -> String {
        withoutTrailingPeriods(String(reason.prefix(maxReasonLength)))
    }

    private static let maxReasonLength = 200

    private static func withoutTrailingPeriods(_ text: String) -> String {
        var text = text
        while let last = text.last, last == "." || last.isWhitespace { text.removeLast() }
        return text
    }

    /// Removes CSI (ESC [ ... final byte) and OSC (ESC ] ... BEL or ESC \) sequences with
    /// their bodies; stripping only the control characters would leave `[31m` behind. An
    /// unterminated sequence ends at the next line break or invalid byte.
    private static func withoutEscapeSequences(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var kept = String.UnicodeScalarView()
        var i = 0
        while i < scalars.count {
            guard scalars[i].value == 0x1B, i + 1 < scalars.count else {
                kept.append(scalars[i])
                i += 1
                continue
            }
            switch scalars[i + 1].value {
            case 0x5B:  // [
                i += 2
                while i < scalars.count, (0x20...0x3F).contains(scalars[i].value) { i += 1 }
                if i < scalars.count, (0x40...0x7E).contains(scalars[i].value) { i += 1 }
            case 0x5D:  // ]
                i += 2
                while i < scalars.count {
                    let value = scalars[i].value
                    if value == 0x0A { break }
                    if value == 0x07 { i += 1; break }
                    if value == 0x1B, i + 1 < scalars.count, scalars[i + 1].value == 0x5C { i += 2; break }
                    i += 1
                }
            default:
                kept.append(scalars[i])  // a lone ESC; withoutControls drops it
                i += 1
            }
        }
        return String(kept)
    }
}
