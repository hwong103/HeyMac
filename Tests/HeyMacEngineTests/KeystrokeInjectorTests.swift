import Testing
@testable import HeyMacEngine

@Test func stopsBeforeSendingMoreCharactersOrReturnAfterUnlock() throws {
    let presses = KeystrokeInjector.presses(for: "ab")
    var checks = 0
    var sent: [KeystrokeInjector.Press] = []

    let completed = KeystrokeInjector.performSequence(
        presses,
        shouldContinue: {
            checks += 1
            return checks == 1
        },
        send: { sent.append($0); return true }
    )

    #expect(!completed)
    #expect(sent == [.character("a")])
}

@Test func aUnlockBetweenPressSelectionAndEventDispatchSuppressesThePasswordEvent() {
    var posted = false

    let didPost = KeystrokeInjector.postSensitiveEvent(
        shouldContinue: { false },
        post: { posted = true }
    )

    #expect(!didPost)
    #expect(!posted)
}

@Test func passwordTextIsOnlyAttachedToKeyDownEvents() {
    #expect(KeystrokeInjector.events(for: .character("a")) == [
        .keyDown(0, unicode: [97]),
        .keyUp(0)
    ])
}
