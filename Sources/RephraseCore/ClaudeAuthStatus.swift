import Foundation

/// What `claude auth status --json` says about the login. Whether the user is logged in and the
/// account's email come from here and nowhere else.
public struct ClaudeAuthStatus: Equatable, Sendable {
    public var loggedIn: Bool
    public var email: String?

    public init(loggedIn: Bool, email: String?) {
        self.loggedIn = loggedIn
        self.email = email
    }

    /// `nil` when the output isn't a JSON object with a boolean `loggedIn`: an error message, or a
    /// shape this reader doesn't know, must not pass for either answer. An empty email counts as none.
    public static func parse(_ output: String) -> ClaudeAuthStatus? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(output.utf8)),
              let dict = object as? [String: Any],
              // A JSON number bridges to NSNumber like a boolean does; only a real boolean counts.
              let flag = dict["loggedIn"] as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID()
        else { return nil }
        let email = (dict["email"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return ClaudeAuthStatus(loggedIn: flag.boolValue, email: email)
    }
}
