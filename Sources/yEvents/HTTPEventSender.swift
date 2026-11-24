import Foundation

/// The errors of `HTTPEventSender`, besides those of `URLSession` and of the encoding.
public enum HTTPEventSenderError: Error, Equatable {
    /// The server answered with a status outside 200-299.
    case unacceptableStatus(Int)
    /// The answer was not HTTP.
    case invalidResponse
}

/**
 Sends an event as a JSON POST and returns only after a 2xx answer, as
 `EventsManager.sendEventClosure` requires.

 Headers are readable by whoever inspects the app: do not put privileged credentials in them.
 */
public struct HTTPEventSender<T: Encodable & Sendable>: Sendable {
    private let url: URL
    private let headers: [String: String]
    private let timeout: TimeInterval
    private let session: URLSession

    /// - parameter url: the endpoint that receives the events.
    /// - parameter headers: added to every request.
    /// - parameter timeout: seconds without data after which a request fails.
    /// - parameter session: pass your own to customize, for example, certificate validation.
    public init(url: URL,
                headers: [String: String] = [:],
                timeout: TimeInterval = 30,
                session: URLSession = .shared) {
        self.url = url
        self.headers = headers
        self.timeout = timeout
        self.session = session
    }

    /// Sends the event, or throws if the server did not accept it.
    public func send(_ event: T) async throws {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = try JSONEncoder().encode(event)

        let (_, response) = try await session.data(for: request)
        guard let status = response.responseStatusCode else {
            throw HTTPEventSenderError.invalidResponse
        }
        guard response.isSuccessful else {
            throw HTTPEventSenderError.unacceptableStatus(status)
        }
    }
}

public extension EventsManager {
    /// Sends the events of the queue with an `HTTPEventSender`.
    func useHTTPSender(url: URL,
                       headers: [String: String] = [:],
                       timeout: TimeInterval = 30,
                       session: URLSession = .shared) {
        let sender = HTTPEventSender<T>(url: url, headers: headers, timeout: timeout, session: session)
        sendEventClosure = { event in try await sender.send(event) }
    }
}
