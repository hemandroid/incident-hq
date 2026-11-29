import XCTest
@testable import IncidentApple

final class TimedRingTests: XCTestCase {
    func testKeepsNewestCapacityEntriesOldestFirst() {
        let ring = TimedRing(capacity: 50, key: "m")
        for i in 0..<60 { ring.add("msg \(i)") }
        let entries = ring.snapshot()
        XCTAssertEqual(entries.count, 50)
        XCTAssertEqual(entries.first?["m"], "msg 10")
        XCTAssertEqual(entries.last?["m"], "msg 59")
        XCTAssertEqual(entries.map { $0["m"]! }, (10..<60).map { "msg \($0)" })
    }

    func testEntryCarriesIsoTimeAndKey() {
        let ring = TimedRing(capacity: 20, key: "screen")
        ring.add("cart", now: Date(timeIntervalSince1970: 1_764_000_000))
        XCTAssertEqual(ring.snapshot(), [["t": "2025-11-24T16:00:00.000Z", "screen": "cart"]])
    }

    func testConcurrentAddsNeverExceedCapacity() {
        let ring = TimedRing(capacity: 20, key: "m")
        DispatchQueue.concurrentPerform(iterations: 200) { ring.add("m\($0)") }
        XCTAssertEqual(ring.snapshot().count, 20)
    }
}
