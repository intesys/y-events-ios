import XCTest
@testable import yEvents

/// Gives every test its own empty directory.
class TemporaryDirectoryTestCase: XCTestCase {
    private(set) var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("yevents-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func makeQueue<T: Codable>(_ type: T.Type) -> LogsQueue<T> {
        LogsQueue(logsStorage: LogsStorage<T>(directory: directory))
    }

    func chunkFiles() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "chunk" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func waitForDrain<T>(_ manager: EventsManager<T>,
                         file: StaticString = #filePath,
                         line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(10)
        while DrainGate.shared.isRunning(key: manager.drainKey) {
            guard Date() < deadline else {
                XCTFail("The drain did not end", file: file, line: line)
                return
            }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
    }
}

final class ConnectivityMonitorTest: ConnectivityMonitor, @unchecked Sendable {
    var isOn = true
    private(set) var starts = 0
    private(set) var stops = 0

    override var isConnected: Bool { isOn }

    override func start() { starts += 1 }

    override func stop() { stops += 1 }

    func changeConnectionState(state: Bool) {
        isOn = state
        checkConnection()
    }
}

/// Collects the sent events and can be told to fail.
actor SenderSpy {
    struct Failure: Error {}

    private(set) var sent = [String]()
    private(set) var attempts = 0
    private var failing = false

    func setFailing(_ value: Bool) { failing = value }

    func send(_ event: String) throws {
        attempts += 1
        if failing { throw Failure() }
        sent.append(event)
    }
}
