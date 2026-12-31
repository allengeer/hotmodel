import SwiftUI

struct StackButton:View {
    @EnvironmentObject var app:Coordinator
    let release:Release
    @State private var creating = false
    @State private var name = ""
    @State private var category = ""
    var body:some View {
        Menu("Add to stack") {
            Button("New stack…") {
                name = ""
                category = release.civit?.category ?? "Other"
                creating = true
            }
            ForEach(app.state.stacks ?? []) { stack in
                Button("\(stack.name) · \(stack.base ?? "")") { add(stack) }
                    .disabled(stack.base != release.civit?.base || stack.members.contains { $0.civit?.modelID == release.civit?.modelID })
            }
        }.fixedSize().disabled(release.civit?.base.isEmpty != false)
        .alert("New LoRA stack",isPresented:$creating) {
            TextField("Stack name",text:$name)
            TextField("Category",text:$category)
            Button("Create") {
                add(LoRAStack(name:name.trimmingCharacters(in:.whitespacesAndNewlines),category:category.isEmpty ? "Other" : category))
            }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            Button("Cancel",role:.cancel) {}
        } message: { Text("Choose a name and category. Stacks group LoRAs for the same base model.") }
    }
    func add(_ stack:LoRAStack) {
        var value = stack
        do {
            try value.add(release)
            var stacks = app.state.stacks ?? []
            if let i = stacks.firstIndex(where:{ $0.id == value.id }) { stacks[i] = value }
            else { stacks.append(value) }
            app.state.stacks = stacks
        } catch { app.message = error.localizedDescription }
    }
}

struct StackLibrary:View {
    @EnvironmentObject var app:Coordinator
    @State private var query = StackQuery()
    @State private var credentials = false
    @State private var removing:LoRAStack?
    @State private var editing:UUID?
    @State private var name = ""
    @State private var category = ""
    var body:some View {
        let stacks = app.state.stacks ?? []
        let matches = query.apply(stacks)
        let local = localMatches
        VStack {
            HStack {
                Button(app.hasCivitKey ? "Civitai key saved" : "Set Civitai key",systemImage:"key") { credentials = true }
                    .popover(isPresented:$credentials) { CivitKey().padding().frame(width:380) }
                Spacer()
                if let root = app.state.root {
                    let folder = root.appendingPathComponent("loras")
                    Button("Show loras folder",systemImage:"folder") { NSWorkspace.shared.open(folder) }
                        .disabled(!FileManager.default.fileExists(atPath:folder.path)).help(folder.path)
                }
            }.onAppear { app.refreshKeyStatus() }
            HStack {
                TextField("Find stack, LoRA, base, version or filename",text:$query.search).textFieldStyle(.roundedBorder)
                Menu("Filter",systemImage:"line.3.horizontal.decrease.circle") {
                    Picker("Base",selection:$query.base) {
                        Text("All bases").tag("")
                        ForEach(Set(stacks.compactMap(\.base) + app.external.compactMap { $0.lora?.base_model }).sorted(),id:\.self) { Text($0) }
                    }
                    Picker("Category",selection:$query.category) {
                        Text("All categories").tag("")
                        ForEach(Set(stacks.map(\.category) + app.external.compactMap { $0.lora?.category }).sorted(),id:\.self) { Text($0) }
                    }
                }.fixedSize()
                BrowseSort(order:$query.order,reverse:$query.reverse,choices:["Name","Size","Members"])
            }
            HStack {
                Text("\(matches.count) stacks · \(local.count) local files").font(.caption).foregroundStyle(.secondary)
                Text([query.base,query.category].filter { !$0.isEmpty }.joined(separator:" · ")).font(.caption.bold())
                Spacer()
                if !query.search.isEmpty || !query.base.isEmpty || !query.category.isEmpty {
                    Button("Reset") { query = StackQuery() }
                }
            }
            if matches.isEmpty && local.isEmpty {
                ContentUnavailableView("No matching LoRAs",systemImage:"square.stack.3d.up",description:Text("Clear filters or choose Add to stack in Discover → Civitai."))
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:14) {
                        ForEach(matches) { stack in
                            stackView(stack).padding(14).background(.background,in:RoundedRectangle(cornerRadius:14))
                        }
                        if !local.isEmpty {
                            Text("Local LoRAs").font(.headline)
                            ForEach(local,id:\.path) { item in
                                HStack {
                                    ModelArtwork(file:nil,path:item.path,title:item.displayName)
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(item.displayName).font(.headline).lineLimit(2).help(item.path)
                                        if let meta = item.lora {
                                            Text([meta.base_model,meta.creator,meta.category].compactMap { $0 }.joined(separator:" · "))
                                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if let bytes = item.bytes { Text(sizeLabel(bytes)) }
                                    Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:item.path)]) }
                                }.modelFrame()
                            }
                        }
                    }.padding(4)
                }
            }
        }.padding().buttonStyle(BrandButton())
        .alert("Edit stack",isPresented:Binding(get:{ editing != nil },set:{ if !$0 { editing = nil } }),presenting:editing) { id in
            TextField("Stack name",text:$name)
            TextField("Category",text:$category)
            Button("Save") {
                if let i = app.state.stacks?.firstIndex(where:{ $0.id == id }) {
                    app.state.stacks?[i].name = name.trimmingCharacters(in:.whitespacesAndNewlines)
                    app.state.stacks?[i].category = category.isEmpty ? "Other" : category
                }
            }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            Button("Cancel",role:.cancel) {}
        }
        .alert("Remove stack?",isPresented:Binding(get:{ removing != nil },set:{ if !$0 { removing = nil } }),presenting:removing) { stack in
            Button("Remove",role:.destructive) { app.state.stacks?.removeAll { $0.id == stack.id } }
            Button("Cancel",role:.cancel) {}
        } message: { _ in Text("Downloaded files and queued downloads stay in the library.") }
    }
    var localMatches:[LocalItem] {

        let terms = SearchIndex.tokens(query.search)
        return app.external.filter { item in
            guard item.format == "LoRA", query.base.isEmpty || item.lora?.base_model == query.base,
                  query.category.isEmpty || item.lora?.category == query.category else { return false }
            return SearchIndex([item.displayName,item.name,item.path,item.lora?.creator ?? "",item.lora?.category ?? ""]).matches(terms)
        }
            .sorted { a,b in
                let left = query.reverse ? b : a
                let right = query.reverse ? a : b
                if query.order == "Size", left.bytes != right.bytes { return (left.bytes ?? -1) > (right.bytes ?? -1) }
                return left.displayName.localizedStandardCompare(right.displayName) == .orderedAscending
            }
    }
    func stackView(_ stack:LoRAStack) -> some View {
        let pending = stack.members.filter { !app.state.containsCivit($0) }
        return VStack(alignment:.leading,spacing:9) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text(stack.name).font(.headline)
                    Text([stack.category,stack.base ?? "",sizeLabel(stack.totalBytes)].joined(separator:" · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(pending.isEmpty ? "All in library or queue" : "Download stack · " + sizeLabel(pending.reduce(0){ $0 + $1.bytes })) {
                    app.queueCivit(stack.members)
                }.disabled(pending.isEmpty || !app.online)
                Button("Edit stack",systemImage:"pencil") {
                    name = stack.name
                    category = stack.category
                    editing = stack.id
                }.labelStyle(.iconOnly)
                Button("Remove",systemImage:"trash") { removing = stack }.labelStyle(.iconOnly)
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:148),spacing:12)],spacing:12) {
                ForEach(stack.members,id:\.self) { member in
                    VStack(alignment:.leading,spacing:5) {
                        if let file = member.civit {
                            Link(destination:file.card) {
                                VStack(alignment:.leading,spacing:7) {
                                    ModelArtwork(file:file,side:128,title:member.displayName)
                                    Text(member.displayName).font(.callout.bold()).lineLimit(1)
                                }
                            }.buttonStyle(.plain).help(member.displayName)
                        }
                        Text(member.variant).lineLimit(1).foregroundStyle(.secondary)
                        HStack {
                            Text(sizeLabel(member.bytes))
                            if app.state.containsCivit(member) {
                                Image(systemName:"checkmark.circle.fill").foregroundStyle(.teal).help("In library or queue")
                            }
                            Spacer()
                            Button("Remove from stack",systemImage:"minus") {
                                if let i = app.state.stacks?.firstIndex(where:{ $0.id == stack.id }) {
                                    app.state.stacks?[i].members.removeAll { $0 == member }
                                }
                            }.labelStyle(.iconOnly).disabled(stack.members.count == 1)
                        }
                    }.font(.caption).frame(width:128).padding(9)
                        .background(.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:12))
                }
            }
        }
    }
}
