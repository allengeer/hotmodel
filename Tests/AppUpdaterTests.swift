import XCTest
@testable import HotModel

final class AppUpdaterTests:XCTestCase {
    func testStableVersionsAndProvenance() throws {
        let url = URL(string:"https://github.com/allengeer/hotmodel/releases/download/v1.10.0/HotModel.pkg")!
        let asset = GitHubRelease.Asset(name:"HotModel.pkg",browser_download_url:url,digest:"sha256:" + String(repeating:"a",count:64))
        let release = GitHubRelease(tag_name:"v1.10.0",draft:false,prerelease:false,assets:[asset])
        XCTAssertEqual(try release.update(current:"1.9.9")?.browser_download_url,url)
        XCTAssertNil(try release.update(current:"1.10"))
        XCTAssertNil(try release.update(current:"2.0.0"))
        XCTAssertNil(try GitHubRelease(tag_name:"v2.0",draft:false,prerelease:true,assets:[]).update(current:"1.0"))
        XCTAssertNil(try GitHubRelease(tag_name:"v2.0",draft:true,prerelease:false,assets:[]).update(current:"1.0"))
        XCTAssertNil(GitHubRelease.components("v1.0-beta"))
        for bad in [GitHubRelease.Asset(name:asset.name,browser_download_url:url,digest:nil),
                    GitHubRelease.Asset(name:asset.name,browser_download_url:URL(string:"https://example.org/HotModel.pkg")!,digest:asset.digest)] {
            XCTAssertThrowsError(try GitHubRelease(tag_name:release.tag_name,draft:false,prerelease:false,assets:[bad]).update(current:"1.0"))
        }
    }
    func testSwapAndRollback() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let previous = root.appendingPathComponent("previous.app")
        let source = root.appendingPathComponent("downloads/update.app")
        try fm.createDirectory(at:previous,withIntermediateDirectories:true)
        try fm.createDirectory(at:source,withIntermediateDirectories:true)
        let update = try AppUpdater.stage(source,beside:previous)
        XCTAssertEqual(update.deletingLastPathComponent().path,previous.deletingLastPathComponent().path)
        try Data("new".utf8).write(to:update.appendingPathComponent("version"))
        try AppUpdater.swap(update,previous)
        XCTAssertTrue(fm.fileExists(atPath:previous.appendingPathComponent("version").path))
        try AppUpdater.swap(update,previous)
        XCTAssertTrue(fm.fileExists(atPath:update.appendingPathComponent("version").path))
    }

    func testReleaseFixtureWhenAvailable() throws {
        let fm = FileManager.default
        let fixture = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/v1.8.0/HotModel.pkg")
        guard fm.fileExists(atPath:fixture.path) else { throw XCTSkip("No signed local release fixture") }
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        let package = root.appendingPathComponent("HotModel.pkg")
        try fm.copyItem(at:fixture,to:package)
        try AppUpdater.verify(package)
        let extracted = try AppUpdater.extract(package,tag:"v1.8.0")
        XCTAssertEqual(Bundle(url:extracted)?.bundleIdentifier,"codes.lonestar.hotmodel")
    }

    func testRejectInvalidPackage() throws {
        let file = FileManager.default.temporaryDirectory.appending(path:UUID().uuidString + ".pkg")
        try Data("invalid".utf8).write(to:file)
        defer { try? FileManager.default.removeItem(at:file) }
        XCTAssertThrowsError(try AppUpdater.verify(file))
    }
}
