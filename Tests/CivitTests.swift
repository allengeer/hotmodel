import XCTest
@testable import HotModel

final class CivitTests:XCTestCase {
    func item(_ id:Int,base:String = "SDXL",filename:String = "style.safetensors") throws -> Civitai.Item {
        let hash = String(repeating:String(id),count:64)
        let json = #"{"id":\#(id),"name":"Ink","type":"LORA","tags":["style"],"nsfw":false,"modelVersions":[{"id":\#(id),"name":"v1","baseModel":"\#(base)","files":[{"name":"\#(filename)","type":"Model","primary":true,"sizeKB":1.5,"hashes":{"SHA256":"\#(hash)"},"virusScanResult":"Success","pickleScanResult":"Success"}]}]}"#
        return try JSONDecoder().decode(Civitai.Item.self,from:Data(json.utf8))
    }

    func release(_ id:Int,base:String = "SDXL") throws -> Release {
        let model = try item(id,base:base)
        return try XCTUnwrap(model.modelVersions.first?.release(model))
    }

    func testStackQueueAndPersistence() throws {
        var stack = LoRAStack(name:"Drawing",category:"Style")
        let a = try release(1), b = try release(2)
        try stack.add(a)
        XCTAssertThrowsError(try stack.add(a))
        XCTAssertThrowsError(try stack.add(release(3,base:"Flux")))
        try stack.add(b)
        var state = LibraryState()
        state.stacks = [stack]
        XCTAssertThrowsError(try state.queueCivit(stack.members,available:64*1024*1024+2000))
        XCTAssertTrue(state.jobs.isEmpty)
        try state.queueCivit([a],available:100000000)
        try state.queueCivit(stack.members,available:100000000)
        XCTAssertEqual(state.jobs.map(\.release),[a,b])
        let restored = try JSONDecoder().decode(LibraryState.self,from:JSONEncoder().encode(state))
        XCTAssertEqual(restored.stacks,[stack])
        XCTAssertEqual(restored.jobs,state.jobs)
        XCTAssertEqual(try a.civit?.artifact(bytes:a.bytes).url.absoluteString,"https://civitai.com/api/download/models/1")
        XCTAssertEqual(a.bytes,1536)
    }

    func testFileAndSampleGuards() throws {
        for filename in ["../bad.safetensors","bad.zip","bad.ckpt"] {
            let model = try item(1,filename:filename)
            XCTAssertNil(model.modelVersions.first?.release(model))
        }
        let url = "https://image.civitai.com/a/b/original=true/123.mp4"
        XCTAssertNil(Civitai.Version.Sample(type:"video",url:url,nsfwLevel:2).thumbnail)
        XCTAssertNil(Civitai.Version.Sample(type:"image",url:"https://example.com/a/b/c/d.jpg",nsfwLevel:1).thumbnail)
        let still = try XCTUnwrap(Civitai.Version.Sample(type:"video",url:url,nsfwLevel:1).thumbnail)
        XCTAssertTrue(still.path.contains("anim=false"))
        XCTAssertEqual(still.pathExtension,"jpeg")
    }

    func testForeignPageRejected() async {
        do {
            _ = try await Civitai.search("",type:"",page:"https://example.com/api/v1/models",token:"fixture")
            XCTFail()
        } catch { XCTAssertEqual((error as? URLError)?.code,.badURL) }
    }
}
