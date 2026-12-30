import XCTest
@testable import HotModel

final class SchedulerTests:XCTestCase {
    func testWake() {
        var state = LibraryState()
        let now = Date()
        XCTAssertFalse(Scheduler.due(state))
        state.root = URL(fileURLWithPath:"/tmp")
        XCTAssertTrue(Scheduler.due(state))
        state.lastCheck = now.addingTimeInterval(-7200)
        XCTAssertFalse(Scheduler.due(state,now:now))
        state.hours = 2
        XCTAssertTrue(Scheduler.due(state,now:now))
        XCTAssertFalse(Scheduler.forgotten(nil,days:90))
        XCTAssertTrue(Scheduler.forgotten(now.addingTimeInterval(-90*86400),days:90,now:now))
    }
    func testConsent() {
        var state = LibraryState()
        let old = Release(repo:"test/base",revision:"abc",variant:"Default",format:"MLX",bytes:42)
        let new = Release(repo:"test/base",revision:"def",variant:"Default",format:"MLX",bytes:45)
        let model = Installed(release:old,folder:URL(fileURLWithPath:"/tmp"),update:new)
        state.models = [model]
        XCTAssertTrue(Scheduler.automaticJobs(state).isEmpty)
        state.automatic = true
        XCTAssertEqual(Scheduler.automaticJobs(state).map(\.release),[new])
        XCTAssertNil(Scheduler.automaticJobs(state).first?.replace)
        state.replace = true
        XCTAssertEqual(Scheduler.automaticJobs(state).first?.replace,model.id)
        state.jobs = Scheduler.automaticJobs(state)
        XCTAssertTrue(Scheduler.automaticJobs(state).isEmpty)
    }
}
