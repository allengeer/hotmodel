import SwiftUI

struct Library: View {
    @EnvironmentObject var app:Coordinator
    var body: some View {
        // Keep navigation independent of the selected page’s intrinsic width.
        HStack(spacing:0) {
            List(selection:$app.section) {
                Label("Library",systemImage:"square.stack.3d.up").tag("Library")
                Label("Hot Today",systemImage:"flame.fill").tag("Hot Today")
                Label("Discover",systemImage:"magnifyingglass").tag("Discover")
                Label("LoRA Stacks",systemImage:"square.stack.3d.forward.dottedline").tag("LoRA Stacks")
                Label("Downloads",systemImage:"arrow.down.to.line").badge(app.state.jobs.count).tag("Downloads")
                Label("Updates",systemImage:"arrow.down.circle").badge(app.updates.count).tag("Updates")
                Label("Archive",systemImage:"archivebox").tag("Archive")
                Label("Preferences",systemImage:"gearshape").tag("Preferences")
            }.listStyle(.sidebar)
            .safeAreaInset(edge:.bottom) {
                VStack(alignment:.leading,spacing:6) {
                    Label(sizeLabel(app.available) + " free",systemImage:"externaldrive")
                    Text(app.state.lastCheck.map { "Checked " + $0.formatted(.relative(presentation:.named)) } ?? "Not checked yet")
                }.font(.caption).foregroundStyle(.secondary).padding()
            }
            .frame(width:175)
            Divider()

            VStack(spacing:0) {
                if !app.message.isEmpty {
                    HStack {
                        Text(app.message).textSelection(.enabled)
                        Spacer()
                        Button("Dismiss") { app.message = "" }
                    }.padding().background(.orange.opacity(0.1))
                }
                if app.section == "Hot Today" { Discover(hot:true) }
                else if app.section == "Discover" { DiscoverySources() }
                else if app.section == "LoRA Stacks" { StackLibrary() }
                else if app.section == "Downloads" { DownloadQueue() }
                else if app.section == "Preferences" { Preferences() }
                else { inventory }
                if app.section != "Downloads" && !app.state.jobs.isEmpty { Divider(); TransferBar().padding() }
            }
            .frame(minWidth:0,maxWidth:.infinity,maxHeight:.infinity)
            .navigationTitle(app.section)
            .toolbar {
                if app.checking { ProgressView().controlSize(.small) }
                Button("Check Now",systemImage:"arrow.clockwise") { app.check() }.disabled(app.checking || !app.online)
            }
        }.task(id:app.state.models.map { $0.release.repo }) {
            await app.indexManaged(app.state.models.filter { $0.release.civit == nil }.map { $0.release.repo })
        }.onChange(of:app.state) { _,_ in app.save() }
    }
    var inventory: some View {
        let items = app.section == "Updates" ? app.updates : app.state.models.filter { $0.archived == (app.section == "Archive") }
        let external = app.section == "Library" ? app.external : []
        let owned = items.map { model in
            ModelEntry(LocalItem(name:model.release.repo,path:model.folder.path,provider:model.release.civit == nil ? "HotModel" : "Civitai",
                                 lastUsed:model.lastUsed,parts:app.modelParts[model.id] ?? [],
                                 format:model.release.format,bytes:model.release.bytes),state:app.state,managed:model)
        }
        return ModelList(items:owned + external.map { ModelEntry($0,state:app.state) }).id(app.section)
    }
}

private let sea = Color(red:0.063,green:0.176,blue:0.196)
private let mintInk = Color(red:0.525,green:0.91,blue:0.824)

struct BrandMark: View {
    var body:some View {
        if let url = Bundle.main.url(forResource:"HotModel",withExtension:"png"),
           let image = NSImage(contentsOf:url) {
            Image(nsImage:image).resizable().scaledToFit().accessibilityHidden(true)
        } else { Image(systemName:"square.stack.3d.up.fill") }
    }
}

struct ModelList: View {
    @EnvironmentObject var app:Coordinator
    @State private var query = ModelQuery()
    @State private var selected = Set<String>()
    @State private var comparing = false
    let items:[ModelEntry]
    var compact = false
    var body: some View {
        let rows = query.apply(items)
        let sizes = rows.compactMap(\.item.bytes)
        VStack(spacing:0) {
            HStack(spacing:8) {
                if !compact { BrandMark().frame(width:24,height:24).padding(5).background(.white,in:RoundedRectangle(cornerRadius:9)) }
                Text(compact ? "Already installed" : "Models").font(.headline)
                Text("\(rows.count) of \(items.count)").foregroundStyle(mintInk).monospacedDigit()
                Spacer()
                if !sizes.isEmpty {
                    Text(sizeLabel(sizes.reduce(0,+)) + (sizes.count == rows.count ? "" : " known"))
                        .fontWeight(.semibold).monospacedDigit()
                }
            }.foregroundStyle(.white).padding(compact ? 9 : 14).background(sea)
            HStack(spacing:8) {
                TextField("Find model, base, category or file",text:$query.search).textFieldStyle(.roundedBorder)
                Menu {
                    Picker("Format",selection:$query.format) {
                        Text("All formats").tag("")
                        ForEach(Set(items.compactMap { $0.item.format }).sorted(),id:\.self) { Text($0).tag($0) }
                    }
                    Picker("Source",selection:$query.source) {
                        Text("All sources").tag("")
                        ForEach(Set(items.map { $0.item.provider }).sorted(),id:\.self) { Text($0).tag($0) }
                    }
                    let files = items.compactMap { $0.managed?.release.civit }
                    if !files.isEmpty {
                        Picker("Base",selection:$query.base) {
                            Text("All bases").tag("")
                            ForEach(Set(files.map(\.base)).filter { !$0.isEmpty }.sorted(),id:\.self) { Text($0) }
                        }
                        Picker("Category",selection:$query.category) {
                            Text("All categories").tag("")
                            ForEach(Set(files.map(\.category)).sorted(),id:\.self) { Text($0) }
                        }
                    }
                    Picker("Activity",selection:$query.usage) {
                        Text("All activity").tag("")
                        ForEach(["Active this month","Forgotten","Unknown use"],id:\.self) { Text($0).tag($0) }
                    }
                    Divider()
                    Button("Reset All") { query = ModelQuery() }
                } label: {
                    Label("Filter",systemImage:[query.source,query.format,query.usage,query.base,query.category].allSatisfy(\.isEmpty) ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }.fixedSize()
                Picker("Sort by",selection:$query.order) {
                    ForEach(["Name","Size","Last use","Frequency","Rating","Downloads","Likes"],id:\.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width:103)
                Button { query.reverse.toggle() } label: {
                    Image(systemName:(query.order == "Name") != query.reverse ? "arrow.up" : "arrow.down")
                }.help("Reverse sort order")
            }.buttonStyle(BrandButton()).padding(8)
            if !compact && !selected.isEmpty {
                HStack {
                    Text("\(selected.count) of 4 selected").font(.callout)
                    Spacer()
                    Button("Clear selection") { selected.removeAll() }.buttonStyle(.plain)
                    Button("Compare",systemImage:"rectangle.split.2x1") { comparing = true }
                        .buttonStyle(BrandButton()).disabled(selected.count < 2)
                }.padding(.horizontal,12).padding(.bottom,8)
            }
            let filters = [query.source,query.format,query.usage,query.base,query.category].filter { !$0.isEmpty }
            if !filters.isEmpty {
                HStack {
                    Text(filters.joined(separator:" · ")).font(.caption)
                    Spacer()
                    Button("Clear") { query = ModelQuery() }.buttonStyle(.link)
                }.padding(.horizontal,10).padding(.bottom,6)
            }
            Divider()
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(rows) { row in
                        HStack(spacing:0) {
                            if !compact {
                                Toggle("Select \(row.displayName) for comparison",isOn:Binding(
                                    get:{ selected.contains(row.id) },
                                    set:{ if $0 { selected.insert(row.id) } else { selected.remove(row.id) } }
                                )).toggleStyle(.checkbox).labelsHidden().padding(.leading,12)
                                .help("Select up to four models to compare")
                                .disabled(selected.count >= 4 && !selected.contains(row.id))
                            }
                            InventoryRow(row:row,compact:compact)
                        }
                        Divider().padding(.leading,12)
                    }
                }
            }.overlay {
                if rows.isEmpty {
                    if !items.isEmpty {
                        Button("No matches · Reset filters") { query = ModelQuery() }.buttonStyle(.link)
                    } else {
                        ContentUnavailableView {
                            Label(app.section == "Updates" ? "No verified updates" : "No models here",systemImage:"square.stack.3d.up")
                        } actions: { Button("Browse Hugging Face") { app.section = "Discover" } }
                    }
                }
            }
            if !compact {
                Divider()
                Label("Frequency counts distinct days with observed use in the last 30 days.",systemImage:"info.circle")
                    .font(.caption).foregroundStyle(.secondary).padding(10)
            }
        }.background(Color(nsColor:.controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(.secondary.opacity(0.17)))
            .padding(compact ? 0 : 14)
            .onChange(of:items.map(\.id)) { _,ids in selected.formIntersection(ids) }
            .sheet(isPresented:$comparing) {
                LibraryComparison(rows:items.filter { selected.contains($0.id) })
            }
    }
}

struct InventoryRow: View {
    @EnvironmentObject var app:Coordinator
    @Environment(\.colorScheme) var scheme
    let row:ModelEntry
    let compact:Bool
    @State private var expanded = false
    @State private var action = ""
    var item:LocalItem { row.item }
    var accent:Color { scheme == .dark ? mintInk : Color(red:0,green:0.42,blue:0.39) }
    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:9) {
                Button { expanded.toggle() } label: {
                    Image(systemName:expanded ? "chevron.down" : "chevron.right").font(.caption.bold()).frame(width:12)
                }.buttonStyle(.plain).accessibilityLabel("Show files for " + row.displayName)
                if item.format == "LoRA" {
                    ModelArtwork(file:row.managed?.release.civit,path:item.parts.first ?? item.path)
                } else {
                    Image(systemName:item.parts.count > 1 ? "square.stack.3d.up.fill" : "cube.fill")
                    .foregroundStyle(accent).frame(width:30,height:30).background(accent.opacity(0.1),in:RoundedRectangle(cornerRadius:8))
                }
                VStack(alignment:.leading,spacing:3) {
                    Text(row.displayName).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text(subtitle).font(.caption).lineLimit(1).foregroundStyle(accent)
                }.help(item.path)
                Spacer(minLength:2)
                Text(item.bytes.map(sizeLabel) ?? "Unknown size").fontWeight(.semibold).monospacedDigit()
                if !compact { actions }
            }
            HStack(spacing:12) {
                Label(item.lastUsed.map { "Last used " + $0.formatted(.relative(presentation:.named)) } ?? "Last use unknown",systemImage:"clock")
                Label(row.frequency.map { "\($0) active " + ($0 == 1 ? "day" : "days") + " / 30" } ?? "Frequency unknown",systemImage:"chart.bar.fill")
                    .help("Distinct days observed in the past 30 days. File reads and loaded models are estimates.")
                if row.forgotten { Text("Forgotten").foregroundStyle(.orange) }
            }.font(.caption).foregroundStyle(.primary.opacity(0.78)).padding(.leading,21)
            if let model = row.managed {
                Text(model.status).font(.caption).foregroundStyle(accent).padding(.leading,21)
            }
            if !compact {
                if let release = row.managed?.release, let file = release.civit {
                    HStack {
                        Text([release.format,file.category,file.base].joined(separator:" · "))
                        Link("Civitai",destination:file.card)
                        if release.format == "LoRA" { StackButton(release:release) }
                    }.font(.caption).padding(.leading,21)
                } else {
                    ModelDetails(key:row.ratingKey,profile:row.profile,expanded:expanded,local:row.managed == nil)
                        .padding(.leading,21)
                }
            }
            if expanded {
                VStack(alignment:.leading,spacing:4) {
                    Text(item.path).textSelection(.enabled).foregroundStyle(.secondary)
                    if item.parts.count > 1 {
                        ForEach(item.parts.sorted(),id:\.self) { part in
                            Label(URL(fileURLWithPath:part).lastPathComponent,systemImage:"doc").help(part)
                        }
                    }
                }.font(.caption.monospaced()).padding(.leading,21)
            }
        }.padding(compact ? 8 : 13)
            .background(expanded ? accent.opacity(0.045) : .clear)
            .confirmationDialog("\(action) — \(item.name)?",isPresented:Binding(get:{ !action.isEmpty },set:{ if !$0 { action = "" } }),titleVisibility:.visible) {
                if let model = row.managed {
                    Button(action,role:action == "Move to Trash" ? .destructive : nil) { app.manage(model,delete:action == "Move to Trash") }
                }
                Button("Cancel",role:.cancel) {}
            }
    }
    var subtitle:String {
        var fields = [item.provider]
        if let format = item.format { fields.append(format) }
        if item.parts.count > 1 { fields.append("\(item.parts.count) files") }
        if let release = row.managed?.release {
            fields.append(release.variant)
            if release.civit == nil { fields.append(String(release.revision.prefix(8))) }
        }
        return fields.joined(separator:" · ")
    }
    @ViewBuilder var actions:some View {
        if let model = row.managed, app.updates.contains(model) { UpdateButton(model:model) }
        Menu {
            if item.path.hasPrefix("/") {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:item.path)]) }
            } else {
                Button("Open " + item.provider) {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:item.provider == "Ollama" ? "com.electron.ollama" : "com.lmstudio.app") { NSWorkspace.shared.open(url) }
                    else { app.message = "Open " + item.provider + " to manage this model." }
                }
            }
            Button("Mark Used Today") {
                let now = Date()
                if let model = row.managed, let i = app.state.models.firstIndex(where:{ $0.id == model.id }) {
                    app.state.models[i].lastUsed = now
                } else if let i = app.external.firstIndex(where:{ $0.path == item.path }) {
                    app.external[i].lastUsed = now
                    app.state.observed[item.path] = now
                }
                app.state.recordDay(now,key:row.id)
                app.save()
            }
            if let model = row.managed {
                Button(model.archived ? "Restore…" : "Archive…") { action = model.archived ? "Restore" : "Archive" }
                Button("Move to Trash…",role:.destructive) { action = "Move to Trash" }
            }
        } label: { Image(systemName:"ellipsis.circle") }.fixedSize()
    }
}

struct Discover: View {
    var hot = false
    @EnvironmentObject var app:Coordinator
    @State private var asking = false
    @State private var search = ""
    @State private var repos = [String]()
    @State private var indexes = [String:SearchIndex]()
    @State private var profiles = [String:ModelProfile]()
    @State private var filter = ""
    @State private var order = "Default"

    @State private var reverse = false
    @State private var pages = Set<String>()
    @State private var failed = false
    func profile(_ repo:String) -> ModelProfile? {
        hot ? app.today.first(where:{ $0.repo == repo })?.profile : profiles[repo]
    }
    var visible:[String] {
        let terms = SearchIndex.tokens(filter)
        let source = hot ? app.today.map(\.repo) : repos
        let rows = source.filter { repo in
            terms.isEmpty || (indexes[repo] ?? SearchIndex(profile(repo)?.searchFields ?? [repo])).matches(terms)
        }
        guard order != "Default" else { return rows }
        func value(_ repo:String) -> Double {
            switch order {
            case "Rating": return Double(app.state.rating(repo))
            case "Likes": return Double(profile(repo)?.likes ?? -1)
            case "Trend": return profile(repo)?.trendingScore ?? -1
            default: return Double(profile(repo)?.downloads ?? -1)
            }
        }
        return rows.sorted { a,b in
            if order == "Name" {
                return a.localizedStandardCompare(b) == (reverse ? .orderedDescending : .orderedAscending)
            }
            return reverse ? value(a) < value(b) : value(a) > value(b)
        }
    }
    @State private var next:String?
    @State private var active = ""
    @State private var releases = [Release]()
    @State private var busy = false
    @State private var info = ""
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            if hot {
                HStack {
                    Image(systemName:"flame.fill").foregroundStyle(.orange).font(.title)
                    Text(Date.now,format:.dateTime.weekday(.wide).month().day()).font(.title2.bold())
                    Spacer()
                    Button("Refresh") { app.refreshHot(manual:true) }.disabled(app.loadingHot || busy)
                }
                Text("Top 100 trending text models on Hugging Face. Benchmark scores are unverified and settings may differ. Local highs compare past refreshes on this Mac. New means added in the past 30 days.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if app.loadingHot { ProgressView().controlSize(.small) }
                else if !app.hotError.isEmpty { Text(app.hotError).foregroundStyle(.orange) }
                else if app.today.isEmpty { Text("No new picks today.") }
            } else {
            HStack {
                TextField("Search Hugging Face",text:$search).textFieldStyle(.roundedBorder).onSubmit { load() }
                Button("Search") { load() }.disabled(busy)
                Button("Ask Discover",systemImage:"text.magnifyingglass") { asking = true }
                    .disabled(busy || repos.isEmpty)
                    .sheet(isPresented:$asking) {
                        AskDiscover(models:repos.compactMap { profiles[$0] }) { repo in
                            filter = repo
                            if active != repo { expand(repo) }
                        }.environmentObject(app)
                    }
            }
            }
            HStack { ModelFilters(showTask:!hot) }.controlSize(.small)
            HStack {
                TextField("Filter loaded results by name, task, format, license or platform",text:$filter)
                    .textFieldStyle(.roundedBorder)
                BrowseSort(order:$order,reverse:$reverse,choices:["Default","Name","Downloads","Likes","Trend","Rating"])
            }
            if !info.isEmpty { Text(info).foregroundStyle(.secondary) }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    let results = visible
                    if results.isEmpty && !filter.isEmpty {
                        Button("No matches in loaded results · Clear filter") { filter = "" }.buttonStyle(.link)
                    }
                    ForEach(results,id:\.self) { repo in
                        VStack(alignment:.leading,spacing:8) {
                            Button { expand(repo) } label: {
                                Label(repo,systemImage:active == repo ? "chevron.down" : "chevron.right").font(.headline)
                                    .lineLimit(1).truncationMode(.middle).help(repo)
                            }.buttonStyle(.plain).disabled(busy)
                            ModelDetails(key:repo,profile:profile(repo),expanded:active == repo)
                                .padding(.leading)
                            if hot, let pick = app.today.first(where: { $0.repo == repo }) {
                                HStack {
                                    VStack(alignment:.leading,spacing:4) {
                                        Label("Why it’s hot",systemImage:"flame.fill").font(.caption.bold()).foregroundStyle(.orange)
                                        Text(pick.reason).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                                    }
                                    Spacer()
                                    Button(active == repo ? "Hide variants" : "Choose download") { expand(repo) }.disabled(busy)
                                }.padding(.leading)
                            }
                            if active == repo {
                                ForEach(releases,id:\.self) { release in
                                    HStack {
                                        VStack(alignment:.leading) {
                                            Text(release.variant).lineLimit(2)
                                            Text("\(release.format) · \(sizeLabel(release.bytes)) · \(Hardware.hint(release))").foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button(hot ? "Download" : "Install") { app.enqueue(release) }
                                            .disabled(release.bytes > app.available || app.state.models.contains { $0.release == release })
                                    }.padding(.leading)
                                }
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
                            .background(.background,in:RoundedRectangle(cornerRadius:12))
                    }
                    BrowseFooter(filtered:!filter.isEmpty,next:next,busy:busy,failed:failed,load:load).frame(maxWidth:.infinity)
                }
            }
        }.padding()
        .onChange(of:app.state.format) { _,_ in if !busy { active = ""; releases = [] } }
        .onChange(of:app.state.gpuOnly) { _,_ in if !busy { active = ""; releases = [] } }
        .onAppear {
            if !hot { load() }
            else if app.state.hotFeed.map({ Calendar.current.isDateInToday($0.date) }) != true { app.refreshHot(manual:true) }
        }
    }
    func load(_ page:String? = nil) {
        guard !busy else { return }
        busy = true; failed = false; info = ""
        if page == nil { pages = []; active = ""; repos = []; profiles = [:]; indexes = [:]; next = nil; filter = "" }
        Task {
            defer { busy = false }
            do {
                let result = try await Catalog.search(search,page:page,token:Credentials.read(),format:app.state.format,task:app.state.task.isEmpty ? nil : app.state.task)
                for model in result.repos {
                    if profiles[model.id] == nil { repos.append(model.id) }
                    profiles[model.id] = model
                    indexes[model.id] = SearchIndex(model.searchFields)
                }
                if let page { pages.insert(page) }
                next = result.next.flatMap { pages.contains($0) ? nil : $0 }
                if repos.isEmpty { info = "No matching repositories." }
            } catch { failed = true; info = error.localizedDescription }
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
