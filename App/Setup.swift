import SwiftUI

struct Setup: View {
    @EnvironmentObject var app: Coordinator
    @State private var root:URL?
    @State private var rate:Double?
    @State private var pick:Release?
    @State private var login = true
    @State private var busy = false
    @State private var notice = ""
    @State private var install = true
    var body: some View {
        HStack(spacing:32) {
            VStack(alignment:.leading,spacing:16) {
                Image(systemName:"shippingbox.fill").font(.system(size:54)).foregroundStyle(.teal)
                Text("HotModel").font(.largeTitle.bold())
                Text("Keep your local models up to date.").font(.title2).foregroundStyle(.secondary)
                Spacer()
                Label(Hardware.device?.name ?? "GPU unknown",systemImage:"cpu")
                Label(sizeLabel(Int64(ProcessInfo.processInfo.physicalMemory)) + " unified memory",systemImage:"memorychip")
            }.frame(width:215,alignment:.leading).padding(26).background(.teal.opacity(0.08))
            VStack(alignment:.leading,spacing:18) {
                Text("Set up your library").font(.title.bold())
                Text("Choose a folder for new models. HotModel tests read speed with a temporary 64 MB file and checks Hugging Face for a starter model.").foregroundStyle(.secondary)
                Button(root == nil ? "Choose Folder…" : "Change Folder…",action:choose).disabled(busy)
                if let root {
                    Text(root.path).lineLimit(2).textSelection(.enabled)
                    Text("\(sizeLabel(Hardware.free(root))) free  ·  " + (rate.map { "\(Int($0)) MB/s" } ?? "Read speed unknown")).foregroundStyle(.secondary)
                }
                if busy { ProgressView("Checking storage and model availability…").controlSize(.small) }
                if let pick {
                    GroupBox {
                        VStack(alignment:.leading,spacing:6) {
                            Toggle("Install " + pick.repo,isOn:$install).font(.headline)
                            Text("\(sizeLabel(pick.bytes)) · \(pick.format) · \(Hardware.hint(pick))")
                            Text("A compact base model that leaves room for other apps.").foregroundStyle(.secondary)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(6)
                    }
                }
                if !notice.isEmpty { Text(notice).foregroundStyle(.orange).lineLimit(4) }
                Spacer()
                Toggle("Start HotModel at login",isOn:$login)
                HStack {
                    Spacer()
                    Button("Finish Setup") {
                        guard let root else { return }
                        app.configure(root:root,rate:rate,login:login)
                        if install, let pick { app.enqueue(pick) }
                    }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(root == nil || busy)
                }
            }.padding(.trailing,32).padding(.vertical,32)
        }
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url?.resolvingSymlinksInPath() else { return }
        root = url; rate = nil; pick = nil; notice = ""; busy = true
        Task {
            defer { busy = false }
            guard FileManager.default.isWritableFile(atPath:url.path) else {
                root = nil; notice = "Select a writable folder."; return
            }
            rate = try? await Task.detached { try Hardware.benchmark(url) }.value
            do {
                let candidates = try await Catalog.variants(repo:"Qwen/Qwen2.5-0.5B",token:Credentials.read())
                pick = candidates.first { Hardware.fit($0) == true && Hardware.free(url) > $0.bytes + 1_000_000_000 }
                if pick == nil { notice = "No verified starter fits the available memory and storage." }
            } catch { notice = "Starter unavailable. You can browse later. " + error.localizedDescription }
        }
    }
}
