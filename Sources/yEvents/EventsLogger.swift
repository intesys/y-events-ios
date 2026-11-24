import Combine
import Foundation

/// The errors of `EventsLogger`, besides those of `URLSession`.
public enum EventsLoggerError: Error {
    /// The server answered with a status outside 200-299.
    case failedToSendLog(name: String)
    /// The parameters cannot be represented in JSON.
    case invalidParameters(name: String)
}

/// The outcome of a log, with the name of its event.
public enum EventLoggerResult {
    case success(String)
    case failure(String, Error)
}

// MARK: - EventsLoggerConfigurationProtocol
/// Where and how an `EventsLogger` sends its events.
public protocol EventsLoggerConfigurationProtocol {

    typealias UrlSessionChallengeClosure = (
        URLSession,
        URLAuthenticationChallenge,
        @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) -> Void

    /**
     The url of the remote server
     */
    var url: URL { get }

    /**
     The value of the `Authorization` header. It can be read by whoever inspects the app
     */
    var apiKey: String { get }

    /**
     implement to act as a URLSessionDelegate for the `urlSession(_:didReceive:completionHandler)` method

     An example that accepts a certificate only after validating it:
     ```
     guard challenge.protectionSpace.host == "myHost.it",
           let trust = challenge.protectionSpace.serverTrust else {
         completionHandler(.performDefaultHandling, nil)
         return
     }
     // Configure `trust` here, for example with your own anchor certificates.
     if SecTrustEvaluateWithError(trust, nil) {
         completionHandler(.useCredential, URLCredential(trust: trust))
     } else {
         completionHandler(.cancelAuthenticationChallenge, nil)
     }
     ```
     */
    var urlSessionChallengeClosure: UrlSessionChallengeClosure? { get }

    /**
     The url request used to send the events
     */
    var eventLoggerUrlRequest: URLRequest? { get }
}

public extension EventsLoggerConfigurationProtocol {
    var eventLoggerUrlRequest: URLRequest? {
        var request = URLRequest(url: self.url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue(self.apiKey, forHTTPHeaderField: "Authorization")
        return request
    }
}

// MARK: - EventsLoggerReporterProtocol
/// Receives the outcome of every log, on a background thread or on the one that logged the event.
public protocol EventsLoggerReporterProtocol: AnyObject {
    /**
     Triggered whenever an event log is successful
     The event's name is passed on
     */
    var eventDidCompleteLogClosure: ((String) -> Void)? { get }

    /**
     Triggered whenever an event log fails.
     The event's name and an error is passed on
     */
    var eventDidFailLogClosure: ((String, Error) -> Void)? { get }

    /// The last outcome
    var loggerResult: EventLoggerResult? { get set }

    /// Publishes the outcomes
    var loggerResultPublisher: Published<EventLoggerResult?>.Publisher { get }
}

// MARK: - EventsLogger
/**
 A protocol defining the requirements for a logger that sends events right away, without a queue.
 To keep the events that could not be sent, use `EventsManager` with `HTTPEventSender`.
 */
public protocol EventsLoggerProtocol: NSObject {
    /// The configuration object for the events logger.
    var eventsLoggerConfiguration: EventsLoggerConfigurationProtocol? { get }

    /// The reporter object for handling event logging results.
    var eventLoggerReporter: EventsLoggerReporterProtocol? { get }

    /// The session used for every request.
    var urlSession: URLSession { get }

    /// The requests in progress. Access it on `cancellableStoreQueue` only.
    var storage: Set<AnyCancellable> { get set }

    /// A dispatch queue used to synchronize access to the cancellable store.
    var cancellableStoreQueue: DispatchQueue { get }
}

public extension EventsLoggerProtocol {
    /**
     Logs the passed event.

     - parameter event: the event to log
     - returns: an AnyCancellable to handle the request
     */
    @discardableResult
    func logEvent(event: LoggableEventProtocol) -> AnyCancellable? {
        guard let logRequest = event.logRequest else { return nil }
        do {
            let data = try JSONEncoder().encode(AnyEncodable(value: logRequest))
            let object = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
            return log(withName: event.name, parameters: object as? [String: Any] ?? [:])
        } catch {
            report(.failure(event.name, error))
            return nil
        }
    }

    func logEvent(name: String, parameters: [String: Any]?) {
        log(withName: name, parameters: parameters)
    }

    func logErrorEvent(_ error: Error, additionalInfo: [String: Any]?) {
        log(withName: error.localizedDescription, parameters: additionalInfo)
    }

    /// Sends the parameters as JSON. Parameters that JSON cannot represent are reported as a failure.
    @discardableResult
    func log(withName name: String, parameters: [String: Any]?) -> AnyCancellable? {
        guard var request = eventsLoggerConfiguration?.eventLoggerUrlRequest else {
            return nil
        }
        let body = parameters ?? [:]
        // JSONSerialization raises an Objective-C exception, which `try` does not catch.
        guard JSONSerialization.isValidJSONObject(body),
              let data = try? JSONSerialization.data(withJSONObject: body) else {
            report(.failure(name, EventsLoggerError.invalidParameters(name: name)))
            return nil
        }
        request.httpBody = data

        let entry = StorageEntry()
        let cancellable = urlSession.dataTaskPublisher(for: request)
            .receive(on: resultsQueue)
            .handleEvents(receiveCancel: { [weak self] in
                self?.remove(entry)
            })
            .sink(
                receiveCompletion: { [weak self] result in
                    if case .failure(let error) = result {
                        self?.report(.failure(name, error))
                    }
                    self?.remove(entry)
                },
                receiveValue: { [weak self] result in
                    if result.response.isSuccessful {
                        self?.report(.success(name))
                    } else {
                        self?.report(.failure(name, EventsLoggerError.failedToSendLog(name: name)))
                    }
                })
        cancellableStoreQueue.sync {
            // The request may have ended already.
            guard !entry.ended else { return }
            entry.cancellable = cancellable
            storage.insert(cancellable)
        }
        return cancellable
    }
}

public extension EventsLoggerProtocol {
    @available(*, deprecated, message: "handleParameters has no effect")
    func logEvent(name: String, parameters: [String: Any]?, handleParameters: Bool) {
        log(withName: name, parameters: parameters)
    }

    @available(*, deprecated, message: "handleParameters has no effect")
    func logErrorEvent(_ error: Error, additionalInfo: [String: Any]?, handleParameters: Bool) {
        logErrorEvent(error, additionalInfo: additionalInfo)
    }

    @available(*, deprecated, message: "handleParameters has no effect")
    @discardableResult
    func log(withName name: String, parameters: [String: Any]?, handleParameters: Bool) -> AnyCancellable? {
        log(withName: name, parameters: parameters)
    }
}

/// Serial: on a concurrent queue the completion can overtake the value, which is then dropped.
private let resultsQueue = DispatchQueue(label: "it.intesys.yevents.loggerResults", qos: .utility)

/// Links a request to its entry in `storage`. Weak, because the request itself captures it.
private final class StorageEntry {
    var ended = false
    weak var cancellable: AnyCancellable?
}

private extension EventsLoggerProtocol {
    func remove(_ entry: StorageEntry) {
        // Returned so that it is released outside the queue: its deinit cancels the request.
        let removed: AnyCancellable? = cancellableStoreQueue.sync {
            entry.ended = true
            guard let cancellable = entry.cancellable else { return nil }
            return storage.remove(cancellable)
        }
        _ = removed
    }

    func report(_ result: EventLoggerResult) {
        guard let reporter = eventLoggerReporter else { return }
        switch result {
        case .success(let name):
            reporter.eventDidCompleteLogClosure?(name)
        case .failure(let name, let error):
            reporter.eventDidFailLogClosure?(name, error)
        }
        reporter.loggerResult = result
    }
}

/// Sends each event right away, without keeping the ones that fail.
open class EventsLogger: NSObject, EventsLoggerProtocol {

    public let cancellableStoreQueue = DispatchQueue(label: "it.intesys.yevents.cancellableStoreQueue")
    public var storage: Set<AnyCancellable> = .init()
    public let urlSession: URLSession

    /**
     The logger's configuration, set on init
     */
    public let eventsLoggerConfiguration: EventsLoggerConfigurationProtocol?

    public var eventLoggerReporter: EventsLoggerReporterProtocol? {
        self.eventsLoggerConfiguration as? EventsLoggerReporterProtocol
    }

    /// A logger without configuration, which logs nothing.
    public override init() {
        eventsLoggerConfiguration = nil
        urlSession = EventsLogger.makeSession(nil, .default)
        super.init()
    }

    public init(configuration: EventsLoggerConfigurationProtocol,
                sessionConfiguration: URLSessionConfiguration = .default) {
        eventsLoggerConfiguration = configuration
        urlSession = EventsLogger.makeSession(configuration, sessionConfiguration)
        super.init()
    }

    deinit {
        // Without this the session would keep itself and its delegate alive.
        urlSession.invalidateAndCancel()
    }

    private static func makeSession(_ configuration: EventsLoggerConfigurationProtocol?,
                                    _ sessionConfiguration: URLSessionConfiguration) -> URLSession {
        URLSession(configuration: sessionConfiguration,
                   delegate: ChallengeDelegate(configuration: configuration),
                   delegateQueue: .main)
    }
}

/// Separate from the logger, because a session retains its delegate.
private final class ChallengeDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let configuration: EventsLoggerConfigurationProtocol?

    init(configuration: EventsLoggerConfigurationProtocol?) {
        self.configuration = configuration
    }

    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard let closure = configuration?.urlSessionChallengeClosure else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        closure(session, challenge, completionHandler)
    }
}
