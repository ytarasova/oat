import AVFoundation
import Foundation
import Observation
import Speech

/// Turns what a person says into words, on the phone only: recognition that would need a server is refused, and the
/// audio is never written to a file or kept once listening stops. Each way it cannot listen is a message the person
/// can act on. Stopping, a recogniser error, an interruption such as a call, and the app leaving the screen (its
/// screen calls `stop()`) all end with the microphone, the recogniser and the audio session released.
@MainActor @Observable final class Listener {
    /// What the recogniser reports while it listens.
    enum Heard {
        /// Everything heard so far, as text.
        case words(String)
        /// The recogniser finished on its own.
        case ended
        case failed
        /// The phone took the microphone back, for a call or another app.
        case interrupted
    }

    /// Starts the microphone and the recogniser, sending what is heard to `hear`; returns what releases them both.
    typealias Record = @MainActor (_ hear: @escaping @MainActor (Heard) -> Void) throws -> @MainActor () -> Void

    /// The words heard, kept after listening stops until the next start.
    private(set) var words = ""
    /// Why listening did not start or stopped early.
    private(set) var message: String?
    var isListening: Bool { state == .listening }

    private enum State { case idle, asking, listening }
    private var state = State.idle
    private var release: (() -> Void)?
    /// Counts starts, so a recogniser from an earlier start is never heard.
    private var session = 0

    private let microphone: @MainActor () async -> Bool
    private let speech: @MainActor () async -> SFSpeechRecognizerAuthorizationStatus
    private let onDevice: @MainActor () -> Bool
    private let record: Record

    init(microphone: @escaping @MainActor () async -> Bool = { await AVAudioApplication.requestRecordPermission() },
         speech: @escaping @MainActor () async -> SFSpeechRecognizerAuthorizationStatus = Listener.askSpeech,
         onDevice: @escaping @MainActor () -> Bool = { SFSpeechRecognizer().map { $0.supportsOnDeviceRecognition && $0.isAvailable } ?? false },
         record: @escaping Record = Listener.recordOnDevice) {
        self.microphone = microphone
        self.speech = speech
        self.onDevice = onDevice
        self.record = record
    }

    /// Asks for what is needed, the first time with the system's prompts, then listens. Does nothing while listening
    /// or while a prompt is open.
    func start() async {
        guard state == .idle else { return }
        state = .asking
        words = ""
        message = nil
        session += 1
        let refusal = await refusal()
        // The person may have stopped while a prompt was open.
        guard state == .asking else { return }
        if let refusal { return end(refusal) }
        let current = session
        do {
            release = try record { [weak self] heard in
                guard let self, current == session, state == .listening else { return }
                hear(heard)
            }
            state = .listening
        } catch {
            end("The microphone did not start. Another app may be using it. Try again.")
        }
    }

    /// Stops listening; the words heard stay. Harmless when not listening.
    func stop() { end(nil) }

    private func hear(_ heard: Heard) {
        switch heard {
        case .words(let text): words = text
        case .ended: end(nil)
        case .failed: end("Oat stopped listening because speech recognition failed. The words so far are kept.")
        case .interrupted: end("Listening stopped for a call or another app. The words so far are kept.")
        }
    }

    private func refusal() async -> String? {
        guard await microphone() else { return "Oat may not use the microphone. To speak a meal, allow it in Settings, Oat, Microphone." }
        switch await speech() {
        case .authorized: break
        case .restricted: return "This phone's rules do not allow speech recognition. You can still type the meal."
        default: return "Oat may not turn speech into words. To speak a meal, allow it in Settings, Oat, Speech Recognition."
        }
        guard onDevice() else {
            return "This phone cannot turn speech into words on the phone for its language, so Oat does not listen. You can still type the meal."
        }
        return nil
    }

    private func end(_ why: String?) {
        release?()
        release = nil
        state = .idle
        if let why { message = why }
    }

    private static func askSpeech() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0) } }
    }

    private struct CannotStart: Error {}

    /// The real microphone and recogniser. No test calls this: it needs a microphone and a person speaking.
    /// The recogniser's handlers and the notification run on the main queue, the recogniser's default.
    private static func recordOnDevice(_ hear: @escaping @MainActor (Heard) -> Void) throws -> @MainActor () -> Void {
        // Checked again where the request is made: without on-device support the request would go to a server.
        guard let recognizer = SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition else { throw CannotStart() }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        let audio = AVAudioSession.sharedInstance()
        let engine = AVAudioEngine()
        try audio.setCategory(.record, mode: .measurement)
        try audio.setActive(true)
        // Each buffer goes to the recogniser and nowhere else; none is kept.
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in request.append(buffer) }
        let task = recognizer.recognitionTask(with: request) { result, error in
            MainActor.assumeIsolated {
                if let result { hear(.words(result.bestTranscription.formattedString)) }
                if error != nil { hear(.failed) } else if result?.isFinal == true { hear(.ended) }
            }
        }
        let interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: audio, queue: .main) { note in
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { hear(.interrupted) }
        }
        let release: @MainActor () -> Void = {
            NotificationCenter.default.removeObserver(interruption)
            engine.stop()
            input.removeTap(onBus: 0)
            request.endAudio()
            task.cancel()
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            release()
            throw error
        }
        return release
    }
}
