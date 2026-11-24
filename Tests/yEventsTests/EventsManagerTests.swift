import XCTest
@testable import yEvents

class EventsManagerIOSTests: TemporaryDirectoryTestCase {
    private let monitor = ConnectivityMonitorTest()
    private let spy = SenderSpy()

    private func makeManager(online: Bool) -> EventsManager<String> {
        monitor.isOn = online
        let manager = EventsManager(connectivityMonitor: monitor, eventsQueue: makeQueue(String.self))
        manager.eventsQueue.logsStorage.numberOfElementsPerChunk = 2
        manager.sendEventClosure = { [spy] event in try await spy.send(event) }
        return manager
    }

    func testFromConnectedToDisconnected() async throws {
        let manager = makeManager(online: true)
        for i in 1...4 { manager.logEvent(event: "test\(i)") }
        try await waitForDrain(manager)
        XCTAssertEqual("", manager.eventsQueue.logsStorage.dataDescriptionShort)

        monitor.changeConnectionState(state: false)
        for i in 5...8 { manager.logEvent(event: "test\(i)") }
        XCTAssertEqual("chunk1:test5|test6|chunk2:test7|test8|",
                       manager.eventsQueue.logsStorage.dataDescriptionShort)

        monitor.changeConnectionState(state: true)
        try await waitForDrain(manager)
        XCTAssertEqual("", manager.eventsQueue.logsStorage.dataDescriptionShort)
        let sent = await spy.sent
        XCTAssertEqual((1...8).map { "test\($0)" }, sent)
    }

    func testFailedSendKeepsEventsInOrder() async throws {
        let manager = makeManager(online: false)
        for i in 1...3 { manager.logEvent(event: "test\(i)") }
        await spy.setFailing(true)
        monitor.changeConnectionState(state: true)
        try await waitForDrain(manager)
        XCTAssertEqual(3, manager.eventsQueue.size)
        let attempts = await spy.attempts
        XCTAssertEqual(1, attempts, "A failure must stop the drain")

        await spy.setFailing(false)
        manager.checkConnection()
        try await waitForDrain(manager)
        XCTAssertEqual(0, manager.eventsQueue.size)
        let sent = await spy.sent
        XCTAssertEqual(["test1", "test2", "test3"], sent)
    }

    func testUnsetSenderKeepsEvents() async throws {
        let manager = EventsManager(connectivityMonitor: monitor, eventsQueue: makeQueue(String.self))
        manager.logEvent(event: "test")
        try await waitForDrain(manager)
        XCTAssertEqual(1, manager.eventsQueue.size)
    }

    func testEventStaysQueuedWhileSending() async throws {
        let manager = makeManager(online: true)
        let queue = manager.eventsQueue
        let spy = self.spy
        manager.sendEventClosure = { _ in try await spy.send("\(queue.size)") }
        manager.logEvent(event: "test")
        try await waitForDrain(manager)
        let sizes = await spy.sent
        XCTAssertEqual(["1"], sizes)
        XCTAssertEqual(0, queue.size)
    }

    func testDeliveredEventIsNotSentAgain() async throws {
        let manager = makeManager(online: false)
        manager.logEvent(event: "test1")
        manager.logEvent(event: "test2")
        let storage = manager.eventsQueue.logsStorage
        // As left by a crash between the send and the removal.
        try storage.markDelivered(id: XCTUnwrap(storage.front).id)
        monitor.changeConnectionState(state: true)
        try await waitForDrain(manager)
        let sent = await spy.sent
        XCTAssertEqual(["test2"], sent)
    }

    func testConcurrentLogsAreSentExactlyOnce() async throws {
        let manager = makeManager(online: true)
        DispatchQueue.concurrentPerform(iterations: 100) { manager.logEvent(event: "\($0)") }
        try await waitForDrain(manager)
        let sent = await spy.sent
        XCTAssertEqual(100, sent.count)
        XCTAssertEqual(Set((0..<100).map(String.init)), Set(sent))
    }

    func testTwoManagersOnTheSameQueueDoNotSendTwice() async throws {
        let first = makeManager(online: false)
        let otherMonitor = ConnectivityMonitorTest()
        let second = EventsManager(connectivityMonitor: otherMonitor, eventsQueue: makeQueue(String.self))
        second.sendEventClosure = first.sendEventClosure
        for i in 1...20 { first.logEvent(event: "test\(i)") }
        monitor.changeConnectionState(state: true)
        otherMonitor.changeConnectionState(state: true)
        try await waitForDrain(first)
        let sent = await spy.sent
        XCTAssertEqual((1...20).map { "test\($0)" }, sent)
    }

    func testTriggerDuringFailingSendIsNotLost() async throws {
        let manager = makeManager(online: false)
        manager.logEvent(event: "test")
        let spy = self.spy
        let started = expectation(description: "first send started")
        started.assertForOverFulfill = false
        let attempts = Counter()
        manager.sendEventClosure = { event in
            if await attempts.next() == 1 {
                started.fulfill()
                try await Task.sleep(nanoseconds: 200_000_000)
                throw SenderSpy.Failure()
            }
            try await spy.send(event)
        }
        monitor.changeConnectionState(state: true)
        await fulfillment(of: [started], timeout: 5)
        manager.checkConnection()
        try await waitForDrain(manager)
        let sent = await spy.sent
        XCTAssertEqual(["test"], sent)
    }

    func testEventLoggedByFailingSenderDoesNotLoop() async throws {
        let manager = makeManager(online: true)
        let spy = self.spy
        await spy.setFailing(true)
        manager.sendEventClosure = { [unowned manager] event in
            manager.logEvent(event: "send failed")
            try await spy.send(event)
        }
        // Setting the sender starts a drain: one still running would retry once more.
        try await waitForDrain(manager)
        manager.logEvent(event: "test")
        try await waitForDrain(manager)
        let attempts = await spy.attempts
        XCTAssertEqual(1, attempts)
        XCTAssertEqual(2, manager.eventsQueue.size)
    }

    func testEventDroppedWhileSendingDoesNotRemoveTheNextOne() async throws {
        let manager = makeManager(online: true)
        let queue = manager.eventsQueue
        let spy = self.spy
        manager.sendEventClosure = { event in
            if event == "test1" {
                queue.clear()
                _ = queue.add(element: "test2")
            }
            try await spy.send(event)
        }
        manager.logEvent(event: "test1")
        try await waitForDrain(manager)
        let sent = await spy.sent
        XCTAssertEqual(["test1", "test2"], sent)
    }

    func testSettingTheSenderSendsQueuedEvents() async throws {
        _ = makeQueue(String.self).add(element: "test")
        let manager = makeManager(online: true)
        try await waitForDrain(manager)
        let sent = await spy.sent
        XCTAssertEqual(["test"], sent)
    }

    func testLogEventReportsStorageFailure() throws {
        // A file where the directory should be.
        try Data().write(to: directory)
        let manager = makeManager(online: false)
        XCTAssertFalse(manager.logEvent(event: "test"))
    }
}

private actor Counter {
    private var value = 0

    func next() -> Int {
        value += 1
        return value
    }
}
