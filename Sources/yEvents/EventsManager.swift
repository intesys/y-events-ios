import Foundation

/// The errors of `EventsManager`.
public enum EventsManagerError: Error {
    /// `sendEventClosure` was not set.
    case senderNotSet
}

/**
 Stores events on disk and sends them when the device is online.

 Delivery is *at least once*. An event leaves the queue only after `sendEventClosure` returns. If it
 throws, the event stays queued and the drain stops until the next `logEvent`, `checkConnection` or
 connectivity change. An event can be sent twice if the app dies between the send and its recording.

 The queue keeps about 1000 events; past that, the oldest ones are dropped.
 */
public final class EventsManager<T: Codable & Sendable>: @unchecked Sendable {
    let eventsQueue: LogsQueue<T>
    let connectivityMonitor: ConnectivityMonitor

    private var observerID: UUID?
    // Recursive: a custom monitor may notify its state from inside `start`.
    private let closuresLock = NSRecursiveLock()
    private var sender: @Sendable (T) async throws -> Void = { _ in throw EventsManagerError.senderNotSet }
    private var queueChanged: @Sendable (Int) -> Void = { _ in }
    private var connectionStatusChanged: @Sendable (Bool) -> Void = { _ in }

    /**
     Sends one event, off the main thread. It must return only once the event was delivered, throw
     if it was not, and have its own timeout: the queue waits for it. The default one throws, so an
     unset sender does not lose events. Setting it sends the events already queued.
     */
    public var sendEventClosure: @Sendable (T) async throws -> Void {
        get { withClosuresLock { sender } }
        set {
            withClosuresLock { sender = newValue }
            if connectivityMonitor.isConnected { sendEvents() }
        }
    }

    /// Receives the queue size, on the thread of `logEvent` or on a background one.
    public var eventsQueueChangedClosure: @Sendable (Int) -> Void {
        get { withClosuresLock { queueChanged } }
        set { withClosuresLock { queueChanged = newValue } }
    }

    /// Receives the connection state, on the thread that triggered the check or on a background one.
    public var connectionStatusChangedClosure: @Sendable (Bool) -> Void {
        get { withClosuresLock { connectionStatusChanged } }
        set { withClosuresLock { connectionStatusChanged = newValue } }
    }

    /**
     - parameter connectivityMonitor: tells when the device is online.
     - parameter queueName: identifies the queue on disk. The default is the name of `T`: pass a
     stable name if the type could be renamed, or if two types share the same name. Managers with
     the same name share the queue, so they must use the same event type.
     */
    public convenience init(connectivityMonitor: ConnectivityMonitor = ConnectivityMonitor.shared,
                            queueName: String? = nil) {
        self.init(connectivityMonitor: connectivityMonitor,
                  eventsQueue: LogsQueue(logsStorage: LogsStorage(queueName: queueName)))
    }

    init(connectivityMonitor: ConnectivityMonitor, eventsQueue: LogsQueue<T>) {
        self.connectivityMonitor = connectivityMonitor
        self.eventsQueue = eventsQueue
        resume()
    }

    deinit {
        if let observerID = observerID {
            connectivityMonitor.removeObserver(observerID)
        }
    }

    /// Stops reacting to connectivity changes. Other managers on the same monitor are not affected,
    /// and `logEvent` and `checkConnection` still send the queue.
    public func pause() {
        let id: UUID? = withClosuresLock {
            defer { observerID = nil }
            return observerID
        }
        if let id = id { connectivityMonitor.removeObserver(id) }
    }

    /// Reacts again to connectivity changes. Does nothing if not paused.
    public func resume() {
        withClosuresLock {
            guard observerID == nil else { return }
            observerID = connectivityMonitor.addObserver { [weak self] state in
                self?.update(isConnected: state)
            }
        }
    }

    /// Sends the queue if the device is online.
    public func checkConnection() {
        update(isConnected: connectivityMonitor.isConnected)
    }

    /**
     Stores the event and, when the device is online, schedules the drain of the queue.

     - returns: false if the event could not be stored. The queue is left unchanged.
     */
    @discardableResult
    public func logEvent(event: T) -> Bool {
        let stored = eventsQueue.add(element: event)
        eventsQueueChangedClosure(eventsQueue.size)
        checkConnection()
        return stored
    }

    private func update(isConnected: Bool) {
        if isConnected {
            sendEvents()
        }
        connectionStatusChangedClosure(isConnected)
    }

    private func sendEvents() {
        guard !DrainContext.isSending else { return }
        DrainGate.shared.run(key: drainKey) { await self.drainQueue() }
    }

    var drainKey: String { eventsQueue.logsStorage.directory.standardizedFileURL.path }

    private func drainQueue() async {
        let storage = eventsQueue.logsStorage
        while let event = storage.front {
            if !storage.isDelivered(id: event.id) {
                let send = sendEventClosure
                do {
                    try await DrainContext.$isSending.withValue(true) {
                        try await send(event.value)
                    }
                } catch {
                    return
                }
                // If this fails the removal below can still succeed.
                try? storage.markDelivered(id: event.id)
            }
            do {
                try storage.removeFront(id: event.id)
            } catch {
                return
            }
            eventsQueueChangedClosure(eventsQueue.size)
        }
    }

    private func withClosuresLock<R>(_ body: () -> R) -> R {
        closuresLock.lock()
        defer { closuresLock.unlock() }
        return body()
    }
}
