import XCTest
import CryptoKit
@testable import HotModel

final class DownloadTests: XCTestCase {
    private var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func artifact(_ text: String = "abcdef", digest: String? = nil, path: String = "model.gguf") -> Artifact {
        let bytes = Data(text.utf8)
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        return Artifact(path: path, url: URL(string: "https://example.com/resolve/pinned/model")!,
                        size: Int64(bytes.count), sha256: digest ?? hash)
    }

    private actor Server {
        var requests: [String] = []
        var failOnce = false
        func failNextRequest() { failOnce = true }
        func send(_ request: URLRequest, bytes: String, interrupt: Bool) throws -> (Data, HTTPURLResponse) {
            let range = request.value(forHTTPHeaderField: "Range")!
            requests.append(range)
            if failOnce { failOnce = false; throw URLError(.timedOut) }
            if interrupt && requests.count == 2 { throw CancellationError() }
            let limits = range.dropFirst(6).split(separator: "-").map { Int($0)! }
            let data = Data(bytes.utf8)
            let response = HTTPURLResponse(url: request.url!, statusCode: 206, httpVersion: nil,
                                           headerFields: ["Content-Range": "bytes \(limits[0])-\(limits[1])/\(data.count)"])!
            return (data[limits[0]...limits[1]], response)
        }
    }

    @discardableResult
    private func run(_ file: Artifact, _ server: Server, text: String = "abcdef",
                     interrupt: Bool = false, replacing: URL? = nil, name: String = "A") async throws -> URL {
        let engine = Downloads(chunkSize: 3, fetch: { request in
            try await server.send(request, bytes: text, interrupt: interrupt)
        })
        return try await engine.install(files: [file], root: root, name: name,
                                        replacing: replacing, token: nil) { _ in }
    }

    func testRestartResumesValidatedChunksAndRetriesTransientFailure() async throws {
        let server = Server()
        do { try await run(artifact(), server, interrupt: true); XCTFail() } catch is CancellationError {}
        try Storage.recover(root: root)
        await server.failNextRequest()
        let dest = try await run(artifact(), server)
        let ranges = await server.requests
        XCTAssertEqual(ranges, ["bytes=0-2", "bytes=3-5", "bytes=3-5", "bytes=3-5"])
        XCTAssertEqual(try Data(contentsOf: dest.appendingPathComponent("model.gguf")), Data("abcdef".utf8))
    }

    func testChangedDigestRestartsAndBadReplacementKeepsActiveModel() async throws {
        let server = Server()
        do { try await run(artifact(), server, interrupt: true); XCTFail() } catch is CancellationError {}
        let target = try await run(artifact("ghijkl"), server, text: "ghijkl")
        let ranges = await server.requests
        XCTAssertEqual(ranges[2], "bytes=0-2")
        do { try await run(artifact(), server, text: "broken", replacing: target); XCTFail() } catch is TransferError {}
        let model = target.appendingPathComponent("model.gguf")
        XCTAssertEqual(try Data(contentsOf: model), Data("ghijkl".utf8))
        try await run(artifact(), server, replacing: target)
        XCTAssertEqual(try Data(contentsOf: model), Data("abcdef".utf8))
        let extra = try await run(artifact(), server, name: "B")
        XCTAssertNotEqual(target, extra)
    }

    func testMissingChecksumUnsafePathAndCapacityFailBeforeNetwork() async throws {
        let engine = Downloads(capacity: { _ in 0 }, fetch: { _ in XCTFail(); throw CancellationError() })
        for file in [artifact(digest: ""), artifact(path: "../escape"), artifact()] {
            do {
                _ = try await engine.install(files: [file], root: root, name: "A", replacing: nil, token: nil) { _ in }
                XCTFail()
            } catch is TransferError {}
        }
    }

    func testGitAncillaryChecksum() async throws {
        try await run(artifact("hello", digest: "git-sha1:b6fc4c620b67d95f953a5c1c1230aaab5db5a1b0",
                               path: "aux/tokenizer.json"), Server(), text: "hello")
    }
}

extension DownloadTests {
    func testLoRAFolderAndArchive() async throws {
        let server = Server()
        let engine = Downloads(chunkSize:3,fetch:{ request in
            try await server.send(request,bytes:"abcdef",interrupt:false)
        })
        let file = artifact(path:"Ink.safetensors")
        let installed = try await engine.install(files:[file],root:root,name:"Ink",replacing:nil,token:nil,loRA:true) { _ in }
        let parent = root.appendingPathComponent("loras")
        XCTAssertEqual(installed.deletingLastPathComponent().path,parent.path)
        XCTAssertEqual(Inventory.files(at:root,provider:"Local").first?.format,"LoRA")
        let archived = try Storage.archive(installed,root:parent)
        XCTAssertEqual(try Storage.restore(archived,root:parent).path,installed.path)
    }

    func testLoRARejectsLinkedFolder() throws {
        try FileManager.default.createSymbolicLink(at:root.appendingPathComponent("loras"),withDestinationURL:root)
        XCTAssertThrowsError(try Storage.installRoot(root,loRA:true))
    }
}
