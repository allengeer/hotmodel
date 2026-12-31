import SwiftUI

@main struct HotModelApp: App {
    @NSApplicationDelegateAdaptor(HotModelDelegate.self) var delegate
    var body: some Scene {
        MenuBarExtra {
            MenuPanel().environmentObject(delegate.coordinator)
        } label: {
            Image(nsImage:StatusIcon.mark).renderingMode(.template).accessibilityLabel("HotModel")
        }.menuBarExtraStyle(.window)
    }
}

@MainActor enum StatusIcon {
    static let mark: NSImage = {
        let image = Bundle.main.url(forResource:"MenuMark",withExtension:"png")
            .flatMap(NSImage.init(contentsOf:)) ?? NSImage(systemSymbolName:"flame.fill",accessibilityDescription:"HotModel")!
        image.size = .init(width:18,height:18)
        image.isTemplate = true
        return image
    }()
}

@MainActor final class HotModelDelegate: NSObject, NSApplicationDelegate {
    let coordinator = Coordinator()
    var window: NSWindow?
    func applicationDidFinishLaunching(_ notification:Notification) {
        guard NSClassFromString("XCTestCase") == nil else { return }
        coordinator.start()
        if coordinator.state.root == nil || !coordinator.fatal.isEmpty { coordinator.show() }
    }
    func application(_ application:NSApplication, open urls:[URL]) {
        guard let url = urls.first, url.scheme == "hotmodel" else { return }
        coordinator.show(url.host == "today" ? "Hot Today" : "Library")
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

struct AboutHotModel: View {
    static let repository = URL(string:"https://github.com/allengeer/hotmodel")!
    private static let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"
    private static let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—"

    var body: some View {
        VStack(spacing:12) {
            BrandMark().frame(width:66,height:66)
                .padding(12).background(Color.white,in:RoundedRectangle(cornerRadius:21))
            VStack(spacing:4) {
                Text("HotModel").font(.largeTitle.bold())
                Text("Version \(Self.version) (\(Self.build))").foregroundStyle(.secondary).textSelection(.enabled)
            }
            Text("Manage local models and check for updates from your Mac’s menu bar.")
                .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            Link(destination:Self.repository) {
                Label("allengeer/hotmodel on GitHub",systemImage:"arrow.up.right.square")
            }.help(Self.repository.absoluteString)
            Divider()
            Text("© 2026 Allen Geer · MIT License").font(.caption).foregroundStyle(.secondary)
        }.padding(26).frame(width:360)
    }

    @MainActor static func show() {
        let identifier = NSUserInterfaceItemIdentifier("HotModelAbout")
        NSApp.activate(ignoringOtherApps:true)
        if let existing = NSApp.windows.first(where:{ $0.identifier == identifier }) {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController:NSHostingController(rootView:AboutHotModel()))
        window.identifier = identifier
        window.title = "About HotModel"
        window.styleMask = [.titled,.closable]
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
    }
}
