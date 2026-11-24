import Foundation

final class LogsQueue<T: Codable & Sendable>: Sendable {
    let logsStorage: LogsStorage<T>

    init(logsStorage: LogsStorage<T> = LogsStorage<T>()) {
        self.logsStorage = logsStorage
    }

    var size: Int { logsStorage.size }

    var isEmpty: Bool { logsStorage.isEmpty }

    func add(element: T) -> Bool {
        logsStorage.append(element: element)
    }

    func addAll(elements: [T]) -> Bool {
        logsStorage.append(elements: elements)
    }

    func offer(element: T) -> Bool {
        logsStorage.append(element: element)
    }

    func clear() {
        logsStorage.clear()
    }

    /// Removes the front element, or throws if there is none.
    func remove() throws -> T {
        try logsStorage.popFront()
    }

    /// Removes the front element, or returns nil if there is none.
    func poll() -> T? {
        try? logsStorage.popFront()
    }

    /// Returns the front element, or throws if there is none.
    func element() throws -> T {
        guard let element = logsStorage.frontElement else { throw StorageError.noSuchElement }
        return element
    }

    /// Returns the front element, or nil if there is none.
    func peek() -> T? {
        logsStorage.frontElement
    }
}
