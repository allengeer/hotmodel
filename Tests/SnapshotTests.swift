import XCTest
@testable import HotModel

final class SnapshotTests:XCTestCase {
    func testEmbeddedWidgetResources() throws {
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widget = try XCTUnwrap(Bundle(url:plugins.appendingPathComponent("HotModelWidget.appex")))
        let name = try XCTUnwrap(widget.object(forInfoDictionaryKey:"CFBundleIconFile") as? String)
        XCTAssertNotNil(widget.url(forResource:name,withExtension:nil))
        XCTAssertNotNil(widget.url(forResource:"Assets",withExtension:"car"))
        XCTAssertEqual(widget.object(forInfoDictionaryKey:"SharedGroup") as? String,
                       Bundle.main.object(forInfoDictionaryKey:"SharedGroup") as? String)
    }

    func testRoundTrip() throws {
        let snapshot = Snapshot(refreshed:Date(),entries:[.init(name:"test",version:"abc",status:"Archived")])
        let data = try JSONEncoder().encode(snapshot)
        XCTAssertEqual(try JSONDecoder().decode(Snapshot.self,from:data).entries.first?.version,"abc")
        XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("token"))
    }
}
