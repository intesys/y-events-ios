import XCTest
 @testable import yEvents

class LogsQueueTests: TemporaryDirectoryTestCase {
    
    func testQueueAdd() {
        let queue = makeQueue(String.self)
        queue.logsStorage.clear()
        _ = queue.add(element: "test")
        XCTAssertEqual("chunk1:test|", queue.logsStorage.dataDescriptionShort)
        queue.logsStorage.clear()
    }
    
    func testQueueAddTwice() {
        let queue = makeQueue(String.self)
        queue.logsStorage.clear()
        _ = queue.add(element: "test")
        _ = queue.add(element: "test2")
        XCTAssertEqual("chunk1:test|test2|", queue.logsStorage.dataDescriptionShort)
        queue.logsStorage.clear()
    }
    
    func testQueueAddOnFullQueue() {
        let queue = makeQueue(String.self)
        queue.logsStorage.maxNumOfChunks = 2
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.clear()
        _ = queue.add(element: "test1")
        _ = queue.add(element: "test2")
        _ = queue.add(element: "test3")
        _ = queue.add(element: "test4")
        _ = queue.add(element: "test5")
        _ = queue.add(element: "test6")
        XCTAssertEqual(
            "chunk1:test3|test4|chunk2:test5|test6|",
            queue.logsStorage.dataDescriptionShort)
        queue.logsStorage.clear()
    }
    
    func testQueueAddAll() {
        let queue = makeQueue(String.self)
        queue.logsStorage.clear()
        _ = queue.addAll(elements: ["test1", "test2", "test3"])
        XCTAssertEqual("chunk1:test1|test2|test3|", queue.logsStorage.dataDescriptionShort)
        queue.logsStorage.clear()
    }
    
    func testQueueAddAllFullQueue() {
        let queue = makeQueue(String.self)
        queue.logsStorage.maxNumOfChunks = 2
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.clear()
        _ = queue.addAll(elements: ["test1", "test2", "test3"])
        _ = queue.addAll(elements: ["test4", "test5", "test6"])
        XCTAssertEqual(
            "chunk1:test3|test4|chunk2:test5|test6|",
            queue.logsStorage.dataDescriptionShort
        )
        queue.logsStorage.clear()
    }
    
    func testQueueChunks() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()
        for i in 1...12 {
            _ = queue.add(element: String(format:"test%d", i))
        }
        XCTAssertEqual(
            "chunk1:test1|test2|chunk2:test3|test4|chunk3:test5|test6|chunk4:test7|test8|chunk5:test9|test10|chunk6:test11|test12|",
            queue.logsStorage.dataDescriptionShort
        )
        queue.logsStorage.clear()
    }
    
    func testClear() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()
        for i in 1...12 {
            _ = queue.add(element: String(format:"test%d", i))
        }
        queue.logsStorage.clear()
        XCTAssertEqual("", queue.logsStorage.dataDescriptionShort)
        queue.logsStorage.clear()
    }
    
    func testRemove() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()
        for i in 1...12 {
           _ = queue.add(element: String(format:"test%d", i))
        }
        do {
            var removed = try queue.remove()
            XCTAssertEqual("test1", removed)
            XCTAssertEqual(
                "chunk1:test2|chunk2:test3|test4|chunk3:test5|test6|chunk4:test7|test8|chunk5:test9|test10|chunk6:test11|test12|",
                queue.logsStorage.dataDescriptionShort
            )
            removed = try queue.remove()
            XCTAssertEqual("test2", removed)
            XCTAssertEqual(
                "chunk1:test3|test4|chunk2:test5|test6|chunk3:test7|test8|chunk4:test9|test10|chunk5:test11|test12|",
                queue.logsStorage.dataDescriptionShort
            )
            removed = try queue.remove()
            XCTAssertEqual("test3", removed)
            removed = try queue.remove()
            XCTAssertEqual("test4", removed)
            removed = try queue.remove()
            XCTAssertEqual("test5", removed)
            removed = try queue.remove()
            XCTAssertEqual("test6", removed)
            XCTAssertEqual(
                "chunk1:test7|test8|chunk2:test9|test10|chunk3:test11|test12|",
                queue.logsStorage.dataDescriptionShort
            )
            queue.logsStorage.clear()
        } catch {
            XCTAssertTrue(false)
        }
    }
    
    func testRemoveOnEmpty() {
        let queue = makeQueue(String.self)
        queue.logsStorage.clear()
        XCTAssertThrowsError(try queue.remove())

        XCTAssertEqual("", queue.logsStorage.dataDescriptionShort)
        queue.logsStorage.clear()
    }
     
    
    func testSize() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()

        XCTAssertEqual(0, queue.size)

        for i in 1...12 {
            _ = queue.add(element: String(format:"test%d", i))
        }

        XCTAssertEqual(12, queue.size)

        _ = queue.add(element: "test13")
        _ = queue.add(element: "test14")
        _ = queue.add(element: "test15")

        XCTAssertEqual(15, queue.size)
        queue.logsStorage.clear()
    }
    
    func testOffer() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()
        XCTAssertTrue(queue.offer(element: "test1"))
        XCTAssertTrue(queue.offer(element: "test2"))
        XCTAssertTrue(queue.offer(element: "test3"))
        XCTAssertTrue(queue.offer(element: "test4"))
        XCTAssertTrue(queue.offer(element: "test5"))
        XCTAssertEqual("chunk1:test1|test2|chunk2:test3|test4|chunk3:test5|", queue.logsStorage.dataDescriptionShort)
        queue.logsStorage.clear()
    }
    
    func testPoll() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()
        for i in 1...12 {
            _ = queue.add(element: String(format:"test%d", i))
        }
        XCTAssertEqual("test1", queue.poll())
        XCTAssertEqual(
            "chunk1:test2|chunk2:test3|test4|chunk3:test5|test6|chunk4:test7|test8|chunk5:test9|test10|chunk6:test11|test12|",
            queue.logsStorage.dataDescriptionShort
        )
        XCTAssertEqual("test2", queue.poll())
        XCTAssertEqual(
            "chunk1:test3|test4|chunk2:test5|test6|chunk3:test7|test8|chunk4:test9|test10|chunk5:test11|test12|",
            queue.logsStorage.dataDescriptionShort
        )
        queue.logsStorage.clear()
    }
    
    func testPollEmpty() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()
        XCTAssertNil(queue.poll())
        queue.logsStorage.clear()
    }
    
    func testElement() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()
        for i in 1...12 {
            _ = queue.add(element: String(format:"test%d", i))
        }
        XCTAssertEqual("test1", try queue.element())
        XCTAssertEqual("test1", try queue.element())
        XCTAssertEqual("test1", try queue.element())
        
        queue.logsStorage.clear()
    }
    
    func testElementEmpty() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()
        XCTAssertThrowsError(try queue.element())
        queue.logsStorage.clear()
    }
    
    func testPeek() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()
        for i in 1...12 {
            _ = queue.add(element: String(format:"test%d", i))
        }
        XCTAssertEqual("test1", try queue.element())
        XCTAssertEqual("test1", try queue.element())
        XCTAssertEqual("test1", try queue.element())
        queue.logsStorage.clear()
    }
    
    func testPeekEmpty() {
        let queue = makeQueue(String.self)
        queue.logsStorage.numberOfElementsPerChunk = 2
        queue.logsStorage.maxNumOfChunks = 10
        queue.logsStorage.clear()
        XCTAssertNil(queue.peek())
        queue.logsStorage.clear()
    }

    func testFirstTimeUserID() {
        UserDefaults.standard.set("", forKey: UserID.userIDKey)
        let userID = UserID.userID
        let userID2 = UserID.userID
        XCTAssertEqual(userID, userID2)
    }
    
    func testUserID() {
        let userID = UserID.userID
        let userID2 = UserID.userID
        XCTAssertEqual(userID, userID2)
    }
}
