import SwiftUI
import yEvents

@main
struct DemoApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct DemoEvent: Codable, Sendable {
    let name: String
}

/// Lets the demo go offline without touching the device.
final class SimulatedMonitor: ConnectivityMonitor, @unchecked Sendable {
    private let lock = NSLock()
    private var online = true

    override var isConnected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return online
    }

    override func start() {}

    override func stop() {}

    func setOnline(_ value: Bool) {
        lock.lock()
        online = value
        lock.unlock()
        connectionStateChanged(value)
    }
}

/// Stands in for a backend. In a real app use `manager.useHTTPSender(url:)`.
actor FakeBackend {
    struct Unavailable: Error {}

    private var failing = false

    func setFailing(_ value: Bool) { failing = value }

    func deliver(_ event: DemoEvent) async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
        if failing { throw Unavailable() }
    }
}

@MainActor
final class DemoModel: ObservableObject {
    @Published private(set) var queued = 0
    @Published private(set) var delivered = [String]()
    @Published var online = true { didSet { monitor.setOnline(online) } }
    @Published var failing = false { didSet { setFailing(failing) } }
    @Published var paused = false { didSet { paused ? manager.pause() : manager.resume() } }

    private let monitor = SimulatedMonitor()
    private let backend = FakeBackend()
    private let manager: EventsManager<DemoEvent>
    private var counter = 0

    init() {
        manager = EventsManager(connectivityMonitor: monitor, queueName: "demo")
        manager.eventsQueueChangedClosure = { [weak self] size in
            Task { @MainActor in self?.queued = size }
        }
        manager.sendEventClosure = { [weak self, backend] event in
            try await backend.deliver(event)
            await self?.didDeliver(event)
        }
    }

    func log() {
        counter += 1
        manager.logEvent(event: DemoEvent(name: "event \(counter)"))
    }

    func retry() {
        manager.checkConnection()
    }

    private func didDeliver(_ event: DemoEvent) {
        delivered.insert(event.name, at: 0)
    }

    private func setFailing(_ value: Bool) {
        Task { await backend.setFailing(value) }
    }
}

struct ContentView: View {
    @StateObject private var model = DemoModel()

    var body: some View {
        List {
            Section("Simulation") {
                Toggle("Online", isOn: $model.online)
                Toggle("Server fails", isOn: $model.failing)
                Toggle("Paused", isOn: $model.paused)
            }
            Section("Queue") {
                Text("Queued: \(model.queued)")
                Button("Log an event", action: model.log)
                Button("Check connection", action: model.retry)
            }
            Section("Delivered: \(model.delivered.count)") {
                ForEach(Array(model.delivered.enumerated()), id: \.offset) { _, name in
                    Text(name)
                }
            }
        }
    }
}
