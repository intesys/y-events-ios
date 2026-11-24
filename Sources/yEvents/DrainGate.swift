import Foundation

/// Lets one drain at a time run on each queue directory, across all the managers of the process.
///
/// A drain requested while another one runs is kept and run afterwards. Only the latest one is
/// kept: a drain always empties the whole queue, so running more would be useless.
final class DrainGate: @unchecked Sendable {
    typealias Drain = @Sendable () async -> Void

    static let shared = DrainGate()

    private let lock = NSLock()
    private var running = Set<String>()
    private var pending = [String: Drain]()

    func run(key: String, drain: @escaping Drain) {
        guard begin(key: key, drain: drain) else { return }
        Task {
            var next: Drain? = drain
            while let current = next {
                await current()
                next = end(key: key)
            }
        }
    }

    func isRunning(key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return running.contains(key)
    }

    private func begin(key: String, drain: @escaping Drain) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if running.insert(key).inserted { return true }
        pending[key] = drain
        return false
    }

    /// Returns the drain to run next. Without one, the key is released.
    private func end(key: String) -> Drain? {
        lock.lock()
        defer { lock.unlock() }
        let next = pending.removeValue(forKey: key)
        if next == nil { running.remove(key) }
        return next
    }
}

enum DrainContext {
    /// True inside a sender. An event logged there must not request another drain: the current
    /// one already picks it up, and after a failure it would retry endlessly.
    @TaskLocal static var isSending = false
}
