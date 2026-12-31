import XCTest
@testable import HotModel

final class CivitTests:XCTestCase {
    func item(_ id:Int,base:String = "SDXL",filename:String = "style.safetensors") throws -> Civitai.Item {
        let hash = String(repeating:String(id),count:64)
        let json = #"{"id":\#(id),"name":"Ink","type":"LORA","tags":["style"],"nsfw":false,"modelVersions":[{"id":\#(id),"name":"v1","trainedWords":["India Ink"],"baseModel":"\#(base)","files":[{"name":"\#(filename)","type":"Model","primary":true,"sizeKB":1.5,"hashes":{"SHA256":"\#(hash)"},"virusScanResult":"Success","pickleScanResult":"Success"}]}]}"#
        return try JSONDecoder().decode(Civitai.Item.self,from:Data(json.utf8))
    }

    func testBrowseIndexCombinesVersionTriggerBaseAndTag() throws {
        let index = try item(1).browseIndex
        XCTAssertTrue(index.matches(SearchIndex.tokens("india SDXL v1 style")))
        XCTAssertFalse(index.matches(SearchIndex.tokens("india flux")))
    }

    func release(_ id:Int,base:String = "SDXL") throws -> Release {
        let model = try item(id,base:base)
        return try XCTUnwrap(model.modelVersions.first?.release(model))
    }

    func testNumberedLocalLoRA() throws {
        let local = LocalItem(name:"22800-2633358-granblue-klein9b.safetensors",path:"/loras/Flux/sample.safetensors",provider:"Local",format:"LoRA")
        XCTAssertEqual(local.displayName,"granblue-klein9b")
        let ref = try XCTUnwrap(CivitReference(local.name))
        XCTAssertEqual(ref.model,22800)
        XCTAssertEqual(ref.version,2633358)
        XCTAssertNil(CivitReference("2026-sample"))
        XCTAssertNil(CivitReference("0-0-name"))
    }

    func testStackBrowsingAndLibraryFilters() throws {
        let first = try release(1)
        let second = try release(2)
        let a = LoRAStack(name:"Ink",category:"Art",members:[first])
        let b = LoRAStack(name:"Wash",category:"Paint",members:[first,second])
        XCTAssertEqual(first.displayName,"Ink")
        XCTAssertTrue(first.repo.contains("Civitai #1"))
        XCTAssertEqual(StackQuery(search:"style v1",base:"SDXL",category:"Art").apply([a,b]),[a])
        XCTAssertEqual(StackQuery(order:"Members").apply([a,b]),[b,a])
        XCTAssertEqual(StackQuery(order:"Size",reverse:true).apply([b,a]),[a,b])
        let local = LocalItem(name:"Ink.safetensors",path:"/ink",provider:"Local",format:"LoRA")
        XCTAssertEqual(local.displayName,"Ink")
        let row = ModelEntry(local,state:LibraryState(),managed:Installed(release:first,folder:URL(fileURLWithPath:"/ink")))
        XCTAssertEqual(ModelQuery(search:"style",base:"SDXL",category:"Style").apply([row]).count,1)
        XCTAssertTrue(ModelQuery(base:"Flux").apply([row]).isEmpty)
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
        XCTAssertNil(Civitai.Version.Sample(type:"video",url:url,nsfwLevel:32).thumbnail)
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

extension CivitTests {
    func testLevelAndTypeAcrossPages() throws {
        for page in [nil,"https://civitai.com/api/v1/models?cursor=42&types=DoRA&browsinglevel=1"] {
            let url = try Civitai.searchURL("ink",type:"DoRA",page:page)
            let fields = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
            XCTAssertEqual(fields.filter { $0.name == "browsinglevel" }.map(\.value),["31"])
            XCTAssertTrue(fields.contains(.init(name:"types",value:"DoRA")))
        }
        XCTAssertTrue(Civitai.allows(16))
        XCTAssertFalse(Civitai.allows(nil))
        XCTAssertFalse(Civitai.allows(32))
    }
    func testAccountValidation() throws {
        let data = Data(#"{"id":42,"status":"active"}"#.utf8)
        XCTAssertNoThrow(try Civitai.checkAccount(data,status:200))
        XCTAssertThrowsError(try Civitai.checkAccount(data,status:401))
        XCTAssertThrowsError(try Civitai.checkAccount(Data("{}".utf8),status:200))
    }

    @MainActor func testReorderingPreservesActiveJob() throws {
        let app = Coordinator()
        let jobs = try [1,2,3].map { Job(release:try release($0),replace:nil) }
        app.state.jobs = jobs
        app.progress = 0.4
        app.moveJob(jobs[1].id,offset:-1)
        XCTAssertEqual(app.state.jobs,jobs)
        app.moveJob(jobs[2].id,offset:-1)
        XCTAssertEqual(app.state.jobs,[jobs[0],jobs[2],jobs[1]])
        app.progress = nil
        app.paused = true
        app.moveJob(jobs[0].id,offset:1)
        XCTAssertEqual(app.state.jobs,[jobs[2],jobs[0],jobs[1]])
    }

    func testCatalogMetadata() throws {
        let root = FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
        let folder = root.appending(path:"loras/catalog")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let data = #"{"category":"art","candidates":[{"name":"Watercolor","model_id":1,"version_id":22,"base_model":"SDXL","relative_path":"SDXL/1-22-ink.safetensors","creator":"Illustrator","triggers":["paint"]}]}"#
        try Data(data.utf8).write(to:folder.appending(path:"art.json"))
        let path = root.appending(path:"loras/SDXL/1-22-ink.safetensors").path
        let meta = try XCTUnwrap(LocalLoRA.catalog(root)[path])
        let item = LocalItem(name:"1-22-ink.safetensors",path:path,provider:"Local",format:"LoRA",lora:meta)
        XCTAssertEqual(item.displayName,"Watercolor")
        let query = ModelQuery(search:"paint illustrator",base:"SDXL",category:"Art")
        XCTAssertEqual(query.apply([ModelEntry(item,state:LibraryState())]).count,1)
    }

    @MainActor func testQueueRemoval() throws {
        let app = Coordinator()
        let first = Job(release:try release(1)), second = Job(release:try release(2))
        app.state.jobs = [first,second]
        app.progress = 0.5
        app.removeJob(first.id)
        XCTAssertEqual(app.state.jobs.count,2)
        app.removeJob(second.id)
        XCTAssertEqual(app.state.jobs,[first])
        app.progress = nil
        app.removeJob(first.id)
        XCTAssertTrue(app.state.jobs.isEmpty)
    }
}
