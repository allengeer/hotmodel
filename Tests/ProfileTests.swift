import XCTest
@testable import HotModel

final class ProfileTests:XCTestCase {
    func testMetadataAndSearch() throws {
        let data = Data(#"{"id":"org/Café-7B","pipeline_tag":"image-text-to-text","library_name":"mlx","tags":["license:mit","base_model:quantized:org/Base"],"likes":42,"downloads":1200}"#.utf8)
        let profile = try JSONDecoder().decode(ModelProfile.self,from:data)
        XCTAssertEqual(profile.flow,"Image + text → Text")
        XCTAssertEqual(profile.platform,"MLX · Apple silicon")
        XCTAssertTrue(profile.summary.contains("org/Base"))
        let index = SearchIndex(profile.searchFields)
        XCTAssertTrue(index.matches(SearchIndex.tokens("apple cafe7b image MIT")))
        XCTAssertFalse(index.matches(SearchIndex.tokens("audio")))
        let sparse = try JSONDecoder().decode(ModelProfile.self,from:Data(#"{"id":"a/b"}"#.utf8))
        XCTAssertNil(sparse.flow)
        XCTAssertNil(sparse.likes)
    }
    func testRatingsAndFiles() throws {
        var state = LibraryState()
        state.rate("local:/example",stars:4)
        state.rate("local:/example",stars:7)
        let copy = try JSONDecoder().decode(LibraryState.self,from:JSONEncoder().encode(state))
        let item = LocalItem(name:"Mini",path:"/example",provider:"Local",parts:["weights-Q4_K_M.gguf"])
        let entry = ModelEntry(item,state:copy)
        XCTAssertEqual(entry.rating,4)
        XCTAssertEqual(ModelQuery(search:"Q4KM mini").apply([entry]).count,1)
        state.rate(entry.ratingKey,stars:0)
        XCTAssertEqual(state.rating(entry.ratingKey),0)
    }
    func testCard() {
        let line = "This model generates short descriptions for images and text."
        XCTAssertEqual(CardExcerpt.extract("---\nlicense: mit\n---\n# Title\n\n" + line),line)
        XCTAssertNil(CardExcerpt.extract("<script>fake</script>"))
    }
}

import SwiftUI

extension ProfileTests {
    @MainActor func testProfileLayout() throws {
        let app = Coordinator()
        let data = Data(#"{"id":"example/Atlas-7B","pipeline_tag":"image-text-to-text","library_name":"mlx","tags":["license:apache-2.0","base_model:org/Atlas"],"likes":4300,"downloads":142200,"trendingScore":56.4}"#.utf8)
        let profile = try JSONDecoder().decode(ModelProfile.self,from:data)
        app.state.rate(profile.id,stars:4)
        let model = Installed(release:Release(repo:profile.id,revision:"abcdef12",variant:"Q4",format:"MLX",bytes:4100000000),folder:URL(fileURLWithPath:"/Models/Atlas"),checked:true)
        app.state.profiles = [profile.id:profile]
        let item = LocalItem(name:profile.id,path:model.folder.path,provider:"HotModel",lastUsed:.now,format:"MLX",bytes:model.release.bytes)
        let row = ModelEntry(item,state:app.state,managed:model)
        let view = NSHostingView(rootView:InventoryRow(row:row,compact:false).environmentObject(app).frame(width:570).background(Color(nsColor:.controlBackgroundColor)))
        view.frame = CGRect(origin:.zero,size:view.fittingSize)
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in:view.bounds))
        view.cacheDisplay(in:view.bounds,to:bitmap)
        let png = try XCTUnwrap(bitmap.representation(using:.png,properties:[:]))
        XCTAssertGreaterThan(png.count,1000)
        try png.write(to:FileManager.default.temporaryDirectory.appending(path:"HotModel-profile.png"))
    }
}

extension ProfileTests {
    func testAskDiscover() throws {
        let json = #"[{"id":"org/Atlas-Coder","tags":["mlx"],"downloads":5,"safetensors":{"total":6000000000}},{"id":"org/Orion","pipeline_tag":"image-text-to-text","downloads":90,"safetensors":{"total":9000000000}},{"id":"org/Whisper","pipeline_tag":"automatic-speech-recognition","downloads":100}]"#
        let models = try JSONDecoder().decode([ModelProfile].self,from:Data(json.utf8))
        func ids(_ request:String) -> [String] {
            DiscoveryQuery(request).results(models,state:LibraryState()).map(\.id)
        }
        XCTAssertEqual(ids("Which models can transcribe audio?"),["org/Whisper"])
        XCTAssertEqual(ids("Coding on Apple silicon"),["org/Atlas-Coder"])
        XCTAssertEqual(ids("Most popular under 8B"),["org/Atlas-Coder"])
        XCTAssertEqual(ids("What models can describe images?"),["org/Orion"])
        XCTAssertEqual(ids("Compare Orion and Atlas"),["org/Orion","org/Atlas-Coder"])
        XCTAssertEqual(ids("Compare models").count,3)
        XCTAssertTrue(ids("unavailablexyz").isEmpty)
    }
}

extension ProfileTests {
    func testPurposeRanking() throws {
        let models = try (1...15).map { i -> ModelProfile in
            let task = i > 12 ? "text-to-image" : "automatic-speech-recognition"
            let data = Data(#"{"id":"org/Voice\#(i)","pipeline_tag":"\#(task)","downloads":\#(i)}"#.utf8)
            return try JSONDecoder().decode(ModelProfile.self,from:data)
        }
        func ask(_ question:String,_ previous:String = "") -> DiscoveryAnswer {
            DiscoveryAnswer.answer(question,models:models,state:LibraryState(),previous:previous)
        }
        XCTAssertEqual(ask("Compare models").rows.count,15)
        XCTAssertTrue(ask("Which models are best for this?").needsPurpose)
        let answer = ask("Compare for transcribing audio")
        XCTAssertEqual(answer.total,12)
        XCTAssertEqual(answer.rows.count,10)
        XCTAssertEqual(answer.rows.first?.id,"org/Voice12")
        XCTAssertTrue(answer.text.contains("org/Voice12"))
        XCTAssertEqual(ask("Which models are best for this?",answer.purpose).total,12)
        XCTAssertEqual(ask("Top 10 for image generation").rows.count,3)
        XCTAssertEqual(ask("Compare for coding").rows.count,0)
    }
}
