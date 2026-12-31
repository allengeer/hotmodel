import SwiftUI

struct AskDiscover:View {
    @EnvironmentObject var app:Coordinator
    @Environment(\.dismiss) private var dismiss
    let models:[ModelProfile]
    let open:(String) -> Void
    @State private var prompt = ""
    @State private var selected = [String]()
    @State private var comparing = false
    @State private var matches = [ModelProfile]()
    @FocusState private var focused:Bool

    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("Ask Discover",systemImage:"text.magnifyingglass").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("Search \(models.count) visible models using local keywords and task matches. Compare up to three.").foregroundStyle(.secondary)
            HStack {
                TextField("Which models can transcribe audio?",text:$prompt)
                    .focused($focused).onSubmit { search(prompt) }.textFieldStyle(.roundedBorder)
                Button("Find") { search(prompt) }.buttonStyle(.borderedProminent)
            }.controlSize(.large)
            HStack {
                ForEach(["Describe images","Coding on Apple silicon","Most popular under 8B","Compare models"],id:\.self) { suggestion in
                    Button(suggestion) { prompt = suggestion; search(suggestion) }
                }
            }.controlSize(.small)
            HStack {
                Text("\(matches.count) matches").font(.headline)
                Spacer()
                if !selected.isEmpty { Button("Clear selection") { selected = []; comparing = false } }
                Button(comparing ? "Edit selection" : "Compare (\(selected.count)/3)") { comparing.toggle() }.disabled(selected.count < 2)
            }
            if comparing {
                comparison
            } else if matches.isEmpty {
                ContentUnavailableView("No matching metadata",systemImage:"magnifyingglass",description:Text("Try fewer terms or load more results in Discover."))
            } else {
                List(matches,id:\.id) { model in
                    HStack {
                        Toggle(isOn:Binding(get:{ selected.contains(model.id) },set:{ value in
                            if value { selected.append(model.id) } else { selected.removeAll { $0 == model.id } }
                        })) { Text("Select " + model.id) }.labelsHidden().toggleStyle(.checkbox)
                            .disabled(selected.count >= 3 && !selected.contains(model.id))
                        VStack(alignment:.leading,spacing:4) {
                            Text(model.id).font(.headline).lineLimit(1).truncationMode(.middle)
                            Text([model.summary,model.platform,model.flow].compactMap{$0}.joined(separator:" · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            if let downloads = model.downloads { Text("\(downloads.formatted()) downloads · 30 days").font(.caption) }
                        }
                        Spacer()
                        Button("View") { choose(model.id) }
                    }.padding(.vertical,5)
                }.listStyle(.inset)
            }
        }.padding(20).frame(width:700,height:520)
        .onAppear { matches = models; focused = true }
    }

    func search(_ text:String) {
        let query = DiscoveryQuery(text)
        matches = query.results(models,state:app.state)
        selected = query.comparison ? Array(matches.prefix(3).map(\.id)) : []
        comparing = selected.count >= 2
    }
    func choose(_ id:String) { dismiss(); open(id) }
    var comparison:some View {
        let choices = selected.compactMap { id in models.first { $0.id == id } }
        return ScrollView {
            Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:11) {
                GridRow {
                    Text("Model")
                    ForEach(choices,id:\.id) { model in
                        Button(model.id) { choose(model.id) }.buttonStyle(.link).font(.headline)
                            .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                    }
                }
                Divider()
                metric("Task",choices) { $0.task }
                metric("Input → Output",choices) { $0.flow }
                metric("Platform",choices) { $0.platform }
                metric("Parameters",choices) { $0.safetensors?.total?.formatted(.number.notation(.compactName)) }
                metric("License",choices) { $0.tags?.first(where:{ $0.hasPrefix("license:") }).map { String($0.dropFirst(8)) } }
                Divider()
                metric("Downloads · 30d",choices) { $0.downloads?.formatted() }
                metric("Likes",choices) { $0.likes?.formatted() }
                metric("Trend",choices) { $0.trendingScore?.formatted(.number.precision(.fractionLength(0...1))) }
                metric("My rating",choices) { self.app.state.ratings?[$0.id].map { "\($0) / 5" } }
            }.padding(12).background(.teal.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
        }
    }
    func metric(_ title:String,_ choices:[ModelProfile],_ value:@escaping (ModelProfile)->String?) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            ForEach(choices,id:\.id) { item in Text(value(item) ?? "—").monospacedDigit() }
        }
    }
}
