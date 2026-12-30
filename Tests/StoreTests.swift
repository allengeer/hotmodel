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

extension StoreTests {
    func testObservedDaysAndSorts() throws {
        var state = LibraryState()
        let now = Date()
        let yesterday = Calendar.current.date(byAdding:.day,value:-1,to:now)!
        state.recordDay(now,key:"a")
        state.recordDay(now,key:"a")
        state.recordDay(yesterday,key:"a")
        state.recordDay(Calendar.current.date(byAdding:.day,value:-31,to:now)!,key:"a")
        let restored = try JSONDecoder().decode(LibraryState.self,from:JSONEncoder().encode(state))
        let a = ModelEntry(LocalItem(name:"Small",path:"a",provider:"Local",lastUsed:now,format:"GGUF",bytes:1),state:restored)
        let b = ModelEntry(LocalItem(name:"Large",path:"b",provider:"Local",lastUsed:yesterday,format:"MLX",bytes:3),state:state)
        let c = ModelEntry(LocalItem(name:"Other",path:"c",provider:"Ollama",lastUsed:nil),state:state)
        XCTAssertEqual(a.frequency,2)
        XCTAssertNil(c.frequency)
        let rows = [c,b,a]
        var q = ModelQuery()
        q.order = "Frequency"
        XCTAssertEqual(q.apply(rows).map(\.id),["a","b","c"])
        q.order = "Size"
        XCTAssertEqual(q.apply(rows).map(\.id),["b","a","c"])
        q.reverse = true
        XCTAssertEqual(q.apply(rows).map(\.id),["a","b","c"])
        q.order = "Last use"
        XCTAssertEqual(q.apply(rows).map(\.id),["b","a","c"])
        q.source = "Local"; q.search = "sMa"; q.format = "GGUF"
        XCTAssertEqual(q.apply(rows).map(\.id),["a"])
        XCTAssertEqual(ModelQuery(usage:"Unknown use").apply(rows).map(\.id),["c"])
    }

    func testPipelineComponents() throws {
        let root = FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        for dir in ["vae","unet"] {
            try FileManager.default.createDirectory(at:root.appending(path:dir),withIntermediateDirectories:true)
            try Data([1,2]).write(to:root.appending(path:dir + "/weights.safetensors"))
        }
        try Data("{}".utf8).write(to:root.appending(path:"model_index.json"))
        let result = Inventory.files(at:root,provider:"Local")
        XCTAssertEqual(result.count,1)
        XCTAssertEqual(result.first?.parts.count,2)
        XCTAssertEqual(result.first?.bytes,4)
    }
}

import SwiftUI
extension StoreTests {
    @MainActor func testLibraryLayout() async throws {
        let coordinator = Coordinator()
        let rows = ["Atlas 7B","Orion Mini","Test Base"].enumerated().map { index, name in
            ModelEntry(LocalItem(name:name,path:"/Library/" + name,provider:"Local",
                lastUsed:index == 2 ? nil : Date(),parts:["part-a","part-b"],format:"GGUF",bytes:4_500_000_000),state:LibraryState())
        }
        for compact in [false,true] {
            let width:CGFloat = compact ? 420 : 680
            let height:CGFloat = compact ? 216 : 480
            let view = NSHostingView(rootView:ModelList(items:rows,compact:compact).environmentObject(coordinator)
                .frame(width:width,height:height))
            view.frame = CGRect(x:0,y:0,width:width,height:height)
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in:view.bounds))
            view.cacheDisplay(in:view.bounds,to:bitmap)
            let png = try XCTUnwrap(bitmap.representation(using:.png,properties:[:]))
            XCTAssertGreaterThan(png.count,1000)
            try png.write(to:FileManager.default.temporaryDirectory.appending(path:"HotModel-layout-\(compact).png"))
        }
    }
}

extension StoreTests {
    @MainActor func testAboutPanel() async throws {
        XCTAssertEqual(AboutHotModel.repository.absoluteString,"https://github.com/allengeer/hotmodel")
        let view = NSHostingView(rootView:AboutHotModel().background(Color(nsColor:.windowBackgroundColor)))
        view.frame = CGRect(origin:.zero,size:view.fittingSize)
        view.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in:view.bounds))
        view.cacheDisplay(in:view.bounds,to:image)
        let data = try XCTUnwrap(image.representation(using:.png,properties:[:]))
        try data.write(to:FileManager.default.temporaryDirectory.appending(path:"HotModel-about.png"))
    }
}

extension StoreTests {
    @MainActor func testFinderIcon() throws {
        let iconName = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey:"CFBundleIconFile") as? String)
        let url = try XCTUnwrap(Bundle.main.url(forResource:iconName,withExtension:nil))
        let icon = try XCTUnwrap(NSImage(contentsOf:url))
        XCTAssertTrue(icon.representations.contains { $0.pixelsWide == 1024 })
        XCTAssertTrue(icon.representations.contains { $0.pixelsWide == 16 })
    }
}
