import Foundation

enum StorageError: Error {
    case noSuchElement
}

/// Shared by every storage, so instances that use the same directory cannot interleave.
private let storageLock = NSRecursiveLock()

/// An element with the identity used to recognize it once it has been delivered.
struct StoredElement<T: Codable & Sendable>: Codable, Sendable {
    let id: UUID
    let value: T
}

/// FIFO persisted on disk.
///
/// Terminology:
/// - **chunk**: a file holding up to `numberOfElementsPerChunk` elements of the queue.
/// - **element**: any object included in the queue.
///
/// Nothing is cached: every operation reads the files again, under a lock. Chunks are written
/// atomically. A chunk that cannot be decoded is deleted when it reaches the front, so it loses
/// its own events but never blocks the queue. A chunk that cannot be *read* (for example because
/// the device is locked) is kept, and the queue waits.
final class LogsStorage<T: Codable & Sendable>: @unchecked Sendable {
    var numberOfElementsPerChunk = 10
    var maxNumOfChunks = 100

    let directory: URL

    private let chunkExtension = "chunk"
    private var deliveredMarker: URL { directory.appendingPathComponent("front.delivered") }

    /// - parameter directory: where the chunks live. It must be used by this queue only.
    /// - parameter legacyDirectory: the directory used up to version 2.x, whose chunks are imported.
    init(directory: URL, legacyDirectory: URL? = nil) {
        self.directory = directory
        if let legacyDirectory = legacyDirectory {
            importLegacyChunks(from: legacyDirectory)
        }
    }

    /// Storage in its default location, inside Application Support.
    convenience init(queueName: String? = nil) {
        let name = queueName ?? String(describing: T.self)
        self.init(directory: StorageLocation.directory(queueName: name),
                  legacyDirectory: StorageLocation.legacyDirectory)
    }

    // MARK: - Reading

    var size: Int {
        locked {
            chunkNames.reduce(0) { $0 + ((try? readChunk($1).count) ?? 0) }
        }
    }

    var isEmpty: Bool { front == nil }

    var frontElement: T? { front?.value }

    /// The first element that can be read. Chunks that cannot be decoded are deleted on the way.
    var front: StoredElement<T>? {
        locked { frontChunk()?.elements.first }
    }

    /// Chunks state in the filesystem (for tests).
    var dataDescriptionShort: String {
        locked {
            chunkNames.enumerated().map { position, name in
                let elements = (try? readChunk(name)) ?? []
                return "chunk\(position + 1):" + elements.map { "\($0.value)|" }.joined()
            }.joined()
        }
    }

    // MARK: - Writing

    func append(element: T) -> Bool {
        locked {
            let stored = StoredElement(id: UUID(), value: element)
            do {
                if let rear = chunkNames.last,
                   var elements = try? readChunk(rear),
                   elements.count < numberOfElementsPerChunk {
                    elements.append(stored)
                    try writeChunk(rear, elements)
                    return true
                }
                // Stored before dropping the oldest chunks: a failed write must not lose them.
                try writeChunk(nextChunkName(), [stored])
                for name in chunkNames.dropLast(maxNumOfChunks) {
                    try? deleteChunk(name)
                }
                return true
            } catch {
                return false
            }
        }
    }

    func append(elements: [T]) -> Bool {
        var result = true
        for element in elements where !append(element: element) {
            result = false
        }
        return result
    }

    /// Reads and removes the front element.
    func popFront() throws -> T {
        try locked {
            guard let element = front else { throw StorageError.noSuchElement }
            try removeFront(id: element.id)
            return element.value
        }
    }

    /// Removes the front element if it is still the one with the given id. The front changes
    /// while an event is being sent if the queue is cleared or its oldest chunk is dropped.
    func removeFront(id: UUID) throws {
        try locked {
            guard let chunk = frontChunk(), chunk.elements.first?.id == id else { return }
            let remaining = Array(chunk.elements.dropFirst())
            if remaining.isEmpty {
                try deleteChunk(chunk.name)
            } else {
                try writeChunk(chunk.name, remaining)
            }
            try? FileManager.default.removeItem(at: deliveredMarker)
        }
    }

    /// Deletes the events of this queue, and nothing else.
    func clear() {
        locked {
            chunkNames.forEach { try? deleteChunk($0) }
            try? FileManager.default.removeItem(at: deliveredMarker)
        }
    }

    // MARK: - Delivery marker

    /// Records that an element was sent. The marker holds the id, so one left behind by a crash
    /// cannot be mistaken for the delivery of the following element.
    func markDelivered(id: UUID) throws {
        try locked {
            try prepareDirectory()
            try Data(id.uuidString.utf8).write(to: deliveredMarker, options: .atomic)
        }
    }

    func isDelivered(id: UUID) -> Bool {
        locked {
            guard let data = try? Data(contentsOf: deliveredMarker) else { return false }
            return String(decoding: data, as: UTF8.self) == id.uuidString
        }
    }

    // MARK: - Chunks

    private func locked<R>(_ body: () throws -> R) rethrows -> R {
        storageLock.lock()
        defer { storageLock.unlock() }
        return try body()
    }

    /// Names are increasing integers. Any other file in the directory is ignored.
    private var chunkNames: [UInt64] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                                                                  includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == chunkExtension }
            .compactMap { UInt64($0.deletingPathExtension().lastPathComponent) }
            .sorted()
    }

    /// Nanoseconds, moved past the last chunk so that names never collide or go backwards.
    private func nextChunkName() -> UInt64 {
        let now = UInt64(max(0, Date().timeIntervalSince1970) * 1_000_000_000)
        guard let last = chunkNames.last else { return now }
        return max(now, last + 1)
    }

    private func frontChunk() -> (name: UInt64, elements: [StoredElement<T>])? {
        for name in chunkNames {
            do {
                let elements = try readChunk(name)
                if !elements.isEmpty { return (name, elements) }
                try deleteChunk(name)
            } catch is DecodingError {
                try? deleteChunk(name)
            } catch {
                return nil
            }
        }
        return nil
    }

    private func url(_ name: UInt64) -> URL {
        directory.appendingPathComponent("\(name).\(chunkExtension)")
    }

    private func readChunk(_ name: UInt64) throws -> [StoredElement<T>] {
        try JSONDecoder().decode([StoredElement<T>].self, from: Data(contentsOf: url(name)))
    }

    private func writeChunk(_ name: UInt64, _ elements: [StoredElement<T>]) throws {
        let data = try JSONEncoder().encode(elements)
        try prepareDirectory()
        try data.write(to: url(name), options: .atomic)
    }

    private func deleteChunk(_ name: UInt64) throws {
        try FileManager.default.removeItem(at: url(name))
    }

    private func prepareDirectory() throws {
        guard !FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = directory
        try? url.setResourceValues(values)
    }

    // MARK: - Migration from 2.x

    /// Imports the chunks of version 2.x that decode as `[T]`. Their directory could also hold
    /// files of the host app or of another queue: whatever does not match is left untouched.
    /// The new name derives from the old one, so an interrupted import can be repeated.
    private func importLegacyChunks(from legacyDirectory: URL) {
        locked {
            let files = (try? FileManager.default.contentsOfDirectory(at: legacyDirectory,
                                                                      includingPropertiesForKeys: nil)) ?? []
            for file in files {
                guard let name = legacyChunkName(file.lastPathComponent),
                      let data = try? Data(contentsOf: file),
                      let values = try? JSONDecoder().decode([T].self, from: data) else { continue }
                do {
                    if !values.isEmpty {
                        try writeChunk(name, values.map { StoredElement(id: UUID(), value: $0) })
                    }
                    try FileManager.default.removeItem(at: file)
                } catch {
                    continue
                }
            }
        }
    }

    /// 2.x named chunks with `timeIntervalSince1970`, for example `1655300000.123456`.
    private func legacyChunkName(_ name: String) -> UInt64? {
        guard name.range(of: #"^[0-9]{10}(\.[0-9]+)?$"#, options: .regularExpression) != nil,
              let seconds = Double(name) else { return nil }
        return UInt64(seconds * 1_000_000_000)
    }
}

enum StorageLocation {
    static func directory(queueName: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let name = queueName.addingPercentEncoding(withAllowedCharacters: allowed) ?? queueName
        return base(.applicationSupportDirectory)
            .appendingPathComponent("it.intesys.yevents", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
    }

    static var legacyDirectory: URL {
        base(.documentDirectory).appendingPathComponent("logs", isDirectory: true)
    }

    private static func base(_ directory: FileManager.SearchPathDirectory) -> URL {
        FileManager.default.urls(for: directory, in: .userDomainMask)[0]
    }
}
