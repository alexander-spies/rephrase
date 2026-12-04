/// What the pointer HUD shows.
public enum HUDContent: Equatable, Sendable {
    case hidden
    case working
    case notice(String)
}

/// Pure state machine behind the pointer HUD. A notice that arrives during a run survives the
/// end of that run, because the flow reports problems before it clears its busy state.
public struct HUDState: Sendable {
    public private(set) var content: HUDContent = .hidden

    public init() {}

    public mutating func runStarted() { content = .working }

    public mutating func noticeArrived(_ text: String) { content = .notice(text) }

    public mutating func runEnded() {
        if content == .working { content = .hidden }
    }

    public mutating func noticeExpired() {
        if case .notice = content { content = .hidden }
    }
}
