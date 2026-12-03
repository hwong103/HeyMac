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

    enum KeyboardEvent: Equatable {
        case keyDown(CGKeyCode, unicode: [UInt16]?)
        case keyUp(CGKeyCode)
    }

    private static let returnKey: CGKeyCode = 0x24
    private static let settle: TimeInterval = 0.012

    public func typeAndReturn(_ text: String, shouldContinue: () -> Bool) throws -> Bool {
        guard Self.isAccessibilityTrusted() else { throw KeystrokeError.accessibilityNotGranted }
        let source = CGEventSource(stateID: .hidSystemState)
        return try Self.performSequence(Self.presses(for: text), shouldContinue: shouldContinue) { press in
            try Self.send(press, source: source, shouldContinue: shouldContinue)
        }
    }

    /// The whole sequence: every character, then Return (which needs no trailing wait).
    static func presses(for text: String) -> [Press] {
        text.map { .character(String($0)) } + [.returnKey]
    }

    static func events(for press: Press) -> [KeyboardEvent] {
        switch press {
        case .character(let character):
            [.keyDown(0, unicode: Array(character.utf16)), .keyUp(0)]
        case .returnKey:
            [.keyDown(returnKey, unicode: nil), .keyUp(returnKey)]
        }
    }

    /// Checks immediately before each character and Return, stopping the remaining
    /// sequence as soon as macOS reports that the lock screen is no longer active.
    static func performSequence(
        _ presses: [Press], shouldContinue: () -> Bool, send: (Press) throws -> Bool
    ) rethrows -> Bool {
        for press in presses {
            guard shouldContinue() else { return false }
            guard try send(press) else { return false }
        }
        return true
    }

    /// Posts an event carrying password text only if the lock is still active at the
    /// dispatch boundary. The second check closes the time spent creating CGEvents.
    @discardableResult
    static func postSensitiveEvent(shouldContinue: () -> Bool, post: () -> Void) -> Bool {
        guard shouldContinue() else { return false }
        post()
        return true
    }

    private static func send(
        _ press: Press, source: CGEventSource?, shouldContinue: () -> Bool
    ) throws -> Bool {
        let events = Self.events(for: press)
        guard case .keyDown(let virtualKey, let unicode) = events[0],
              case .keyUp(let releaseKey) = events[1],
              let down = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: releaseKey, keyDown: false)
        else { throw KeystrokeError.eventCreationFailed }

        let waitAfterRelease: Bool
        if case .character = press { waitAfterRelease = true } else { waitAfterRelease = false }

        if let unicode {
            unicode.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                down.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: base)
            }
        }
        guard Self.postSensitiveEvent(shouldContinue: shouldContinue, post: {
            down.post(tap: .cghidEventTap)
        }) else { return false }
        Thread.sleep(forTimeInterval: settle)
        // Key-up releases the key but carries no Unicode payload, so it cannot type
        // password text if Touch ID unlocks during the key-down settle interval.
        up.post(tap: .cghidEventTap)
        if waitAfterRelease { Thread.sleep(forTimeInterval: settle) }
        return true
    }
}
