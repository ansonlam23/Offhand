import Foundation

public struct CDPError: LocalizedError {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

/// A DevTools Protocol connection to one tab: send a method, await its result.
/// Events are ignored since Offhand only ever asks questions and gives orders.
public final class CDPSession: @unchecked Sendable {
    private let task: URLSessionWebSocketTask
    private let lock = NSLock()
    private var nextID = 1
    private var pending: [Int: CheckedContinuation<[String: Any], Error>] = [:]

    public init(url: URL) {
        task = URLSession(configuration: .default).webSocketTask(with: url)
        // Snapshots of big pages can be a few MB.
        task.maximumMessageSize = 64 * 1024 * 1024
        task.resume()
        listen()
    }

    deinit {
        task.cancel(with: .goingAway, reason: nil)
    }

    public func send(_ method: String, _ params: [String: Any] = [:], timeout: TimeInterval = 20) async throws -> [String: Any] {
        let id = lock.withLock {
            defer { nextID += 1 }
            return nextID
        }
        let payload = try JSONSerialization.data(withJSONObject: ["id": id, "method": method, "params": params])

        return try await withCheckedThrowingContinuation { continuation in
            lock.withLock {
                pending[id] = continuation
            }
            task.send(.string(String(decoding: payload, as: UTF8.self))) { [weak self] error in
                if let error {
                    self?.finish(id, .failure(CDPError("Lost the connection to Chrome: \(error.localizedDescription)")))
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.finish(id, .failure(CDPError("Chrome didn't answer \(method) within \(Int(timeout)) seconds.")))
            }
        }
    }

    /// Runs JavaScript in the page and returns its value (promises are awaited).
    public func evaluate(_ expression: String) async throws -> Any? {
        let result = try await send("Runtime.evaluate", ["expression": expression, "returnByValue": true, "awaitPromise": true])
        if let details = result["exceptionDetails"] as? [String: Any] {
            let exception = details["exception"] as? [String: Any]
            let text = (exception?["description"] as? String) ?? (details["text"] as? String) ?? "unknown error"
            throw CDPError("The page threw: \(text)")
        }
        return (result["result"] as? [String: Any])?["value"]
    }

    public func close() {
        task.cancel(with: .goingAway, reason: nil)
        failAll(CDPError("The Chrome connection was closed."))
    }

    private func listen() {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.failAll(CDPError("Lost the connection to Chrome: \(error.localizedDescription)"))
            case .success(let message):
                self.handle(message)
                self.listen()
            }
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        var data = Data()
        switch message {
        case .string(let text):
            data = Data(text.utf8)
        case .data(let bytes):
            data = bytes
        @unknown default:
            return
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = object["id"] as? Int else { return }

        if let error = object["error"] as? [String: Any] {
            finish(id, .failure(CDPError((error["message"] as? String) ?? "Chrome returned an error.")))
        } else {
            finish(id, .success((object["result"] as? [String: Any]) ?? [:]))
        }
    }

    private func finish(_ id: Int, _ result: Result<[String: Any], Error>) {
        let continuation = lock.withLock {
            pending.removeValue(forKey: id)
        }
        continuation?.resume(with: result)
    }

    private func failAll(_ error: Error) {
        let all = lock.withLock {
            defer { pending.removeAll() }
            return Array(pending.values)
        }
        for continuation in all {
            continuation.resume(throwing: error)
        }
    }
}
