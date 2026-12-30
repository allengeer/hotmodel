import XCTest
@testable import HotModel

final class StoreTests:XCTestCase {
    @MainActor func testReopen() async throws {
        let store = try Store(memory:true)
        var state = try store.load()
        state.root = URL(fileURLWithPath:"/tmp")
        state.jobs = [Job(release:Release(repo:"test/base",revision:"abc",variant:"Default",format:"MLX",bytes:42))]
        try store.save(state)
        XCTAssertEqual(try store.load(), state)
    }
    func testMemoryFit() {
        let release = Release(repo:"test/base",revision:"abc",variant:"Default",format:"MLX",bytes:100)
        XCTAssertNil(Hardware.fit(release,limit:0))
        XCTAssertEqual(Hardware.fit(release,limit:110),false)
        XCTAssertEqual(Hardware.fit(release,limit:200),true)
    }
}
