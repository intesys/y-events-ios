import Combine
import XCTest
@testable import yEvents

/// Answers every request without using the network.
private final class StubProtocol: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var requests = [(request: URLRequest, body: Data)]()

    static func reset() {
        lock.lock()
        status = 200
        requests = []
        lock.unlock()
    }

    static func set(status: Int) {
        lock.lock()
        self.status = status
        lock.unlock()
    }

    static var received: [(request: URLRequest, body: Data)] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return configuration
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
                body.append(contentsOf: buffer[0..<count])
            }
            stream.close()
        }
        Self.lock.lock()
        Self.requests.append((request, body))
        let status = Self.status
        Self.lock.unlock()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class Configuration: EventsLoggerConfigurationProtocol, EventsLoggerReporterProtocol, @unchecked Sendable {
    let url = URL(string: "https://events.example/log")!
    let apiKey = "test"
    let urlSessionChallengeClosure: UrlSessionChallengeClosure? = nil
    var eventDidCompleteLogClosure: ((String) -> Void)?
    var eventDidFailLogClosure: ((String, Error) -> Void)?
    @Published var loggerResult: EventLoggerResult?
    var loggerResultPublisher: Published<EventLoggerResult?>.Publisher { $loggerResult }
}

class TransportTests: TemporaryDirectoryTestCase {
    private struct Event: Codable, Equatable {
        let name: String
    }

    private let url = URL(string: "https://events.example/log")!

    override func setUpWithError() throws {
        try super.setUpWithError()
        StubProtocol.reset()
    }

    private func makeSender(headers: [String: String] = [:]) -> HTTPEventSender<Event> {
        HTTPEventSender(url: url, headers: headers, session: URLSession(configuration: StubProtocol.configuration))
    }

    // MARK: - HTTPEventSender

    func testSenderPostsJSON() async throws {
        try await makeSender(headers: ["X-Test": "1"]).send(Event(name: "a"))
        let received = try XCTUnwrap(StubProtocol.received.first)
        XCTAssertEqual("POST", received.request.httpMethod)
        XCTAssertEqual("application/json", received.request.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertEqual("1", received.request.value(forHTTPHeaderField: "X-Test"))
        XCTAssertEqual(Event(name: "a"), try JSONDecoder().decode(Event.self, from: received.body))
    }

    func testSenderThrowsOutside2xx() async {
        for status in [300, 404, 500] {
            StubProtocol.set(status: status)
            do {
                try await makeSender().send(Event(name: "a"))
                XCTFail("\(status) must throw")
            } catch {
                XCTAssertEqual(.unacceptableStatus(status), error as? HTTPEventSenderError)
            }
        }
    }

    func testQueueKeepsEventUntilServerAccepts() async throws {
        StubProtocol.set(status: 500)
        let manager = EventsManager(connectivityMonitor: ConnectivityMonitorTest(),
                                    eventsQueue: makeQueue(Event.self))
        manager.useHTTPSender(url: url, session: URLSession(configuration: StubProtocol.configuration))
        manager.logEvent(event: Event(name: "a"))
        try await waitForDrain(manager)
        XCTAssertEqual(1, manager.eventsQueue.size)

        StubProtocol.set(status: 201)
        manager.checkConnection()
        try await waitForDrain(manager)
        XCTAssertEqual(0, manager.eventsQueue.size)
    }

    // MARK: - EventsLogger

    private func log(_ parameters: [String: Any]?, status: Int = 200) async throws -> EventLoggerResult {
        StubProtocol.set(status: status)
        let configuration = Configuration()
        let logger = EventsLogger(configuration: configuration, sessionConfiguration: StubProtocol.configuration)
        let done = expectation(description: "result")
        let subscription = configuration.loggerResultPublisher.compactMap { $0 }.sink { _ in done.fulfill() }
        logger.log(withName: "event", parameters: parameters)
        await fulfillment(of: [done], timeout: 5)
        // `@Published` notifies before the value is set.
        try await Task.sleep(nanoseconds: 50_000_000)
        subscription.cancel()
        XCTAssertTrue(logger.cancellableStoreQueue.sync { logger.storage.isEmpty }, "Ended requests must be released")
        return try XCTUnwrap(configuration.loggerResult)
    }

    func testLoggerSendsNilParametersAsEmptyObject() async throws {
        guard case .success = try await log(nil) else { return XCTFail("Expected a success") }
        XCTAssertEqual("{}", StubProtocol.received.first.map { String(decoding: $0.body, as: UTF8.self) })
    }

    func testLoggerReportsParametersThatAreNotJSON() async throws {
        guard case .failure(_, EventsLoggerError.invalidParameters) = try await log(["date": Date()]) else {
            return XCTFail("Expected invalidParameters")
        }
        XCTAssertTrue(StubProtocol.received.isEmpty)
    }

    func testLoggerReportsServerError() async throws {
        guard case .failure(_, EventsLoggerError.failedToSendLog) = try await log([:], status: 500) else {
            return XCTFail("Expected failedToSendLog")
        }
    }

    func testCancelledRequestIsReleased() {
        let logger = EventsLogger(configuration: Configuration(), sessionConfiguration: StubProtocol.configuration)
        let cancellable = logger.log(withName: "event", parameters: [:])
        cancellable?.cancel()
        XCTAssertTrue(logger.cancellableStoreQueue.sync { logger.storage.isEmpty })
    }

    func testLoggerIsReleased() {
        var logger: EventsLogger? = EventsLogger(configuration: Configuration(),
                                                 sessionConfiguration: StubProtocol.configuration)
        logger?.log(withName: "event", parameters: [:])
        weak var released = logger
        logger = nil
        let gone = expectation(for: NSPredicate { _, _ in released == nil }, evaluatedWith: nil)
        wait(for: [gone], timeout: 5)
    }
}
