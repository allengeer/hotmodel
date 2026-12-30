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
    func testRejectInvalidPackage() throws {
        let file = FileManager.default.temporaryDirectory.appending(path:UUID().uuidString + ".pkg")
        try Data("invalid".utf8).write(to:file)
        defer { try? FileManager.default.removeItem(at:file) }
        XCTAssertThrowsError(try AppUpdater.verify(file))
    }
}
