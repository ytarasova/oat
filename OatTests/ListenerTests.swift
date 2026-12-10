import Speech
import Testing
@testable import Oat

private struct Busy: Error {}

/// Stands in for the phone: its answers to the permission questions, whether it can recognise on the phone, and a
/// recogniser a test speaks through. No microphone is used.
@MainActor private final class Phone {
    var microphone = true
    var speech = SFSpeechRecognizerAuthorizationStatus.authorized
    var onDevice = true
    var startFails = false
    /// Runs while the microphone question is open, as a person tapping again before answering does.
    var whileAsking: () async -> Void = {}
    private(set) var started = 0
    private(set) var released = 0
    /// One recogniser per start, oldest first.
    private var recognisers: [(Listener.Heard) -> Void] = []

    func listener() -> Listener {
        Listener(microphone: { await self.whileAsking(); return self.microphone }, speech: { self.speech }, onDevice: { self.onDevice },
                 record: { hear in
                     if self.startFails { throw Busy() }
                     self.started += 1
                     self.recognisers.append(hear)
                     return { self.released += 1 }
                 })
    }

    /// The newest recogniser says `heard`, or the one from start number `start`.
    func say(_ heard: Listener.Heard, start: Int? = nil) {
        guard !recognisers.isEmpty else { return }
        recognisers[(start ?? recognisers.count) - 1](heard)
    }
}

@MainActor @Test func wordsArriveInOrderAndTheLastStayAfterStop() async {
    let phone = Phone(), listener = phone.listener()
    await listener.start()
    #expect(listener.isListening)
    for words in ["two", "two eggs", "two eggs and toast"] {
        phone.say(.words(words))
        #expect(listener.words == words)
    }
    listener.stop()
    #expect(!listener.isListening)
    #expect(listener.words == "two eggs and toast")
    #expect(listener.message == nil)
    #expect(phone.released == 1)
    phone.say(.words("late words"))  // the recogniser answering after stop changes nothing
    #expect(listener.words == "two eggs and toast")
}

@MainActor @Test func theRecogniserEndingOnItsOwnKeepsTheWords() async {
    let phone = Phone(), listener = phone.listener()
    await listener.start()
    phone.say(.words("a coffee"))
    phone.say(.ended)
    #expect(!listener.isListening)
    #expect(listener.words == "a coffee")
    #expect(listener.message == nil)
    #expect(phone.released == 1)
}

@MainActor @Test func eachRefusalGivesItsMessageAndListensToNothing() async {
    let refusals: [(String, (Phone) -> Void)] = [
        ("Oat may not use the microphone. To speak a meal, allow it in Settings, Oat, Microphone.", { $0.microphone = false }),
        ("Oat may not turn speech into words. To speak a meal, allow it in Settings, Oat, Speech Recognition.", { $0.speech = .denied }),
        ("This phone's rules do not allow speech recognition. You can still type the meal.", { $0.speech = .restricted }),
        ("This phone cannot turn speech into words on the phone for its language, so Oat does not listen. You can still type the meal.",
         { $0.onDevice = false }),
        ("The microphone did not start. Another app may be using it. Try again.", { $0.startFails = true }),
    ]
    for (message, refuse) in refusals {
        let phone = Phone()
        refuse(phone)
        let listener = phone.listener()
        await listener.start()
        #expect(listener.message == message)
        #expect(!listener.isListening, "\(message)")
        #expect(phone.started == 0, "\(message)")
    }
}

@MainActor @Test func onDeviceUnsupportedIsRefusedAndNothingIsSent() async {
    let phone = Phone()
    phone.onDevice = false
    let listener = phone.listener()
    await listener.start()
    #expect(phone.started == 0)
    phone.say(.words("anything"))
    #expect(listener.words == "")
}

@MainActor @Test func aStartWhileListeningDoesNotStartTwice() async {
    let phone = Phone(), listener = phone.listener()
    await listener.start()
    phone.say(.words("soup"))
    await listener.start()
    #expect(phone.started == 1)
    #expect(listener.words == "soup")
    #expect(listener.isListening)

    let asking = Phone(), second = asking.listener()
    asking.whileAsking = { await second.start() }  // a second tap while the first waits for permission
    await second.start()
    #expect(asking.started == 1)
}

@MainActor @Test func aStopWhileAskingForPermissionListensToNothing() async {
    let phone = Phone(), listener = phone.listener()
    phone.whileAsking = { listener.stop() }
    await listener.start()
    #expect(phone.started == 0)
    #expect(!listener.isListening)
}

@MainActor @Test func aStopWhenNotListeningIsHarmless() async {
    let phone = Phone(), listener = phone.listener()
    listener.stop()
    #expect(!listener.isListening)
    #expect(phone.released == 0)
    await listener.start()
    listener.stop()
    listener.stop()
    #expect(phone.released == 1)
}

@MainActor @Test func aRecogniserErrorEndsListeningAndKeepsTheWords() async {
    let phone = Phone(), listener = phone.listener()
    await listener.start()
    phone.say(.words("a banana"))
    phone.say(.failed)
    #expect(!listener.isListening)
    #expect(listener.words == "a banana")
    #expect(listener.message == "Oat stopped listening because speech recognition failed. The words so far are kept.")
    #expect(phone.released == 1)
}

@MainActor @Test func anInterruptionReleasesEverything() async {
    let phone = Phone(), listener = phone.listener()
    await listener.start()
    phone.say(.words("rice"))
    phone.say(.interrupted)
    #expect(!listener.isListening)
    #expect(phone.released == 1)
    #expect(listener.words == "rice")
    #expect(listener.message == "Listening stopped for a call or another app. The words so far are kept.")
    phone.say(.words("rice and beans"))  // the old recogniser is no longer heard
    #expect(listener.words == "rice")
    await listener.start()  // listening again starts fresh
    #expect(phone.started == 2)
    #expect(listener.words == "")
    #expect(listener.message == nil)
    phone.say(.failed, start: 1)  // the first recogniser, cancelled, reports an error late
    #expect(listener.isListening)
    #expect(listener.message == nil)
}
