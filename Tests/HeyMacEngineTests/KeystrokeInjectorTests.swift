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
        send: { sent.append($0) }
    )

    #expect(!completed)
    #expect(sent == [.character("a")])
}
