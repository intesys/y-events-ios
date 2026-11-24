import Foundation
import Network

/**
 Tells its observers when the device goes online or offline.

 It runs while it has at least one observer. To replace it, override `start`, `stop` and
 `isConnected`, and call `connectionStateChanged(_:)` on every change.
 */
open class ConnectivityMonitor: @unchecked Sendable {

    /// The monitor used by default by every manager.
    public static let shared = ConnectivityMonitor()

    private let lock = NSLock()
    /// Keeps "add and start" and "remove and stop" from interleaving. Recursive, because `start`
    /// and `stop` can be overridden.
    private let observersLock = NSRecursiveLock()
    private let queue = DispatchQueue(label: "it.intesys.yevents.connectivity", qos: .utility)
    private var monitor: NWPathMonitor?
    private var lastState: Bool?
    private var observers = [UUID: @Sendable (Bool) -> Void]()

    public init() {}

    deinit {
        monitor?.cancel()
    }

    /// The last known state. True while it is unknown: a send that fails keeps its event queued.
    open var isConnected: Bool {
        locked { lastState ?? true }
    }

    /// Starts listening to the network. Does nothing if already started.
    open func start() {
        lock.lock()
        defer { lock.unlock() }
        guard monitor == nil else { return }
        // A cancelled NWPathMonitor cannot be restarted: every start needs a new one.
        let newMonitor = NWPathMonitor()
        newMonitor.pathUpdateHandler = { [weak self, weak newMonitor] path in
            guard let self = self, let source = newMonitor else { return }
            self.pathChanged(isConnected: path.status == .satisfied, source: source)
        }
        monitor = newMonitor
        newMonitor.start(queue: queue)
    }

    /// Stops listening to the network. Does nothing if already stopped.
    open func stop() {
        lock.lock()
        defer { lock.unlock() }
        monitor?.cancel()
        monitor = nil
        lastState = nil
    }

    /// Notifies the current state to every observer.
    public final func checkConnection() {
        connectionStateChanged(isConnected)
    }

    /// Notifies a state to every observer.
    public final func connectionStateChanged(_ isConnected: Bool) {
        let handlers = locked { Array(observers.values) }
        handlers.forEach { $0(isConnected) }
    }

    /// Adds an observer, starting the monitor with the first one.
    final func addObserver(_ handler: @escaping @Sendable (Bool) -> Void) -> UUID {
        observersLock.lock()
        defer { observersLock.unlock() }
        let id = UUID()
        locked { observers[id] = handler }
        start()
        return id
    }

    /// Removes an observer, stopping the monitor with the last one.
    final func removeObserver(_ id: UUID) {
        observersLock.lock()
        defer { observersLock.unlock() }
        let isLast: Bool = locked {
            observers.removeValue(forKey: id) != nil && observers.isEmpty
        }
        if isLast { stop() }
    }

    private func pathChanged(isConnected: Bool, source: NWPathMonitor) {
        let isCurrent: Bool = locked {
            guard monitor === source else { return false }
            lastState = isConnected
            return true
        }
        if isCurrent { connectionStateChanged(isConnected) }
    }

    private func locked<R>(_ body: () -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
