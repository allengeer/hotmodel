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
    var results:[Civitai.Item] {
        let terms = SearchIndex.tokens(filter)
        return items.filter { item in
            if let selected { return selected == item.key }
            guard base.isEmpty || item.modelVersions.contains(where:{ $0.baseModel == base }) else { return false }
            return terms.isEmpty || SearchIndex(item.profile.searchFields).matches(terms)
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
            }
            HStack {
                TextField("Filter by base, creator, category or tag",text:$filter)
                    .textFieldStyle(.roundedBorder).onChange(of:filter) { _,_ in selected = nil }
                if selected != nil { Button("Show all") { selected = nil; filter = "" } }
                Text("\(results.count) models").foregroundStyle(.secondary)
            }
            if busy { ProgressView().controlSize(.small) }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            List {
                ForEach(results) { item in
                    CivitRow(item:item,expanded:active == item.id) {
                        active = active == item.id ? nil : item.id
                    }.padding(.vertical,8)
                }
                if let next { Button("Load More") { load(next) }.disabled(busy) }
            }
        }.padding().onAppear { if items.isEmpty { load() } }
        .sheet(isPresented:$asking) {
            AskDiscover(models:items.map(\.profile)) { repo in
                selected = repo
                active = items.first { $0.key == repo }?.id
            }.environmentObject(app)
        }
    }
    func load(_ page:String? = nil) {
        guard !busy else { return }
        busy = true; error = ""; selected = nil
        if page == nil { items = []; base = ""; active = nil; next = nil; filter = "" }
        Task {
            defer { busy = false }
            do {
                let batch = try await Civitai.search(query,type:type,page:page,token:Credentials.read(civit:true))
                for item in batch.items where item.visible && !items.contains(where:{ $0.id == item.id }) {
                    items.append(item)
                }
                next = batch.metadata?.nextPage
                if items.isEmpty { error = "No matching models on this page." }
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct CivitRow:View {
    @EnvironmentObject var app:Coordinator
    let item:Civitai.Item
    let expanded:Bool
    let toggle:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(alignment:.top,spacing:12) {
                if let sample = item.modelVersions.first?.images?.compactMap(\.thumbnail).first {
                    SampleImage(url:sample)
                }
                VStack(alignment:.leading,spacing:5) {
                    Button(action:toggle) {
                        Label(item.name,systemImage:expanded ? "chevron.down" : "chevron.right").font(.headline).lineLimit(2)
                    }.buttonStyle(.plain)
                    if let creator = item.creator?.username { Text(creator).font(.caption).foregroundStyle(.secondary) }
                    ModelDetails(key:item.key,profile:item.profile,expanded:false)
                }
            }
            if expanded {
                let extra = item.modelVersions.first?.images?.compactMap(\.thumbnail).dropFirst().prefix(4) ?? []
                if !extra.isEmpty {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack {
                            ForEach(Array(extra),id:\.self) { url in SampleImage(url:url) }
                        }
                    }
                }
                ForEach(item.modelVersions) { version in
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
    @State private var zoomed = false
    @State private var scale = 1.0
    var body:some View {
        AsyncImage(url:url) { phase in
            if let image = phase.image {
                Button { scale = 1; zoomed = true } label: {
                    image.resizable().scaledToFill().frame(width:104,height:104).clipped()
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
                ProgressView().controlSize(.small).frame(width:104,height:104)
            }
        }
    }
}
