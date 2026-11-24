import XCTest
@testable import yEvents

class StorageRobustnessTests: TemporaryDirectoryTestCase {
    private var legacy: URL { directory.appendingPathComponent("legacy", isDirectory: true) }
    private var current: URL { directory.appendingPathComponent("current", isDirectory: true) }

    private func writeLegacy(_ name: String, _ content: String) throws {
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data(content.utf8).write(to: legacy.appendingPathComponent(name))
    }

    private func corrupt(_ file: URL) throws {
        try Data("not json".utf8).write(to: file)
    }

    func testConcurrentAppendsAreAllStored() {
        // Two instances on the same directory.
        let queues = [makeQueue(Int.self), makeQueue(Int.self)]
        DispatchQueue.concurrentPerform(iterations: 500) { _ = queues[$0 % 2].add(element: $0) }
        var found = Set<Int>()
        while let element = queues[0].poll() { found.insert(element) }
        XCTAssertEqual(Set(0..<500), found)
    }

    func testConcurrentPollsReturnEachElementOnce() {
        let queue = makeQueue(Int.self)
        _ = queue.addAll(elements: Array(0..<100))
        let lock = NSLock()
        var found = [Int]()
        DispatchQueue.concurrentPerform(iterations: 100) { _ in
            if let element = queue.poll() {
                lock.lock()
                found.append(element)
                lock.unlock()
            }
        }
        XCTAssertEqual(Array(0..<100), found.sorted())
    }

    func testCorruptFrontChunkIsSkipped() throws {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 1
        _ = queue.addAll(elements: ["test1", "test2"])
        try corrupt(chunkFiles()[0])
        XCTAssertEqual(1, queue.size)
        XCTAssertEqual("test2", queue.poll())
        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual([], try chunkFiles())
    }

    func testCorruptRearChunkDoesNotBlockAppend() throws {
        let queue = makeQueue(String.self)
        _ = queue.add(element: "test1")
        try corrupt(chunkFiles()[0])
        XCTAssertTrue(queue.add(element: "test2"))
        XCTAssertEqual("test2", queue.poll())
    }

    func testUnreadableChunkIsKept() throws {
        let queue = makeQueue(String.self)
        _ = queue.add(element: "test1")
        let file = try chunkFiles()[0]
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        XCTAssertNil(queue.poll())
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        XCTAssertEqual("test1", queue.poll())
    }

    func testStaleMarkerDoesNotHideTheNextElement() throws {
        let queue = makeQueue(String.self)
        _ = queue.addAll(elements: ["test1", "test2"])
        let storage = queue.logsStorage
        let first = try XCTUnwrap(storage.front)
        try storage.removeFront(id: first.id)
        try storage.markDelivered(id: first.id)
        XCTAssertFalse(storage.isDelivered(id: try XCTUnwrap(storage.front).id))
    }

    func testForeignFilesAreIgnoredAndKept() throws {
        let queue = makeQueue(String.self)
        _ = queue.add(element: "test1")
        let foreign = directory.appendingPathComponent("app.log")
        try Data("x".utf8).write(to: foreign)
        XCTAssertEqual("test1", queue.peek())
        queue.clear()
        XCTAssertTrue(queue.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: foreign.path))
    }

    func testDirectoryIsExcludedFromBackup() throws {
        _ = makeQueue(String.self).add(element: "test1")
        let values = try URL(fileURLWithPath: directory.path).resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(true, values.isExcludedFromBackup)
    }

    func testDefaultDirectories() {
        XCTAssertTrue(LogsStorage<String>().directory.path
            .hasSuffix("Library/Application Support/it.intesys.yevents/String"))
        XCTAssertNotEqual(LogsStorage<String>().directory, LogsStorage<Int>().directory)
        let name = StorageLocation.directory(queueName: "../a/b").lastPathComponent
        XCTAssertFalse(name.contains("/"))
        XCTAssertFalse(name.contains("."))
    }

    func testLegacyChunksAreImportedInOrder() throws {
        try writeLegacy("1655300000.5", #"["test1","test2"]"#)
        try writeLegacy("1655300001.123456", #"["test3"]"#)
        let storage = LogsStorage<String>(directory: current, legacyDirectory: legacy)
        _ = storage.append(element: "test4")
        XCTAssertEqual("chunk1:test1|test2|chunk2:test3|test4|", storage.dataDescriptionShort)
        XCTAssertEqual([], try FileManager.default.contentsOfDirectory(atPath: legacy.path))

        let reopened = LogsStorage<String>(directory: current, legacyDirectory: legacy)
        XCTAssertEqual(4, reopened.size)
    }

    func testLegacyImportLeavesOtherFilesUntouched() throws {
        try writeLegacy("1655300000.5", "[1,2]")
        try writeLegacy("app.log", #"["mine"]"#)
        let storage = LogsStorage<String>(directory: current, legacyDirectory: legacy)
        XCTAssertTrue(storage.isEmpty)
        XCTAssertEqual(["1655300000.5", "app.log"],
                       try FileManager.default.contentsOfDirectory(atPath: legacy.path).sorted())
    }
}
