import XCTest
@testable import HotModel

final class HotTests: XCTestCase {
    @MainActor func testMenuAndDailyState() throws {
        XCTAssertNotNil(Bundle.main.url(forResource:"MenuMark",withExtension:"png"))
        XCTAssertTrue(StatusIcon.mark.isTemplate)
        XCTAssertEqual(StatusIcon.mark.size.width,18)
        let app = Coordinator()
        let picks = [HotFeed.Pick(repo:"example/test",reason:"Trend")]
        app.state.hotFeed = HotFeed(date:.now,picks:picks)
        XCTAssertEqual(app.today,picks)
        app.state.hotFeed = HotFeed(date:.distantPast,picks:picks)
        XCTAssertTrue(app.today.isEmpty)
        XCTAssertNil(try JSONDecoder().decode(Snapshot.self,from:Data(#"{"entries":[]}"#.utf8)).pick)
    }

    func testRanking() throws {
        let rows = try (1...3).map { i in
            let json = #"{"id":"org/m\#(i)","tags":["gguf"],"trendingScore":\#(4-i).99999999999999,"evalResults":[{"data":{"dataset":{"id":"Idavidrein/gpqa","task_id":"diamond"},"value":\#(i)}}]}"#
            return try JSONDecoder().decode(HotFeed.Candidate.self,from:Data(json.utf8))
        }
        let result = HotFeed.rank(rows,now:.now)
        let improved = HotFeed.rank(rows,now:.now,records:["Idavidrein/gpqa/diamond":2])
        XCTAssertTrue(improved.picks.first!.reason.contains("New local high"))
        XCTAssertEqual(result.picks.first?.repo,"org/m3")
        XCTAssertTrue(result.picks.first!.reason.contains("highest of 3"))
        XCTAssertEqual(HotFeed.rank(Array(rows.prefix(2)),now:.now).picks.first?.repo,"org/m1")
    }
}
