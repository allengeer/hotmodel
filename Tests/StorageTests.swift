import XCTest
@testable import HotModel

final class StorageTests: XCTestCase {
    func testArchiveRestoreCollisionAndIsolation() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let folder = try Storage.child(root, "Model")
        XCTAssertThrowsError(try Storage.archive(folder, root: root))
        let file = Artifact(path: "m.gguf", url: URL(string: "https://example.com/m.gguf")!,
                            size: 3, sha256: String(repeating: "b", count: 64))
        try JSONEncoder().encode([file]).write(to: folder.appendingPathComponent(Storage.receipt))
        try Data("abc".utf8).write(to: folder.appendingPathComponent(file.path))
        let archived = try Storage.archive(folder, root: root)
        _ = try Storage.child(root, "Model")
        XCTAssertThrowsError(try Storage.restore(archived, root: root))
        try fm.removeItem(at: folder)
        let restored = try Storage.restore(archived, root: root)
        XCTAssertEqual(restored.path, folder.path)
        try Data().write(to: restored.appendingPathComponent("unmanaged.txt"))
        XCTAssertThrowsError(try Storage.delete(restored, root: root))
        let link = root.appendingPathComponent("Link")
        try fm.createSymbolicLink(at: link, withDestinationURL: restored)
        XCTAssertThrowsError(try Storage.archive(link, root: root))
        XCTAssertThrowsError(try Storage.recover(root: root.appendingPathComponent("offline")))
    }
}
