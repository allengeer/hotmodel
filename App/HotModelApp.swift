import SwiftUI

@main struct HotModelApp: App {
    @NSApplicationDelegateAdaptor(HotModelDelegate.self) var delegate
    var body: some Scene {
        MenuBarExtra {
            MenuPanel().environmentObject(delegate.coordinator)
        } label: {
            StatusIcon().environmentObject(delegate.coordinator)
        }.menuBarExtraStyle(.window)
    }
}

struct StatusIcon: View {
    @EnvironmentObject var app: Coordinator
    var body: some View {
        Image(systemName:app.progress != nil ? "arrow.down.circle" : app.updates.isEmpty ? "shippingbox" : "shippingbox.fill")
            .accessibilityLabel("HotModel")
    }
}

@MainActor final class HotModelDelegate: NSObject, NSApplicationDelegate {
    let coordinator = Coordinator()
    var window: NSWindow?
    func applicationDidFinishLaunching(_ notification:Notification) {
        guard NSClassFromString("XCTestCase") == nil else { return }
        coordinator.start()
        if coordinator.state.root == nil || !coordinator.fatal.isEmpty { coordinator.show() }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        coordinator.show()
        return true
    }
}

extension Coordinator {
    func show(_ tab:String = "Library") {
        section = tab
        NSApp.activate(ignoringOtherApps:true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "HotModelLibrary" }) {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:880,height:600),
            styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.identifier = .init("HotModelLibrary")
        window.title = "HotModel"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView:RootView().environmentObject(self))
        window.center()
        window.makeKeyAndOrderFront(nil)
    }
}

struct RootView: View {
    @EnvironmentObject var app:Coordinator
    var body: some View {
        Group {
            if !app.fatal.isEmpty {
                ContentUnavailableView("Library unavailable",systemImage:"exclamationmark.triangle",description:Text(app.fatal))
            } else if app.state.root == nil { Setup() }
            else { Library() }
        }.frame(minWidth:780,idealWidth:900,minHeight:530,idealHeight:610)
    }
}
