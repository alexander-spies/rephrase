import Carbon.HIToolbox
import Foundation

public struct Modifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let control = Modifiers(rawValue: 1 << 0)
    public static let option = Modifiers(rawValue: 1 << 1)
    public static let command = Modifiers(rawValue: 1 << 2)
    public static let shift = Modifiers(rawValue: 1 << 3)
}

public enum HotkeyParseError: Error, Equatable {
    case noModifier
    case unknownKey(String)
    case reserved
    case empty
}

public struct HotkeySpec: Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: Modifiers

    public init(keyCode: UInt32, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    private static let modifierNames: [String: Modifiers] = [
        "ctrl": .control, "control": .control,
        "opt": .option, "option": .option, "alt": .option,
        "cmd": .command, "command": .command,
        "shift": .shift,
    ]

    private static let keyCodes: [String: UInt32] = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D,
        "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H,
        "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
        "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P,
        "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
        "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
        "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3,
        "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7,
        "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "space": kVK_Space,
    ].mapValues { UInt32($0) }

    private static let reserved = [
        HotkeySpec(keyCode: UInt32(kVK_ANSI_C), modifiers: .command),
        HotkeySpec(keyCode: UInt32(kVK_ANSI_V), modifiers: .command),
    ]

    /// Menu rendering, e.g. "⌃⌥K": modifier symbols in Apple's order ⌃⌥⇧⌘, then the key.
    public var displayString: String {
        let symbols: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let prefix = symbols.filter { modifiers.contains($0.0) }.map(\.1).joined()
        let name = Self.keyCodes.first { $0.value == keyCode }?.key
        let key = switch name {
        case "space": "Space"
        case let name?: name.uppercased()
        case nil: "#\(keyCode)"
        }
        return prefix + key
    }

    /// The menu's shortcut line. A shortcut that couldn't be registered must not look active.
    public func menuTitle(registered: Bool) -> String {
        "Shortcut: \(displayString)" + (registered ? "" : " (unavailable)")
    }

    public static func parse(_ text: String) throws(HotkeyParseError) -> HotkeySpec {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { throw .empty }

        let parts = trimmed.split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let keyName = parts[parts.count - 1]
        var modifiers: Modifiers = []
        for name in parts.dropLast() {
            guard let modifier = modifierNames[name] else { throw .unknownKey(name) }
            modifiers.insert(modifier)
        }
        // Shift alone only changes the typed character: shift+a would swallow every capital A.
        guard !modifiers.subtracting(.shift).isEmpty else { throw .noModifier }
        guard let keyCode = keyCodes[keyName] else { throw .unknownKey(keyName) }
        let spec = HotkeySpec(keyCode: keyCode, modifiers: modifiers)
        // The flow sends ⌘C and ⌘V itself; as the hotkey they would trigger Rephrase instead.
        guard !reserved.contains(spec) else { throw .reserved }
        return spec
    }
}

public struct RephraseConfig: Equatable, Sendable {
    public var claudePath: String?
    public var model: String
    public var timeoutSeconds: Double
    public var hotkey: HotkeySpec

    public init(claudePath: String?, model: String, timeoutSeconds: Double, hotkey: HotkeySpec) {
        self.claudePath = claudePath
        self.model = model
        self.timeoutSeconds = timeoutSeconds
        self.hotkey = hotkey
    }

    public static let defaultHotkeyText = "ctrl+option+k"
    private static let maxTimeoutSeconds: Double = 600

    public static let `default` = RephraseConfig(
        claudePath: nil,
        model: "sonnet",
        timeoutSeconds: 30,
        hotkey: try! HotkeySpec.parse(defaultHotkeyText)
    )

    /// Loads the configuration; each invalid field falls back to its own default.
    /// `warning` is the bare detail without a final period; `Notice.configWarning` adds the rest.
    public static func load(from url: URL) -> (config: RephraseConfig, warning: String?) {
        guard FileManager.default.fileExists(atPath: url.path) else { return (.default, nil) }

        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        } catch {
            return (.default, "not valid JSON")
        }
        guard let dict = object as? [String: Any] else {
            return (.default, "must contain a JSON object")
        }

        var config = RephraseConfig.default
        var warnings: [String] = []

        if let value = dict["claudePath"] {
            if let path = value as? String, !path.isEmpty {
                config.claudePath = path
            } else {
                warnings.append("claudePath is invalid (expected: text)")
            }
        }
        if let value = dict["model"] {
            if let model = value as? String, !model.isEmpty {
                config.model = model
            } else {
                warnings.append("model is invalid (expected: text)")
            }
        }
        if let value = dict["timeoutSeconds"] {
            // The upper bound keeps `Duration.seconds(_:)` from trapping on huge values.
            if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
               number.doubleValue > 0, number.doubleValue <= maxTimeoutSeconds {
                config.timeoutSeconds = number.doubleValue
            } else {
                warnings.append("timeoutSeconds is invalid (expected: a number above 0 and at most 600)")
            }
        }
        if let value = dict["hotkey"] {
            if let text = value as? String, let spec = try? HotkeySpec.parse(text) {
                config.hotkey = spec
            } else {
                warnings.append("hotkey is invalid (example: ctrl+option+k)")
            }
        }

        return (config, warnings.isEmpty ? nil : warnings.joined(separator: "; "))
    }
}
