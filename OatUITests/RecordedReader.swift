import Foundation
import Network

/// Stands in for OpenRouter during a walk, so a walk needs no key and no network: it serves recorded answers to the
/// app on 127.0.0.1, one per request, in the order the walk queues them. The answers are the files in `Answers/`, in
/// the shape OpenRouter gives. It serves the failures too: a status with an error body, or a connection closed with
/// no answer. The app is pointed at it with `OAT_READER_URL`, which only a debug build reads.
final class RecordedReader: @unchecked Sendable {
    enum Answer {
        /// The file `Answers/<name>.json` with status 200, after `delay` seconds.
        case file(String, delay: Double = 0)
        /// This status, with the recorded error body.
        case status(Int)
        /// The connection closed once the request has come, with no answer.
        case closed
    }

    struct CannotListen: Error {}

    /// The chat-completions address to give the app.
    private(set) var address = ""
    private let listener: NWListener
    private let work = DispatchQueue(label: "recorded-reader")
    private let lock = NSLock()
    private var answers: [Answer] = []
    private var bodies: [Data] = []

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        let started = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready, .failed, .cancelled: started.signal()
            default: break
            }
        }
        listener.newConnectionHandler = { [unowned self] connection in serve(connection) }
        listener.start(queue: work)
        guard started.wait(timeout: .now() + 10) == .success, case .ready = listener.state, let port = listener.port else { throw CannotListen() }
        address = "http://127.0.0.1:\(port.rawValue)/api/v1/chat/completions"
    }

    deinit { listener.cancel() }

    /// Queues the answers to the next requests, after any still queued.
    func queue(_ next: Answer...) { lock.withLock { answers += next } }

    /// The bodies of the requests served so far.
    var requests: [Data] { lock.withLock { bodies } }

    /// Whether every queued answer has been given.
    var allGiven: Bool { lock.withLock { answers.isEmpty } }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: work)
        receive(connection, Data())
    }

    private func receive(_ connection: NWConnection, _ before: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [unowned self] data, _, isComplete, error in
            let received = before + (data ?? Data())
            if let body = Self.body(of: received) {
                answer(connection, body)
            } else if isComplete || error != nil {
                connection.cancel()
            } else {
                receive(connection, received)
            }
        }
    }

    /// The request's body once all of it has come, by its Content-Length; nil until then.
    private static func body(of request: Data) -> Data? {
        guard let end = request.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let length = String(decoding: request[..<end.lowerBound], as: UTF8.self).split(separator: "\r\n")
            .first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) } ?? 0
        let body = request[end.upperBound...]
        return body.count >= length ? Data(body) : nil
    }

    private func answer(_ connection: NWConnection, _ body: Data) {
        let next: Answer? = lock.withLock {
            bodies.append(body)
            return answers.isEmpty ? nil : answers.removeFirst()
        }
        switch next {
        // A request the walk did not expect gets no answer; the walk's count of requests shows it.
        case nil, .closed: connection.cancel()
        case .status(let status): respond(connection, status, Self.file("error"))
        case .file(let name, let delay):
            work.asyncAfter(deadline: .now() + delay) { [unowned self] in respond(connection, 200, Self.file(name)) }
        }
    }

    private func respond(_ connection: NWConnection, _ status: Int, _ body: Data) {
        let head = "HTTP/1.1 \(status) Recorded\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func file(_ name: String) -> Data {
        guard let url = Bundle(for: RecordedReader.self).url(forResource: name, withExtension: "json"), let data = try? Data(contentsOf: url) else {
            fatalError("\(name).json is not in the UI test bundle: run xcodegen again")
        }
        return data
    }
}
