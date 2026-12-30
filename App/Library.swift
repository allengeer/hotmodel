import SwiftUI

struct Library: View {
    @EnvironmentObject var app:Coordinator
    var body: some View {
        NavigationSplitView {
            List(selection:$app.section) {
                Label("Library",systemImage:"square.stack.3d.up").tag("Library")
                Label("Discover",systemImage:"magnifyingglass").tag("Discover")
                Label("Updates",systemImage:"arrow.down.circle").badge(app.updates.count).tag("Updates")
                Label("Archive",systemImage:"archivebox").tag("Archive")
                Label("Preferences",systemImage:"gearshape").tag("Preferences")
            }.navigationSplitViewColumnWidth(175)
            .safeAreaInset(edge:.bottom) {
                VStack(alignment:.leading,spacing:6) {
                    Label(sizeLabel(app.available) + " free",systemImage:"externaldrive")
                    Text(app.state.lastCheck.map { "Checked " + $0.formatted(.relative(presentation:.named)) } ?? "Not checked yet")
                }.font(.caption).foregroundStyle(.secondary).padding()
            }
        } detail: {
            VStack(spacing:0) {
                if !app.message.isEmpty {
                    HStack {
                        Text(app.message).textSelection(.enabled)
                        Spacer()
                        Button("Dismiss") { app.message = "" }
                    }.padding().background(.orange.opacity(0.1))
                }
                if app.section == "Discover" { Discover() }
                else if app.section == "Preferences" { Preferences() }
                else { inventory }
                if !app.state.jobs.isEmpty { Divider(); TransferBar().padding() }
            }.navigationTitle(app.section)
            .toolbar {
                if app.checking { ProgressView().controlSize(.small) }
                Button("Check Now",systemImage:"arrow.clockwise") { app.check() }.disabled(app.checking || !app.online)
            }
        }.onChange(of:app.state) { _,_ in app.save() }
    }
    var inventory: some View {
        let items = app.section == "Updates" ? app.updates : app.state.models.filter { $0.archived == (app.section == "Archive") }
        let external = app.section == "Library" ? app.external : []
        return List {
            ForEach(items) { ModelRow(model:$0).padding(.vertical,8) }
            if !external.isEmpty {
                Section("External models · manage updates in the source app") {
                    ForEach(external,id:\.self) { item in
                        HStack {
                            VStack(alignment:.leading) {
                                Text(item.name).font(.headline)
                                Text(item.provider + " · " + item.path).lineLimit(1).truncationMode(.middle)
                                if Scheduler.forgotten(item.lastUsed,days:app.state.days) {
                                    Text("Possibly forgotten · review in source app").foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            Button("Open") {
                                if item.path.hasPrefix("/") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:item.path)]) }
                                else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:item.provider.lowercased().contains("ollama") ? "com.electron.ollama" : "com.lmstudio.app") { NSWorkspace.shared.open(url) }
                                else { app.message = "Open " + item.provider + " to manage this model." }
                            }
                        }
                    }
                }
            }
        }.overlay {
            if items.isEmpty && external.isEmpty {
                ContentUnavailableView {
                    Label(app.section == "Updates" ? "No verified updates" : "No models here",systemImage:"shippingbox")
                } actions: { Button("Browse Hugging Face") { app.section = "Discover" } }
            }
        }
    }
}

struct ModelRow: View {
    @EnvironmentObject var app:Coordinator
    let model:Installed
    @State private var action = ""
    var body: some View {
        HStack {
            VStack(alignment:.leading,spacing:5) {
                Text(model.release.repo).font(.headline).textSelection(.enabled)
                Text("\(model.release.format) · \(model.release.variant) · \(model.release.revision.prefix(8)) · \(sizeLabel(model.release.bytes))").foregroundStyle(.secondary)
                Text(model.status).font(.callout)
                if !model.archived {
                    if Scheduler.forgotten(model.lastUsed,days:app.state.days) {
                        Label("Possibly forgotten · consider archiving or deleting",systemImage:"clock").foregroundStyle(.orange)
                    }
                    Text(model.lastUsed.map { "Last observed use " + $0.formatted(.relative(presentation:.named)) } ?? "Usage unknown").font(.caption)
                }
            }
            Spacer()
            if app.updates.contains(model) { UpdateButton(model:model) }
            Menu {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.folder]) }
                Button("Mark Used Today") {
                    if let i = app.state.models.firstIndex(where: { $0.id == model.id }) { app.state.models[i].lastUsed = Date() }
                }
                Button(model.archived ? "Restore…" : "Archive…") { action = model.archived ? "Restore" : "Archive" }
                Button("Move to Trash…",role:.destructive) { action = "Move to Trash" }
            } label: { Image(systemName:"ellipsis.circle") }.fixedSize()
        }.confirmationDialog("\(action) — \(model.release.repo)?",isPresented:Binding(get:{ !action.isEmpty },set:{ if !$0 { action = "" } }),titleVisibility:.visible) {
            Button(action,role:action == "Move to Trash" ? .destructive : nil) { app.manage(model,delete:action == "Move to Trash") }
            Button("Cancel",role:.cancel) {}
        }
    }
}

struct Discover: View {
    @EnvironmentObject var app:Coordinator
    @State private var search = ""
    @State private var repos = [String]()
    @State private var next:String?
    @State private var active = ""
    @State private var releases = [Release]()
    @State private var busy = false
    @State private var info = ""
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                TextField("Search Hugging Face",text:$search).textFieldStyle(.roundedBorder).onSubmit { load() }
                Button("Search") { load() }.disabled(busy)
            }
            HStack { ModelFilters() }.controlSize(.small)
            if busy { ProgressView().controlSize(.small) }
            if !info.isEmpty { Text(info).foregroundStyle(.secondary) }
            List {
                ForEach(repos,id:\.self) { repo in
                    VStack(alignment:.leading,spacing:8) {
                        Button { expand(repo) } label: {
                            Label(repo,systemImage:active == repo ? "chevron.down" : "chevron.right").font(.headline)
                        }.buttonStyle(.plain).disabled(busy)
                        if active == repo {
                            ForEach(releases,id:\.self) { release in
                                HStack {
                                    VStack(alignment:.leading) {
                                        Text(release.variant).lineLimit(2)
                                        Text("\(release.format) · \(sizeLabel(release.bytes)) · \(Hardware.hint(release))").foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Install") { app.enqueue(release) }
                                        .disabled(release.bytes > app.available || app.state.models.contains { $0.release == release })
                                }.padding(.leading)
                            }
                        }
                    }.padding(.vertical,5)
                }
                if let next { Button("Load More") { load(next) }.disabled(busy) }
            }
        }.padding().onAppear { load() }
    }
    func load(_ page:String? = nil) {
        guard !busy else { return }
        busy = true; active = ""; info = ""
        if page == nil { repos = []; next = nil }
        Task {
            defer { busy = false }
            do {
                let result = try await Catalog.search(search,page:page,token:Credentials.read(),format:app.state.format,task:app.state.task.isEmpty ? nil : app.state.task)
                repos += result.repos.filter { !repos.contains($0) }
                next = result.next
                if repos.isEmpty { info = "No matching repositories." }
            } catch { info = error.localizedDescription }
        }
    }
    func expand(_ repo:String) {
        releases = []; info = ""
        if active == repo { active = ""; return }
        active = repo; busy = true
        Task {
            defer { busy = false }
            do {
                releases = try await Catalog.variants(repo:repo,token:Credentials.read()).filter {
                    (app.state.format == "All" || $0.format.lowercased() == app.state.format.lowercased()) &&
                    (!app.state.gpuOnly || Hardware.fit($0) == true)
                }
                if releases.isEmpty { info = "No compatible variants for these filters." }
            } catch { info = error.localizedDescription }
        }
    }
}
