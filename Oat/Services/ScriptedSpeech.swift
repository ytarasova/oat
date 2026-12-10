#if DEBUG
import Foundation
import Speech

extension Listener {
    /// How far apart the scripted words come, and how long after stop the last of them come.
    private static let scriptStep = Duration.seconds(3)

    /// Stands in for the phone's microphone and recogniser in the walk, in a debug build only: a simulator cannot hear,
    /// and the Mac's microphone is never recorded. Nothing is heard; the words are the walk's. `script` is
    /// "microphone-refused", "speech-refused", or the words, in pieces separated by "|": each piece but the last is
    /// everything "heard" so far, one step after the one before, and the last is the final words, one step after stop.
    /// The rest is the real listener: its states, its messages, its wait for the last words.
    static func scripted(_ script: String, leavesForeground: (_ call: @escaping @MainActor () -> Void) -> @MainActor () -> Void) -> Listener {
        let pieces = script.split(separator: "|").map(String.init)
        return Listener(leavesForeground: leavesForeground,
                        microphone: { script != "microphone-refused" },
                        speech: { script == "speech-refused" ? .denied : .authorized },
                        onDevice: { true },
                        record: { hear in
                            let words = Task {
                                for piece in pieces.dropLast() {
                                    try await Task.sleep(for: scriptStep)
                                    hear(.words(piece))
                                }
                            }
                            return Recording(finish: {
                                words.cancel()
                                // Not cancelled: once listening has ended the listener hears nothing more.
                                Task {
                                    try? await Task.sleep(for: scriptStep)
                                    hear(.final(pieces.last ?? ""))
                                }
                            }, release: { words.cancel() })
                        },
                        // Longer than a step, so the last words land within it and the walk can show the wait.
                        lastWordsWait: scriptStep * 2)
    }
}
#endif
