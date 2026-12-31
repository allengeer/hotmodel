import SwiftUI

struct DiscoverySources:View {
    @State private var civit = false
    var body:some View {
        VStack(spacing:0) {
            Picker("Source",selection:$civit) {
                Text("Hugging Face").tag(false)
                Text("Civitai").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width:300).padding(.top,12)
            if civit { CivitDiscover() } else { Discover() }
        }
    }
}

struct CivitDiscover:View {
    @EnvironmentObject var app:Coordinator
    @AppStorage("civitGrouping") private var grouping = GroupMode.flat
    @AppStorage("civitCompact") private var compact = false
    @State private var query = ""
    @State private var type = "LORA"
    @State private var filter = ""
    @State private var base = ""
    @State private var items = [Civitai.Item]()
    @State private var next:String?
    @State private var busy = false
    @State private var error = ""
    @State private var asking = false
    @State private var active:Int?
    @State private var selected:String?
    @AppStorage("civitTiles") private var tiles = true
    @State private var order = "Default"
    @State private var reverse = false
    @State private var indexes = [Int:SearchIndex]()
    @State private var pages = Set<String>()
    @State private var failed = false
    var results:[Civitai.Item] {
        let terms = SearchIndex.tokens(filter)
        let matches = items.filter { item in
            if let selected { return selected == item.key }
            guard base.isEmpty || item.modelVersions.contains(where:{ $0.baseModel == base }) else { return false }
            return terms.isEmpty || indexes[item.id]?.matches(terms) == true
        }
        guard order != "Default" else { return matches }
        return matches.sorted { a,b in
            let left = reverse ? b : a
            let right = reverse ? a : b
            switch order {
            case "Name": return left.name.localizedStandardCompare(right.name) == .orderedAscending
            case "Creator": return (left.creator?.username ?? "").localizedStandardCompare(right.creator?.username ?? "") == .orderedAscending
            case "Downloads": return (left.stats?.downloadCount ?? 0) > (right.stats?.downloadCount ?? 0)
            case "Likes": return (left.stats?.thumbsUpCount ?? 0) > (right.stats?.thumbsUpCount ?? 0)
            default: return app.state.rating(left.key) > app.state.rating(right.key)
            }
        }
    }
    var body:some View {
        VStack(spacing:10) {
            HStack {
                TextField("Search Civitai",text:$query).textFieldStyle(.roundedBorder).onSubmit { load() }
                Button("Search") { load() }.disabled(busy)
                Button("Ask Discover") { asking = true }.disabled(items.isEmpty || busy)
            }
            HStack {
                Picker("Model type",selection:$type) {
                    Text("All types").tag("")
                    ForEach(Civitai.types,id:\.self) { kind in
                        Text(kind == "LORA" ? "LoRA" : kind == "TextualInversion" ? "Embedding" : kind).tag(kind)
                    }
                }.disabled(busy).onChange(of:type) { _,_ in load() }
                Picker("Base",selection:$base) {
                    Text("All bases").tag("")
                    ForEach(Set(items.flatMap { $0.modelVersions.compactMap(\.baseModel) }).sorted(),id:\.self) { name in
                        Text(name).tag(name)
                    }
                }.onChange(of:base) { _,_ in selected = nil }
                Picker("Layout",selection:$tiles) {
                    Image(systemName:"square.grid.2x2").accessibilityLabel("Tiles").tag(true)
                    Image(systemName:"list.bullet").accessibilityLabel("List").tag(false)
                }.labelsHidden().pickerStyle(.segmented).frame(width:84)
            }
            HStack { BrowseLayout(mode:$grouping,compact:$compact) }
            let rows = results
            HStack {
                TextField("Filter loaded models by name, tag, creator or trigger word",text:$filter)
                    .textFieldStyle(.roundedBorder).onChange(of:filter) { _,_ in selected = nil }
                if selected != nil { Button("Show all") { selected = nil; filter = "" } }
                BrowseSort(order:$order,reverse:$reverse,choices:["Default","Name","Creator","Downloads","Likes","Rating"])
                Text("\(rows.count) of \(items.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            if !error.isEmpty { Text(error).foregroundStyle(.secondary) }
            if rows.isEmpty && (!filter.isEmpty || !base.isEmpty) {
                Button("No matches yet · Clear filters") { filter = ""; base = "" }.buttonStyle(.link)
            }
            ScrollView {
                LazyVStack(spacing:10) {
                    ModelBranches(rows:rows,mode:grouping,key:{ item in
                        grouping == .creator ? item.creator?.username ?? "Unknown" : item.type
                    }) { rows in
                        if tiles {
                            LazyVGrid(columns:[GridItem(.adaptive(minimum:compact ? 106 : 150,maximum:210),spacing:12)],spacing:14) {
                                ForEach(rows) { item in
                                    ModelTile(item:item,active:$active)
                                }
                            }
                        } else {
                            ForEach(rows) { item in
                                CivitRow(item:item,expanded:active == item.id,compact:compact) {
                                    active = active == item.id ? nil : item.id
                                }.modelFrame(highlight:active == item.id)
                            }
                        }
                    }
                    if selected == nil {
                        BrowseFooter(filtered:!filter.isEmpty || !base.isEmpty,next:next,busy:busy,failed:failed,load:load)
                    }
                }.padding(4)
            }.scrollContentBackground(.hidden)
        }.padding().buttonStyle(BrandButton()).tint(.teal).onAppear { if items.isEmpty { load() } }
        .sheet(isPresented:$asking) {
            AskDiscover(models:items.map(\.profile)) { repo in
                selected = repo
                active = items.first { $0.key == repo }?.id
            }.environmentObject(app)
        }
    }
    func load(_ page:String? = nil) {
        guard !busy else { return }
        busy = true; error = ""; failed = false; selected = nil
        if page == nil { pages = []; indexes = [:]; items = []; base = ""; active = nil; next = nil; filter = "" }
        Task {
            defer { busy = false }
            do {
                let batch = try await Civitai.search(query,type:type,page:page,token:Credentials.read(civit:true))
                for item in batch.items where item.visible && !items.contains(where:{ $0.id == item.id }) {
                    indexes[item.id] = item.browseIndex
                    items.append(item)
                }
                if let page { pages.insert(page) }
                next = batch.metadata?.nextPage.flatMap { pages.contains($0) ? nil : $0 }
                if items.isEmpty && next == nil { error = "No matching models on this page." }
            } catch { failed = true; self.error = error.localizedDescription }
        }
    }
}

struct CivitRow:View {
    @EnvironmentObject var app:Coordinator
    let item:Civitai.Item
    let expanded:Bool
    var compact = false
    var requiredBase:String?
    var media:String?
    var versions:[Civitai.Version] { item.modelVersions.filter { requiredBase == nil || $0.baseModel == requiredBase } }
    var samples:[URL] {
        if let media { return versions.flatMap { $0.images ?? [] }.filter { $0.type == media }.compactMap(\.thumbnail) }
        return versions.first?.images?.compactMap(\.thumbnail) ?? []
    }
    let toggle:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(alignment:.top,spacing:12) {
                if let sample = samples.first {
                    SampleImage(url:sample,side:compact && !expanded ? 50 : 104)
                }
                VStack(alignment:.leading,spacing:5) {
                    Button(action:toggle) {
                        Label(item.name,systemImage:expanded ? "chevron.down" : "chevron.right").font(.headline).lineLimit(2)
                    }.buttonStyle(.plain)
                    if let creator = item.creator?.username { Text(creator).font(.caption).foregroundStyle(.secondary) }
                    if !compact || expanded { ModelDetails(key:item.key,profile:item.profile,expanded:false) }
                }
                Spacer(minLength:0)
                if !expanded {
                    Button("Versions",action:toggle).buttonStyle(BrandButton())
                }
            }
            if expanded {
                let extra = samples.dropFirst().prefix(4)
                if !extra.isEmpty {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack {
                            ForEach(Array(extra),id:\.self) { url in SampleImage(url:url) }
                        }
                    }
                }
                ForEach(versions) { version in
                    Divider()
                    HStack {
                        VStack(alignment:.leading) {
                            Text(version.name).fontWeight(.medium)
                            Text(version.baseModel ?? "Base unknown").foregroundStyle(.secondary)
                            if let words = version.trainedWords, !words.isEmpty {
                                Text(words.joined(separator:", ")).font(.caption).lineLimit(3).textSelection(.enabled)
                            }
                        }
                        Spacer()
                        if let release = version.release(item) {
                            if release.format == "LoRA" { StackButton(release:release) }
                            Button(app.state.containsCivit(release) ? "In library or queue" : "Download · " + sizeLabel(release.bytes)) {
                                app.queueCivit([release])
                            }.disabled(app.state.containsCivit(release) || !app.online)
                        } else {
                            Link("View on Civitai",destination:URL(string:"https://civitai.com/models/\(item.id)?modelVersionId=\(version.id)")!)
                                .help("Direct downloads require a scanned primary SafeTensors file with SHA-256.")
                        }
                    }.controlSize(.small)
                }
            }
        }
    }
}

struct SampleImage:View {
    let url:URL
    var side:CGFloat = 104
    @State private var zoomed = false
    @State private var scale = 1.0
    var body:some View {
        AsyncImage(url:url) { phase in
            if let image = phase.image {
                Button { scale = 1; zoomed = true } label: {
                    image.resizable().scaledToFill().frame(width:side,height:side).clipped()
                        .clipShape(RoundedRectangle(cornerRadius:10))
                        .overlay(alignment:.bottomTrailing) {
                            Image(systemName:"plus.magnifyingglass").padding(5).background(.regularMaterial,in:Circle()).padding(5)
                        }
                }.buttonStyle(.plain).accessibilityLabel("Enlarge model sample")
                .sheet(isPresented:$zoomed) {
                    VStack {
                        HStack {
                            Text("Model sample").font(.headline)
                            Spacer()
                            Slider(value:$scale,in:1...4).frame(width:160).accessibilityLabel("Zoom")
                            Button("Fit") { scale = 1 }
                            Button("Done") { zoomed = false }.keyboardShortcut(.cancelAction)
                        }
                        GeometryReader { area in
                            ScrollView([.horizontal,.vertical]) {
                                AsyncImage(url:URL(string:url.absoluteString.replacingOccurrences(of:"width=320",with:"width=1600"))) { large in
                                    (large.image ?? image).resizable().scaledToFit()
                                        .frame(width:area.size.width*scale,height:area.size.height*scale)
                                }
                            }.background(.black)
                        }
                    }.padding().frame(width:680,height:500)
                }
            } else if phase.error == nil {
                ProgressView().controlSize(.small).frame(width:side,height:side)
            }
        }
    }
}

private struct ModelTile:View {
    let item:Civitai.Item
    @Binding var active:Int?
    @State private var hovered = false

    var body:some View {
        Button { active = item.id } label: {
            VStack(alignment:.leading,spacing:7) {
                RoundedRectangle(cornerRadius:12)
                    .fill(.secondary.opacity(0.1)).aspectRatio(1,contentMode:.fit)
                    .overlay {
                        GeometryReader { box in
                            AsyncImage(url:item.modelVersions.lazy.compactMap { $0.images?.compactMap(\.thumbnail).first }.first) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    Image(systemName:"photo").font(.title).foregroundStyle(.secondary)
                                }
                            }.frame(width:box.size.width,height:box.size.height)
                        }
                    }.clipShape(RoundedRectangle(cornerRadius:12))
                    .overlay(RoundedRectangle(cornerRadius:12).stroke(hovered || active == item.id ? Color.accentColor : .clear,lineWidth:2))
                Text(item.name).font(.callout.weight(.semibold)).lineLimit(1).padding(.horizontal,3)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).padding(6).background(.teal.opacity(0.08),in:RoundedRectangle(cornerRadius:13)).onHover { hovered = $0 }
        .accessibilityLabel(item.name).accessibilityHint("Show model details and versions")
        .help(item.name)
        .popover(isPresented:Binding(get:{ active == item.id },set:{ if !$0 && active == item.id { active = nil } })) {
            ScrollView {
                CivitRow(item:item,expanded:true) { active = nil }.padding()
            }.frame(width:510,height:410)
        }
    }
}

struct BrowseSort:View {
    @Binding var order:String
    @Binding var reverse:Bool
    let choices:[String]
    var body:some View {
        Picker("Sort loaded results",selection:$order) {
            ForEach(choices,id:\.self) { Text($0) }
        }.labelsHidden().frame(width:120).help("Sort loaded results")
        .onChange(of:order) { reverse = false }
        Button { reverse.toggle() } label: {
            Image(systemName:(["Name","Creator"].contains(order) != reverse) ? "arrow.up" : "arrow.down")
        }.disabled(order == "Default").accessibilityLabel("Reverse sort order").help("Reverse sort order")
    }
}

struct BrowseFooter:View {
    let filtered:Bool
    let next:String?
    let busy:Bool
    let failed:Bool
    let load:(String?)->Void
    var body:some View {
        if busy {
            ProgressView().controlSize(.small).padding(8)
        } else if failed {
            Button("Retry") { load(next) }
        } else if let next {
            GeometryReader { proxy in
                // Filters apply to loaded results. Never crawl the catalog to fill a short filtered list.
                let viewport = proxy.bounds(of:.scrollView)
                let nearEnd = (viewport?.maxY ?? 0) >= -80
                let ready = nearEnd && (!filtered || (viewport?.maxY ?? 0) < 16)
                Color.clear.task(id:ready ? next : nil) {
                    guard ready else { return }
                    do { try await Task.sleep(for:.milliseconds(250)) } catch { return }
                    load(next)
                }
            }.frame(height:12)
        }
    }
}
