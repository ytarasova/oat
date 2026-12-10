import AVFoundation
import Foundation
import Observation
import os
import Speech

/// Turns what a person says into words, on the phone only: recognition that would need a server is refused, and the
/// audio is never written to a file or kept once listening stops. Each way it cannot listen is a message the person
/// can act on. Stopping, a recogniser error, an interruption such as a call, the app leaving the foreground and the
/// listener going away all end with the microphone, the recogniser and the audio session released.
@MainActor @Observable final class Listener {
    /// What the recogniser reports.
    enum Heard: Equatable, Sendable {
        /// Everything heard so far, as text; more may follow.
        case words(String)
        /// The recogniser's last words: it has finished.
        case final(String)
        case failed
        /// The phone took the microphone back, for a call or another app. Only the start of an interruption is
        /// reported: listening does not resume by itself when it ends.
        case interrupted
    }

    /// Why the microphone and the recogniser did not start.
    enum Failure: Error { case notOnDevice, noMicrophone, inUse, didNotStart }

    /// What `record` hands back. `finish` stops the microphone and asks the recogniser for its last words;
    /// `release` lets go of the microphone, the recogniser and the audio session.
    struct Recording {
        let finish: @MainActor () -> Void
        let release: @MainActor () -> Void
    }

    /// Starts the microphone and the recogniser, sending what is heard to `hear` on the main actor.
    typealias Record = @MainActor (_ hear: @escaping @MainActor (Heard) -> Void) throws -> Recording

    /// How long a stop waits for the recogniser's last words before letting go without them.
    static let lastWordsWait = Duration.seconds(2)

    /// The words heard, kept after listening stops until the next start.
    private(set) var words = ""
    /// Why listening did not start or stopped early.
    private(set) var message: String?
    /// Whether the message is a refusal the person can change in the Settings app (the microphone or speech
    /// recognition not allowed), not one of the phone's own rules or limits.
    private(set) var settingsCanAllow = false
    var isListening: Bool { state == .listening }
    /// After a stop, while the recogniser's last words are awaited (at most `lastWordsWait`): a start does nothing yet.
    var isFinishing: Bool { state == .finishing }

    /// `finishing`: the microphone is off and the recogniser's last words are awaited.
    private enum State { case idle, asking, listening, finishing }
    private var state = State.idle
    private var recording: Recording?
    /// Counts starts, so a recogniser from an earlier start is never heard.
    private var session = 0
    /// The stop waiting for the last words; resumed when listening ends.
    @ObservationIgnored private var waiting: CheckedContinuation<Void, Never>?
    /// Stops the app's foreground signal from calling this listener.
    @ObservationIgnored private var stopWatching: (@MainActor () -> Void)?

    private let microphone: @MainActor () async -> Bool
    private let speech: @MainActor () async -> SFSpeechRecognizerAuthorizationStatus
    private let onDevice: @MainActor () -> Bool
    private let record: Record
    private let wait: Duration

    /// `leavesForeground` is given what to call when the app leaves the foreground, and returns what stops that.
    /// It has no default: this layer cannot see the app's lifecycle, so the app passes it (`OatApp.listener()`).
    init(leavesForeground: (_ call: @escaping @MainActor () -> Void) -> @MainActor () -> Void,
         microphone: @escaping @MainActor () async -> Bool = { await AVAudioApplication.requestRecordPermission() },
         speech: @escaping @MainActor () async -> SFSpeechRecognizerAuthorizationStatus = { await Listener.askSpeech() },
         onDevice: @escaping @MainActor () -> Bool = { SFSpeechRecognizer().map { $0.supportsOnDeviceRecognition && $0.isAvailable } ?? false },
         record: @escaping Record = Listener.recordOnDevice,
         lastWordsWait: Duration = Listener.lastWordsWait) {
        self.microphone = microphone
        self.speech = speech
        self.onDevice = onDevice
        self.record = record
        wait = lastWordsWait
        // Away from the foreground the microphone is lost anyway: let go now and keep the words.
        stopWatching = leavesForeground { [weak self] in self?.end(nil) }
    }

    isolated deinit {
        stopWatching?()
        recording?.release()
    }

    /// Asks for what is needed, the first time with the system's prompts, then listens. Does nothing unless idle.
    func start() async {
        guard state == .idle else { return }
        state = .asking
        words = ""
        message = nil
        settingsCanAllow = false
        session += 1
        let current = session
        let refusal = await refusal()
        // The person may have stopped while a prompt was open, or stopped and started again: then the newer start's
        // answers count, not these.
        guard state == .asking, current == session else { return }
        if let refusal {
            settingsCanAllow = refusal.inSettings
            return end(refusal.message)
        }
        do {
            recording = try record { [weak self] heard in
                guard let self, current == session else { return }
                hear(heard)
            }
            state = .listening
        } catch {
            end(Self.message(for: error as? Failure ?? .didNotStart))
        }
    }

    /// Stops the microphone and waits, at most `lastWordsWait`, for the recogniser's last words, which replace the
    /// words so far; then lets go of everything. Harmless when not listening; a second stop lets go at once.
    func stop() async {
        guard state == .listening, let recording else { return end(nil) }
        state = .finishing
        recording.finish()
        guard state == .finishing else { return }
        let current = session, wait = wait
        let bound = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard let self, session == current, state == .finishing else { return }
            end(nil)
        }
        await withCheckedContinuation { waiting = $0 }
        bound.cancel()
    }

    /// Lets go of everything at once, without waiting for last words: the person has moved on. The words so far are
    /// kept. Harmless when not listening.
    func cancel() { end(nil) }

    private func hear(_ heard: Heard) {
        switch (state, heard) {
        case (.listening, .words(let text)): words = text
        case (.listening, .final(let text)), (.finishing, .final(let text)):
            words = text
            end(nil)
        case (.listening, .failed): end("Oat stopped listening because speech recognition failed. The words so far are kept.")
        case (.listening, .interrupted): end("Listening stopped for a call or another app. The words so far are kept.")
        case (.finishing, .failed), (.finishing, .interrupted): end(nil)
        // After a stop only the last words count; when idle nothing does.
        default: break
        }
    }

    /// Why listening cannot start, and whether the person can allow it in the Settings app; nil when it can.
    private func refusal() async -> (message: String, inSettings: Bool)? {
        guard await microphone() else { return ("Oat may not use the microphone. To speak a meal, allow it in Settings, Oat, Microphone.", true) }
        switch await speech() {
        case .authorized: break
        case .restricted: return ("This phone's rules do not allow speech recognition. You can still type the meal.", false)
        default: return ("Oat may not turn speech into words. To speak a meal, allow it in Settings, Oat, Speech Recognition.", true)
        }
        return onDevice() ? nil : (Self.message(for: .notOnDevice), false)
    }

    private static func message(for failure: Failure) -> String {
        switch failure {
        case .notOnDevice: "This phone cannot turn speech into words on the phone for its language, so Oat does not listen. You can still type the meal."
        case .noMicrophone: "Oat found no microphone it can use. You can still type the meal."
        case .inUse: "The microphone is in use by a call or another app. Try again when it is free."
        case .didNotStart: "The microphone did not start. Try again."
        }
    }

    private func end(_ why: String?) {
        recording?.release()
        recording = nil
        state = .idle
        if let why { message = why }
        waiting?.resume()
        waiting = nil
    }

    // The real microphone and recogniser. No test runs `recordOnDevice`: it needs a microphone and a person speaking.
    // Every closure handed to the system is made in a nonisolated function below, so none carries the main actor's
    // isolation: the system calls them on its own threads, and a closure made on the main actor would stop the app.

    private static let log = Logger(subsystem: "app.oat.Oat", category: "speech")
    /// Seconds of sound in each buffer the microphone hands over, inside the 100 to 400 ms the header supports.
    private static let tapSeconds = 0.2

    private static func recordOnDevice(_ hear: @escaping @MainActor (Heard) -> Void) throws -> Recording {
        // Checked again where the request is made: without on-device support the request would go to a server.
        guard let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition else { throw Failure.notOnDevice }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        let audio = AVAudioSession.sharedInstance()
        do { try audio.setCategory(.record, mode: .measurement) } catch { throw Failure.didNotStart }
        do { try audio.setActive(true) } catch { throw Failure.inUse }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // installTap raises an exception Swift cannot catch on a format with no channels or no rate.
        guard format.channelCount > 0, format.sampleRate > 0 else {
            deactivate(audio)
            throw Failure.noMicrophone
        }
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate * tapSeconds), format: format, block: tap(into: request))
        let task = recognizer.recognitionTask(with: request, resultHandler: results(to: hear))
        let interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: audio,
                                                                  queue: nil, using: interruptions(to: hear))
        let stopAudio: @MainActor () -> Void = {
            engine.stop()
            input.removeTap(onBus: 0)
            request.endAudio()
        }
        let recording = Recording(finish: {
            stopAudio()
            task.finish()
        }, release: {
            stopAudio()
            task.cancel()
            NotificationCenter.default.removeObserver(interruption)
            deactivate(audio)
        })
        do {
            engine.prepare()
            try engine.start()
        } catch {
            recording.release()
            throw Failure.didNotStart
        }
        return recording
    }

    private static func deactivate(_ audio: AVAudioSession) {
        do { try audio.setActive(false, options: .notifyOthersOnDeactivation) } catch {
            // Nothing for the person to do; another app may not get its sound back until this is seen.
            log.error("The audio session did not deactivate: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The block the microphone calls with each buffer, on its audio thread: the buffer goes to the recogniser and
    /// nowhere else, and nothing keeps it.
    nonisolated static func tap(into request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        { buffer, _ in request.append(buffer) }
    }

    /// The recogniser's handler, on its queue: what it heard goes to the main queue, in order.
    nonisolated static func results(to hear: @escaping @MainActor (Heard) -> Void) -> (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        { result, error in
            if error != nil { return onMain(hear, .failed) }
            guard let result else { return }
            let text = result.bestTranscription.formattedString
            onMain(hear, result.isFinal ? .final(text) : .words(text))
        }
    }

    /// The audio session's interruption observer, on the thread that posts it.
    nonisolated static func interruptions(to hear: @escaping @MainActor (Heard) -> Void) -> @Sendable (Notification) -> Void {
        { note in
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            onMain(hear, .interrupted)
        }
    }

    /// The handler for the speech prompt's answer, which the header says comes on no particular queue.
    nonisolated static func answer(_ done: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>)
        -> (SFSpeechRecognizerAuthorizationStatus) -> Void {
        { done.resume(returning: $0) }
    }

    nonisolated private static func askSpeech() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { SFSpeechRecognizer.requestAuthorization(answer($0)) }
    }

    nonisolated private static func onMain(_ hear: @escaping @MainActor (Heard) -> Void, _ heard: Heard) {
        DispatchQueue.main.async { MainActor.assumeIsolated { hear(heard) } }
    }
}
