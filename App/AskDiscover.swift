import SwiftUI

struct AskDiscover:View {
    @EnvironmentObject var app:Coordinator
    @Environment(\.dismiss) private var dismiss
    let models:[ModelProfile]
    let open:(String) -> Void
    @State private var prompt = ""
    @State private var response:DiscoveryAnswer?
    @State private var selected = Set<String>()
    @State private var comparison = false
    @State private var context:[ModelProfile]?
    @State private var previous = ""
    @FocusState private var focused:Bool

    private var rows:[ModelProfile] { response?.rows ?? context ?? models }
    private var scope:[ModelProfile] { context ?? models }
    private var ranked:Bool { response?.needsPurpose == false }

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("Ask Discover",systemImage:"text.magnifyingglass").font(.title2.bold())
                Spacer()
                Text("\(scope.count) of \(models.count) loaded models in context").foregroundStyle(.secondary)
                Button("Reset") { reset() }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                TextField(comparison ? "Compare for what?" : "Which models are best for describing images?",text:$prompt)
                    .focused($focused).onSubmit { ask(prompt) }.textFieldStyle(.roundedBorder)
                Button(comparison ? "Rank top 10" : "Ask") { ask(prompt) }.buttonStyle(.borderedProminent)
            }.controlSize(.large)
            HStack {
                ForEach(models.first?.civitID == nil ? ["Describe images","Coding on Apple silicon","Transcribe audio","Most popular under 8B"] : ["Style LoRAs","Video LoRAs","Most downloaded","Most liked"],id:\.self) { suggestion in
                    Button(suggestion) { prompt = suggestion; ask(suggestion) }
                }
            }.controlSize(.small)
            if let response {
                ScrollView {
                    Text(response.text).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:.infinity,alignment:.leading).lineSpacing(3)
                }.frame(height:response.needsPurpose || rows.isEmpty ? 54 : 124)
                    .padding(10).background(.teal.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
            } else {
                Text("Ask about any loaded model or compare them for a specific task. Questions stay on this Mac.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text(ranked ? "Showing \(rows.count) of \(response?.total ?? 0) matches" : "Models in context").font(.headline)
                Spacer()
                if !selected.isEmpty { Button("Clear selection") { selected.removeAll() } }
                Button(selected.isEmpty ? "Compare all…" : "Compare \(selected.count)…") {
                    context = selected.isEmpty ? nil : models.filter { selected.contains($0.id) }
                    selected.removeAll()
                    prompt = ""
                    ask("Compare models")
                }.disabled(selected.count == 1)
            }
            List(Array(rows.enumerated()),id:\.element.id) { offset,model in
                HStack(spacing:10) {
                    Toggle(isOn:Binding(get:{ selected.contains(model.id) },set:{ value in
                        if value { selected.insert(model.id) } else { selected.remove(model.id) }
                    })) { Text("Select " + model.id) }.labelsHidden().toggleStyle(.checkbox)
                    if ranked { Text("#\(offset+1)").monospacedDigit().foregroundStyle(.teal).frame(width:28) }
                    VStack(alignment:.leading,spacing:4) {
                        Text(model.id).font(.headline).lineLimit(1).truncationMode(.middle)
                        Text([model.summary,model.platform,model.flow].compactMap{$0}.joined(separator:" · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        Text(metrics(model)).font(.caption).monospacedDigit()
                    }
                    Spacer()
                    Button("View") { dismiss(); open(model.id) }
                }.padding(.vertical,5)
            }.listStyle(.inset)
        }.padding(20).frame(width:730,height:560)
        .onAppear { focused = true }
    }

    func metrics(_ model:ModelProfile) -> String {
        var values = [String]()
        if let n = model.downloads { values.append("\(n.formatted()) downloads" + (model.civitID == nil ? " · 30 days" : "")) }
        if let n = model.likes { values.append("\(n.formatted()) likes") }
        if let n = model.trendingScore { values.append("Trend \(n.formatted(.number.precision(.fractionLength(0...1))))") }
        if let n = app.state.ratings?[model.id] { values.append("My rating \(n)/5") }
        return values.joined(separator:"   ")
    }

    func reset() {
        prompt = ""; previous = ""; context = nil; response = nil
        selected.removeAll(); comparison = false; focused = true
    }

    func ask(_ request:String) {
        let result = DiscoveryAnswer.answer(request,models:scope,state:app.state,previous:previous)
        response = result
        selected.removeAll()
        if result.needsPurpose {
            comparison = true
            context = result.rows
            prompt = ""
        } else {
            previous = result.purpose
        }
        focused = true
    }
}
