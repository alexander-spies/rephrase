import Foundation

/// Wraps an accessibility element reference (AXUIElement) and compares it with `CFEqual`.
public struct ElementToken: Equatable {
    let ref: AnyObject

    public init(_ ref: AnyObject) {
        self.ref = ref
    }

    public static func == (lhs: ElementToken, rhs: ElementToken) -> Bool {
        CFEqual(lhs.ref as CFTypeRef, rhs.ref as CFTypeRef)
    }
}

/// Where the user was when the hotkey fired (or when we are about to paste).
public struct TargetSnapshot: Equatable {
    public var processID: Int32
    public var window: ElementToken?
    public var focusedElement: ElementToken?

    public init(processID: Int32, window: ElementToken?, focusedElement: ElementToken?) {
        self.processID = processID
        self.window = window
        self.focusedElement = focusedElement
    }
}

public enum TargetGuard {
    /// A different process always blocks. Window and focused element block only if both sides
    /// are known and differ. A missing snapshot allows pasting (deliberately lenient).
    public static func allowsPaste(from start: TargetSnapshot?, to now: TargetSnapshot?) -> Bool {
        guard let start, let now else { return true }
        guard start.processID == now.processID else { return false }
        return !differ(start.window, now.window) && !differ(start.focusedElement, now.focusedElement)
    }

    private static func differ(_ a: ElementToken?, _ b: ElementToken?) -> Bool {
        guard let a, let b else { return false }
        return a != b
    }
}
