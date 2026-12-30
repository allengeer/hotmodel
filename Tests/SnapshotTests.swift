import XCTest
@testable import HotModel

final class SnapshotTests:XCTestCase {
    func testRoundTrip() throws {
        let snapshot = Snapshot(refreshed:Date(),entries:[.init(name:"test",version:"abc",status:"Archived")])
        let data = try JSONEncoder().encode(snapshot)
        XCTAssertEqual(try JSONDecoder().decode(Snapshot.self,from:data).entries.first?.version,"abc")
        XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("token"))
    }
}
