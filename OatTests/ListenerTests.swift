import AVFoundation
import Speech
import Testing
@testable import Oat

private struct Broken: Error {}

/// Stands in for the phone: its answers to the permission questions, whether it can recognise on the phone, and a
/// recogniser a test speaks through. No microphone is used. The day screen's tests listen through it too.
@MainActor final class Phone {
    var microphone = true
    var speech = SFSpeechRecognizerAuthorizationStatus.authorized
    var onDevice = true
    var startFailure: (any Error)?
    /// How long a stop waits for the last words.
    var wait = Duration.zero
    /// Runs while the microphone question is open, as a person tapping again before answering does.
    var whileAsking: () async -> Void = {}
    /// Runs when a stop asks the recogniser for its last words.
    var onFinish: () -> Void = {}
    private(set) var asked = 0
    private(set) var started = 0
    private(set) var finished = 0
    private(set) var released = 0
    /// What the listener asked to be called when the app leaves the foreground.
    private(set) var leave: (@MainActor () -> Void)?
    /// How many times the listener stopped watching for that.
    private(set) var unwatched = 0
    /// Whether the listener said it was finishing while its last words were awaited.
    var finishingSeen = false
    /// One recogniser per start, oldest first.
    private var recognisers: [(Listener.Heard) -> Void] = []

    func listener() -> Listener {
        Listener(leavesForeground: { self.leave = $0; return { self.unwatched += 1 } },
                 microphone: { self.asked += 1; await self.whileAsking(); return self.microphone },
                 speech: { self.speech }, onDevice: { self.onDevice },
                 record: { hear in
                     if let failure = self.startFailure { throw failure }
                     self.started += 1
                     self.recognisers.append(hear)
                     return Listener.Recording(finish: { self.finished += 1; self.onFinish() }, release: { self.released += 1 })
                 },
                 lastWordsWait: wait)
    }

    /// The newest recogniser says `heard`, or the one from start number `start`.
    func say(_ heard: Listener.Heard, start: Int? = nil) { recognisers[(start ?? recognisers.count) - 1](heard) }
}

@MainActor @Test func wordsArriveInOrderAndTheLastStayAfterStop() async {
    let phone = Phone(), listener = phone.listener()
    await listener.start()
    #expect(listener.isListening)
    for words in ["two", "two eggs", "two eggs and toast"] {
        phone.say(.words(words))
        #expect(listener.words == words)
    }
    await listener.stop()
    #expect(!listener.isListening)
    #expect(listener.words == "two eggs and toast")
    #expect(listener.message == nil)
    #expect(phone.released == 1)
    phone.say(.words("late words"))  // the recogniser answering after stop changes nothing
    #expect(listener.words == "two eggs and toast")
}

@MainActor @Test func theLastWordsAfterStopAreKeptAndNothingAfterThem() async {
    let phone = Phone()
    phone.wait = .seconds(5)
    let listener = phone.listener()
    phone.onFinish = {
        Task {
            phone.finishingSeen = listener.isFinishing && !listener.isListening
            phone.say(.final("two eggs and toast"))
            phone.say(.words("two eggs and toast and"))
            phone.say(.final("later"))
        }
    }
    await listener.start()
    phone.say(.words("two eggs and"))
    #expect(!listener.isFinishing)
    let clock = ContinuousClock(), began = clock.now
    await listener.stop()
    #expect(clock.now - began < .seconds(5), "the stop waited out its bound")
    #expect(phone.finishingSeen, "the wait for the last words was not shown")
    #expect(!listener.isFinishing)
    #expect(listener.words == "two eggs and toast")
    #expect(phone.finished == 1)
    #expect(phone.released == 1)
    #expect(!listener.isListening)
}

@MainActor @Test func noLastWordsWithinTheWaitStillLetsGo() async {
    let phone = Phone()
    phone.wait = .milliseconds(50)
    let listener = phone.listener()
    await listener.start()
    phone.say(.words("a pear"))
    let clock = ContinuousClock(), began = clock.now
    await listener.stop()
    #expect(clock.now - began < .seconds(1), "the stop did not keep to its wait")
    #expect(phone.finished == 1)
    #expect(phone.released == 1)
    #expect(listener.words == "a pear")
    phone.say(.final("a pear and"))  // too late
    #expect(listener.words == "a pear")
}

@MainActor @Test func theRecogniserEndingOnItsOwnKeepsTheWords() async {
    let phone = Phone(), listener = phone.listener()
    await listener.start()
    phone.say(.words("a coffee"))
    phone.say(.final("a coffee"))
    #expect(!listener.isListening)
    #expect(listener.words == "a coffee")
    #expect(listener.message == nil)
    #expect(phone.released == 1)
}

@MainActor @Test func eachRefusalGivesItsMessageAndListensToNothing() async {
    // Only the two the person can allow in Settings say so.
    let inSettings = ["Oat may not use the microphone. To speak a meal, allow it in Settings, Oat, Microphone.",
                      "Oat may not turn speech into words. To speak a meal, allow it in Settings, Oat, Speech Recognition."]
    let refusals: [(String, (Phone) -> Void)] = [
        ("Oat may not use the microphone. To speak a meal, allow it in Settings, Oat, Microphone.", { $0.microphone = false }),
        ("Oat may not turn speech into words. To speak a meal, allow it in Settings, Oat, Speech Recognition.", { $0.speech = .denied }),
        ("This phone's rules do not allow speech recognition. You can still type the meal.", { $0.speech = .restricted }),
        ("This phone cannot turn speech into words on the phone for its language, so Oat does not listen. You can still type the meal.",
         { $0.onDevice = false }),
        ("This phone cannot turn speech into words on the phone for its language, so Oat does not listen. You can still type the meal.",
         { $0.startFailure = Listener.Failure.notOnDevice }),
        ("Oat found no microphone it can use. You can still type the meal.", { $0.startFailure = Listener.Failure.noMicrophone }),
        ("The microphone is in use by a call or another app. Try again when it is free.", { $0.startFailure = Listener.Failure.inUse }),
        ("The microphone did not start. Try again.", { $0.startFailure = Listener.Failure.didNotStart }),
        ("The microphone did not start. Try again.", { $0.startFailure = Broken() }),
    ]
    for (message, refuse) in refusals {
        let phone = Phone()
        refuse(phone)
        let listener = phone.listener()
        await listener.start()
        #expect(listener.message == message)
        #expect(listener.settingsCanAllow == inSettings.contains(message), "\(message)")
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
    // A second tap while the first waits for permission; only once, so a broken guard fails here instead of looping.
    asking.whileAsking = { asking.whileAsking = {}; await second.start() }
    await second.start()
    #expect(asking.asked == 1)
    #expect(asking.started == 1)
}

@MainActor @Test func aStopWhileAskingForPermissionListensToNothing() async {
    let phone = Phone(), listener = phone.listener()
    phone.whileAsking = { await listener.stop() }
    await listener.start()
    #expect(phone.started == 0)
    #expect(!listener.isListening)
}

@MainActor @Test func aStopWhenNotListeningIsHarmless() async {
    let phone = Phone(), listener = phone.listener()
    await listener.stop()
    #expect(!listener.isListening)
    #expect(phone.released == 0)
    await listener.start()
    await listener.stop()
    await listener.stop()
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

@MainActor @Test func leavingTheForegroundLetsGoAndKeepsTheWords() async throws {
    let phone = Phone(), listener = phone.listener()
    await listener.start()
    phone.say(.words("an apple"))
    let leave = try #require(phone.leave)
    leave()
    #expect(!listener.isListening)
    #expect(phone.released == 1)
    #expect(listener.words == "an apple")
    #expect(listener.message == nil)
}

@MainActor @Test func aCancelLetsGoAtOnceAndKeepsTheWords() async {
    let phone = Phone(), listener = phone.listener()
    listener.cancel()  // when not listening: nothing to let go
    #expect(phone.released == 0)
    await listener.start()
    phone.say(.words("a pear"))
    listener.cancel()
    #expect(!listener.isListening)
    #expect(phone.released == 1)
    #expect(listener.words == "a pear")
    #expect(listener.message == nil)
    phone.say(.final("a pear and"))  // too late
    #expect(listener.words == "a pear")

    // While a stop waits for the last words, a cancel ends the wait at once.
    let waiting = Phone()
    waiting.wait = .seconds(5)
    let second = waiting.listener()
    waiting.onFinish = { Task { second.cancel() } }
    await second.start()
    let clock = ContinuousClock(), began = clock.now
    await second.stop()
    #expect(clock.now - began < .seconds(5), "the cancel did not end the wait")
    #expect(!second.isFinishing)
    #expect(waiting.released == 1)

    // While the permission question is open, a cancel means nothing starts.
    let asking = Phone(), third = asking.listener()
    asking.whileAsking = { third.cancel() }
    await third.start()
    #expect(asking.started == 0)
    #expect(!third.isListening)
}

/// A cancel while the permission question is open, then a new start: only the new start's answers count. The first
/// start, resuming after the second began, must not record on the answers it was given.
@MainActor @Test(.timeLimit(.minutes(1))) func aStartCancelledDuringItsQuestionDoesNotRecordForTheNextStart() async {
    final class Box { var second: Task<Void, Never>? }
    let phone = Phone(), listener = phone.listener(), gate = Gate(), box = Box()
    phone.whileAsking = {
        // The second start's question stays open until the gate opens.
        phone.whileAsking = { await gate.passed() }
        listener.cancel()
        box.second = Task { await listener.start() }
        while phone.asked < 2 { await Task.yield() }
    }
    await listener.start()
    #expect(phone.started == 0, "the cancelled start recorded")
    // The second start's answer is no.
    phone.microphone = false
    await gate.open()
    await box.second?.value
    #expect(phone.started == 0)
    #expect(!listener.isListening)
    #expect(listener.message == "Oat may not use the microphone. To speak a meal, allow it in Settings, Oat, Microphone.")
}

@MainActor @Test func aListenerThatGoesAwayLetsGo() async {
    let phone = Phone()
    var listener: Listener? = phone.listener()
    await listener?.start()
    #expect(phone.released == 0)
    #expect(phone.unwatched == 0)
    listener = nil
    #expect(phone.released == 1)
    #expect(phone.unwatched == 1)
}

/// The app's signal for a listener: a notification posted on any thread calls it on the main actor, until it stops
/// watching. A name of the test's own stands in for the system's background notification.
@MainActor @Test func theAppsSignalReachesTheListenerUntilItStopsWatching() async {
    final class Count { var calls = 0 }
    let count = Count(), name = Notification.Name("ListenerTests.leftForeground")
    let stopWatching = OatApp.watch(name) { count.calls += 1 }
    func post() async {
        await withCheckedContinuation { done in
            DispatchQueue.global().async {
                NotificationCenter.default.post(name: name, object: nil)
                done.resume()
            }
        }
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }  // the hop to the main queue ran
    }
    await post()
    #expect(count.calls == 1)
    stopWatching()
    await post()
    #expect(count.calls == 1)
}

/// The system calls these on its own threads. Each is called here from a background queue: one that assumed the
/// main actor would trap and stop the test run.
@MainActor @Test func theClosuresGivenToTheSystemRunOffTheMainThread() async throws {
    final class Heard { var all: [Listener.Heard] = [] }
    let heard = Heard()
    let hear: @MainActor (Listener.Heard) -> Void = { heard.all.append($0) }
    let status = await withCheckedContinuation { done in
        DispatchQueue.global().async {
            #expect(!Thread.isMainThread)
            let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
            Listener.tap(into: SFSpeechAudioBufferRecognitionRequest())(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1)!,
                                                                         AVAudioTime(sampleTime: 0, atRate: 16_000))
            Listener.results(to: hear)(nil, Broken())
            Listener.results(to: hear)(nil, nil)
            let interruptions = Listener.interruptions(to: hear)
            for kind in [AVAudioSession.InterruptionType.began, .ended] {
                interruptions(Notification(name: AVAudioSession.interruptionNotification, userInfo: [AVAudioSessionInterruptionTypeKey: kind.rawValue]))
            }
            Listener.answer(done)(.restricted)
        }
    }
    await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }  // the hops to the main queue ran
    #expect(status == .restricted)
    #expect(heard.all == [.failed, .interrupted])
}
