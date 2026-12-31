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
        XCTAssertTrue(improved.picks.first!.reason.contains("previous high of 2"))
        XCTAssertEqual(result.picks.first?.repo,"org/m3")
        XCTAssertTrue(result.picks.first!.reason.contains("ranked first among 3"))
        XCTAssertTrue(result.picks.first!.reason.contains("science questions"))
        XCTAssertEqual(result.picks.first?.compactText,"First of 3 on GPQA Diamond")
        XCTAssertTrue(result.picks[1].reason.contains("#1 of 3"))
        let json = String(decoding:try JSONEncoder().encode(rows[2]),as:UTF8.self)
        let tie = try JSONDecoder().decode(HotFeed.Candidate.self,from:Data(json.replacingOccurrences(of:"m3",with:"m4").utf8))
        let tied = HotFeed.rank(rows + [tie],now:.now)
        XCTAssertTrue(tied.picks.first!.reason.contains("tied for first among 4"))
        XCTAssertEqual(HotFeed.rank(Array(rows.prefix(2)),now:.now).picks.first?.repo,"org/m1")
    }
}
