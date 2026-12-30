import XCTest
@testable import HotModel

final class CatalogTests: XCTestCase {
    typealias Model = Catalog.Model

    func fixture(_ version: String = "a", names: [String] = ["model.safetensors"], tags: [String] = [],
                 family: String? = "qwen", hash: String? = "a") -> Model {
        Model(id: "publisher/base", sha: String(repeating: version, count: 40), tags: tags,
              config: .init(model_type: family), library_name: nil, siblings: names.map {
            Model.File(rfilename: $0, size: 20, blobId: nil, lfs: .init(sha256: hash.map { String(repeating: $0, count: 64) }))
        })
    }

    func testFormatVariantsAndSplitGGUF() throws {
        let names = ["q4-00001-of-00002.gguf", "q4-00002-of-00002.gguf"]
        let gguf = fixture(names: names)
        let model = try XCTUnwrap(gguf.bundles.first?.release)
        XCTAssertEqual(model.format, "GGUF")
        XCTAssertEqual(model.variant, "q4.gguf")
        XCTAssertEqual(model.bytes, 40)
        let files = try Catalog.artifacts(model, model: gguf)
        XCTAssertEqual(files.map(\.path), names)
        XCTAssertTrue(files.allSatisfy { $0.url.path.contains("/resolve/" + model.revision + "/") })
        XCTAssertTrue(fixture(names: [names[0]]).bundles.isEmpty)
        XCTAssertEqual(fixture(tags: ["mlx"]).bundles.first?.release.format, "MLX")
        XCTAssertEqual(fixture().bundles.first?.release.format, "Safetensors")
    }

    func testUnknownLineageAndChangedVariantBlocked() throws {
        let old = fixture()
        let current = try XCTUnwrap(old.bundles.first?.release)
        for other in [fixture("b", tags: ["base_model:finetune:publisher/base"]),
                      fixture("b", tags: ["peft"]), fixture("b", family: nil), fixture("b", family: "phi"),
                      fixture("b", names: ["q4.gguf"]), fixture("b", tags: ["mlx"])] {
            XCTAssertThrowsError(try Updates.candidate(current, previous: old, head: other))
        }
        XCTAssertNil(try Updates.candidate(current, previous: old, head: fixture("b")))
        let replacement = fixture("b", hash: "b")
        XCTAssertEqual(try Updates.candidate(current, previous: old, head: replacement)?.revision, replacement.sha)
    }

    func testNoDigestBlocksEvenAncillaryFiles() throws {
        let data = fixture(names: ["model.safetensors", "config.json"], hash: nil)
        let release = try XCTUnwrap(data.bundles.first?.release)
        XCTAssertThrowsError(try Catalog.artifacts(release, model: data))
    }

    func testCursorAndRepoValidation() {
        XCTAssertEqual(Catalog.nextLink("<https://huggingface.co/api/models?cursor=q%3D>; rel=\"next\""),
                       "https://huggingface.co/api/models?cursor=q%3D")
        XCTAssertNil(Catalog.nextLink(nil))
        XCTAssertThrowsError(try Catalog.api("../outside"))
        XCTAssertThrowsError(try Catalog.api("https://untrusted.invalid"))
    }

    func testSetupInventory() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        try fm.createDirectory(at: root.appending(path:"mlx/base"), withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        for name in ["a.safetensors","b.safetensors","mlx/base/config.json","mlx/base/model.safetensors",
                     "large-00001-of-00002.gguf","large-00002-of-00002.gguf","unfinished.gguf.part"] {
            try Data([1,2,3]).write(to:root.appending(path:name))
        }
        let items = Inventory.files(at:root,provider:"Local")
        XCTAssertEqual(Set(items.map(\.name)),["a.safetensors","b.safetensors","base","large.gguf"])
        XCTAssertEqual(items.first { $0.name == "large.gguf" }?.bytes,6)
        XCTAssertEqual(items.first { $0.name == "base" }?.format,"Safetensors")
    }

    func testLocalScanIgnoresHiddenArchiveAndGroupsShards() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        try fm.createDirectory(at: root.appending(path: ".private"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        for name in ["model-00001-of-00002.safetensors","model-00002-of-00002.safetensors","q.gguf",".private/skipped.gguf"] {
            try Data().write(to: root.appending(path: name))
        }
        let items = Inventory.files(at: root, provider: "Local")
        XCTAssertEqual(items.count, 2)
        XCTAssertFalse(items.contains { $0.name == "skipped.gguf" })
    }
}
