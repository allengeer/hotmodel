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
    @State private var search = ""
    @State private var credentials = false
    @State private var removing:LoRAStack?
    @State private var editing:UUID?
    @State private var name = ""
    @State private var category = ""
    var body:some View {
        let stacks = app.state.stacks ?? []
        let local = app.external.filter { $0.format == "LoRA" && SearchIndex([$0.name,$0.path]).matches(SearchIndex.tokens(search)) }
        let groups = Dictionary(grouping:stacks.filter { stack in
            SearchIndex([stack.name,stack.category,stack.base ?? ""] + stack.members.map(\.repo)).matches(SearchIndex.tokens(search))
        },by:\.category)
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
            TextField("Find a stack, category, base or LoRA",text:$search).textFieldStyle(.roundedBorder)
            if stacks.isEmpty && local.isEmpty {
                ContentUnavailableView("No LoRA stacks",systemImage:"square.stack.3d.up",description:Text("Open Discover → Civitai, expand a LoRA and choose Add to stack."))
            } else {
                List {
                    if !local.isEmpty {
                        Section("Local LoRAs · loras") {
                            ForEach(local,id:\.path) { item in
                                HStack {
                                    Text(item.name).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    if let bytes = item.bytes { Text(sizeLabel(bytes)) }
                                    Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:item.path)]) }
                                }
                            }
                        }
                    }
                    ForEach(groups.keys.sorted(),id:\.self) { category in
                        Section(category) {
                            ForEach(groups[category] ?? []) { stack in
                                stackView(stack)
                            }
                        }
                    }
                }
            }
        }.padding()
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
    func stackView(_ stack:LoRAStack) -> some View {
        let pending = stack.members.filter { !app.state.containsCivit($0) }
        return VStack(alignment:.leading,spacing:9) {
            HStack {
                Text(stack.name).font(.headline)
                Text(stack.base ?? "").foregroundStyle(.secondary)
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
            ForEach(stack.members,id:\.self) { member in
                HStack {
                    if let file = member.civit { Link(member.repo,destination:file.card).lineLimit(1) }
                    Spacer()
                    Text(member.variant).lineLimit(1)
                    Text(sizeLabel(member.bytes))
                    if app.state.containsCivit(member) { Image(systemName:"checkmark.circle").foregroundStyle(.teal) }
                    Button("Remove from stack",systemImage:"minus.circle") {
                        if let i = app.state.stacks?.firstIndex(where:{ $0.id == stack.id }) {
                            app.state.stacks?[i].members.removeAll { $0 == member }
                        }
                    }.labelStyle(.iconOnly).disabled(stack.members.count == 1)
                }.font(.caption)
            }
        }.padding(.vertical,8)
    }
}
