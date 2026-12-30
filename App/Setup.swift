import SwiftUI

struct Setup: View {
    @EnvironmentObject var app: Coordinator
    @State private var existing = [LocalItem]()
    @State private var providers = [LocalItem]()
    @State private var scanning = false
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
                Image("HotModel").resizable().scaledToFit().frame(width:64,height:64).accessibilityHidden(true)
                Text("HotModel").font(.largeTitle.bold())
                Text("Keep your local models up to date.").font(.title2).foregroundStyle(.secondary)
                Spacer()
                if !providers.isEmpty {
                    Text("Ollama & LM Studio (\(providers.count))").font(.headline)
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:8) {
                            ForEach(providers,id:\.path) { item in
                                VStack(alignment:.leading) {
                                    Text(item.name).lineLimit(1).truncationMode(.middle)
                                    Text(item.provider).font(.caption).foregroundStyle(.secondary)
                                }.help(item.path)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxHeight:165)
                }
                Label(Hardware.device?.name ?? "GPU unknown",systemImage:"cpu")
                Label(sizeLabel(Int64(ProcessInfo.processInfo.physicalMemory)) + " unified memory",systemImage:"memorychip")
            }.frame(width:215,alignment:.leading).padding(26).background(.teal.opacity(0.08))
            VStack(alignment:.leading,spacing:12) {
                Text("Set up your library").font(.title.bold())
                Text("Choose your existing model folder or an empty one. HotModel scans subfolders and tests read speed with a temporary 64 MB file.").foregroundStyle(.secondary)
                Button(root == nil ? "Choose Folder…" : "Change Folder…",action:choose).disabled(busy)
                if let root {
                    Text(root.path).lineLimit(2).textSelection(.enabled)
                    Text("\(sizeLabel(Hardware.free(root))) free  ·  " + (rate.map { "\(Int($0)) MB/s" } ?? "Read speed unknown")).foregroundStyle(.secondary)
                }
                if scanning { ProgressView("Looking for installed models…").controlSize(.small) }
                if let root, !scanning {
                    if !existing.isEmpty {
                        Text("Already installed (\(existing.count))").font(.headline)
                        ScrollView {
                            LazyVStack(alignment:.leading,spacing:0) {
                                ForEach(existing,id:\.path) { item in
                                    HStack {
                                        Image(systemName:"shippingbox").foregroundStyle(.teal)
                                        VStack(alignment:.leading,spacing:3) {
                                            Text(item.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                            Text(String(item.path.dropFirst(root.path.count)).trimmingCharacters(in:CharacterSet(charactersIn:"/")))
                                                .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).font(.caption)
                                        }
                                        Spacer()
                                        Text(item.details).font(.caption).foregroundStyle(.secondary)
                                    }.padding(8).help(item.path)
                                    Divider()
                                }
                            }
                        }.frame(minHeight:64,maxHeight:200).background(.quaternary,in:RoundedRectangle(cornerRadius:8))
                        Text("These files stay in place. You can browse more models after setup.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("No GGUF or Safetensors models found.").foregroundStyle(.secondary)
                        if busy && providers.isEmpty { ProgressView("Checking for a starter model…").controlSize(.small) }
                    }
                }
                if let pick, providers.isEmpty {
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
                        app.external = existing + providers.filter { item in !existing.contains { $0.path == item.path } }
                        app.configure(root:root,rate:rate,login:login)
                        if install, providers.isEmpty, let pick { app.enqueue(pick) }
                    }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(root == nil || busy)
                }
            }.padding(.trailing,32).padding(.vertical,32)
        }.task { providers = await Inventory.scan(root:nil) }
    }
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url?.resolvingSymlinksInPath() else { return }
        existing = []; scanning = true; install = true
        root = url; rate = nil; pick = nil; notice = ""; busy = true
        Task {
            defer { busy = false; scanning = false }
            guard FileManager.default.isWritableFile(atPath:url.path) else {
                root = nil; notice = "Select a writable folder."; return
            }
            async let measurement = Task.detached { try? Hardware.benchmark(url) }.value
            existing = await Task.detached { Inventory.files(at:url,provider:"Local") }.value
            scanning = false
            rate = await measurement
            guard existing.isEmpty && providers.isEmpty else { install = false; return }
            do {
                let candidates = try await Catalog.variants(repo:"Qwen/Qwen2.5-0.5B",token:Credentials.read())
                pick = candidates.first { Hardware.fit($0) == true && Hardware.free(url) > $0.bytes + 1_000_000_000 }
                if pick == nil { notice = "No verified starter fits the available memory and storage." }
            } catch { notice = "Starter unavailable. You can browse later. " + error.localizedDescription }
        }
    }
}
