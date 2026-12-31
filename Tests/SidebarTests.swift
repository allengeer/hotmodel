import SwiftUI
import XCTest
@testable import HotModel

final class SidebarTests:XCTestCase {
    @MainActor func testHotTodayKeepsSidebarAtMinimumWidth() async throws {
        let app = Coordinator()
        app.state.root = FileManager.default.temporaryDirectory
        app.state.hotFeed = HotFeed(date:.now,picks:[
            .init(repo:"example/" + String(repeating:"long-model-name-",count:10),
                  reason:"This model ranked first among the models reporting scores in today’s sample.")
        ])
        let host = NSHostingView(rootView:RootView().environmentObject(app))
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:780,height:530),
                              styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func scrolls(_ view:NSView) -> [NSScrollView] {
            if let scroll = view as? NSScrollView { return [scroll] }
            return view.subviews.flatMap { scrolls($0) }
        }
        for section in ["Library","Hot Today","Archive","Hot Today"] {
            app.section = section
            try await Task.sleep(for:.milliseconds(100))
            host.layoutSubtreeIfNeeded()
            let frames = scrolls(host).filter { !$0.isHiddenOrHasHiddenAncestor }.map { $0.convert($0.bounds,to:host) }
            XCTAssertTrue(frames.contains { abs($0.minX) < 2 && abs($0.width - 175) < 2 && $0.height > 250 }, "\(section) \(frames)")
            if section == "Hot Today" {
                XCTAssertTrue(frames.contains { $0.minX >= 175 && $0.maxX <= 781 && $0.width > 400 }, "\(frames)")
                let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in:host.bounds))
                host.cacheDisplay(in:host.bounds,to:image)
                try image.representation(using:.png,properties:[:])?.write(to:FileManager.default.temporaryDirectory.appending(path:"HotModel-sidebar.png"))
            }
        }
    }
}
