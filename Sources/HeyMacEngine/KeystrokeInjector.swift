import Foundation
import ApplicationServices
import CoreGraphics
import HeyMacCore

public enum KeystrokeError: Error {
    case accessibilityNotGranted
    case eventCreationFailed
}

/// Types a password into the lock screen by posting synthetic key events at the HID tap
/// (the level that reaches the secure text field), then presses Return.
public final class KeystrokeInjector: PasswordTyping {
    public init() {}

    public static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    /// One key press: what to send and whether to wait after releasing it.
    enum Press: Equatable {
        case character(String)
        case returnKey
    }

    private static let returnKey: CGKeyCode = 0x24
    private static let settle: TimeInterval = 0.012

    public func typeAndReturn(_ text: String, shouldContinue: () -> Bool) throws -> Bool {
        guard Self.isAccessibilityTrusted() else { throw KeystrokeError.accessibilityNotGranted }
        let source = CGEventSource(stateID: .hidSystemState)
        return try Self.performSequence(Self.presses(for: text), shouldContinue: shouldContinue) { press in
            try Self.send(press, source: source)
        }
    }

    /// The whole sequence: every character, then Return (which needs no trailing wait).
    static func presses(for text: String) -> [Press] {
        text.map { .character(String($0)) } + [.returnKey]
    }

    /// Checks immediately before each character and Return, stopping the remaining
    /// sequence as soon as macOS reports that the lock screen is no longer active.
    static func performSequence(
        _ presses: [Press], shouldContinue: () -> Bool, send: (Press) throws -> Void
    ) rethrows -> Bool {
        for press in presses {
            guard shouldContinue() else { return false }
            try send(press)
        }
        return true
    }

    private static func send(_ press: Press, source: CGEventSource?) throws {
        let virtualKey: CGKeyCode
        let unicode: [UInt16]?
        let waitAfterRelease: Bool
        switch press {
        case .character(let character):
            virtualKey = 0
            unicode = Array(character.utf16)
            waitAfterRelease = true
        case .returnKey:
            virtualKey = returnKey
            unicode = nil
            waitAfterRelease = false
        }
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: false)
        else { throw KeystrokeError.eventCreationFailed }

        if let unicode {
            unicode.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                for event in [down, up] {
                    event.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: base)
                }
            }
        }
        down.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: settle)
        up.post(tap: .cghidEventTap)
        if waitAfterRelease { Thread.sleep(forTimeInterval: settle) }
    }
}
