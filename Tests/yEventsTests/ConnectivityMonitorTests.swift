import XCTest
@testable import yEvents

class ConnectivityMonitorTests: TemporaryDirectoryTestCase {

    private final class States: @unchecked Sendable {
        private let lock = NSLock()
        private var values = [Bool]()

        func add(_ value: Bool) {
            lock.lock()
            values.append(value)
            lock.unlock()
        }

        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return values.count
        }
    }

    private final class NotifyingMonitor: ConnectivityMonitor, @unchecked Sendable {
        override func start() { connectionStateChanged(true) }
        override func stop() {}
    }

    private func makeManager(_ monitor: ConnectivityMonitor, states: States = States()) -> EventsManager<String> {
        let manager = EventsManager(connectivityMonitor: monitor, eventsQueue: makeQueue(String.self))
        manager.connectionStatusChangedClosure = { states.add($0) }
        return manager
    }

    func testRealMonitorRestartsAfterStop() async {
        let monitor = ConnectivityMonitor()
        for round in 1...2 {
            let updated = expectation(description: "update \(round)")
            updated.assertForOverFulfill = false
            let id = monitor.addObserver { _ in updated.fulfill() }
            await fulfillment(of: [updated], timeout: 5)
            monitor.removeObserver(id)
        }
    }

    func testEveryManagerIsNotified() {
        let monitor = ConnectivityMonitorTest()
        let first = States(), second = States()
        let managers = [makeManager(monitor, states: first), makeManager(monitor, states: second)]
        monitor.changeConnectionState(state: false)
        XCTAssertEqual([1, 1], [first.count, second.count])
        withExtendedLifetime(managers) {}
    }

    func testPauseAffectsOnlyItsManager() {
        let monitor = ConnectivityMonitorTest()
        let first = States(), second = States()
        let paused = makeManager(monitor, states: first)
        let active = makeManager(monitor, states: second)
        paused.pause()
        monitor.changeConnectionState(state: false)
        XCTAssertEqual([0, 1], [first.count, second.count])
        XCTAssertEqual(0, monitor.stops)
        paused.resume()
        monitor.changeConnectionState(state: false)
        XCTAssertEqual([1, 2], [first.count, second.count])
        withExtendedLifetime(active) {}
    }

    func testPauseAndResumeAreIdempotent() {
        let monitor = ConnectivityMonitorTest()
        let states = States()
        let manager = makeManager(monitor, states: states)
        manager.pause()
        manager.pause()
        XCTAssertEqual(1, monitor.stops)
        manager.resume()
        manager.resume()
        monitor.changeConnectionState(state: false)
        XCTAssertEqual(1, states.count)
    }

    func testReleasedManagerStopsObserving() {
        let monitor = ConnectivityMonitorTest()
        var manager: EventsManager<String>? = makeManager(monitor)
        weak var released = manager
        manager = nil
        XCTAssertNil(released)
        XCTAssertEqual(1, monitor.stops)
    }

    func testMonitorNotifyingFromStartDoesNotDeadlock() {
        let done = expectation(description: "created")
        let directory = self.directory!
        DispatchQueue.global().async {
            let queue = LogsQueue(logsStorage: LogsStorage<String>(directory: directory))
            _ = EventsManager(connectivityMonitor: NotifyingMonitor(), eventsQueue: queue)
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }
}
