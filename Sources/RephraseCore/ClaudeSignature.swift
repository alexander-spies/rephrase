import Foundation
import Security

/// Rephrase holds the Accessibility permission, and a child process acts with it. Every place
/// `claude` is found can be written without admin rights, so only Anthropic's signature counts.
public enum ClaudeSignature {
    /// Developer ID, team Anthropic PBC.
    private static let requirement = #"anchor apple generic and certificate leaf[subject.OU] = "Q6L2SF6YDW""#

    public static func isAnthropic(_ url: URL) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(Self.requirement as CFString, [], &requirement) == errSecSuccess
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }
}
