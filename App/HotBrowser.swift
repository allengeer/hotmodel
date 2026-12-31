import SwiftUI

enum HotCategory:String,CaseIterable {
    case text = "Text", images = "Images", video = "Video", suggestions = "For your models"
    var route:String {
        switch self {
        case .text: return "today"
        case .images: return "images"
        case .video: return "video"
        case .suggestions: return "loras"
        }
    }
}

struct HotBrowser:View {
    @EnvironmentObject var app:Coordinator
    var body:some View {
        VStack(spacing:0) {
            Picker("Hot category",selection:$app.hotCategory) {
                ForEach(HotCategory.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).padding(.horizontal,16).padding(.top,10)
            if app.hotCategory == .text { Discover(hot:true) }
            else { HotMedia(category:app.hotCategory).id(app.hotCategory) }
        }
    }
}

extension Civitai {
    static func weekly(_ category:HotCategory,base:String,token:String?) async throws -> [Item] {
        let lora = category == .suggestions
        var params = [URLQueryItem(name:"limit",value:"35"),.init(name:"period",value:"Week"),
                      .init(name:"sort",value:"Most Downloaded"),
                      .init(name:"browsingLevel",value:String(browsingLevel))]
        if category != .video { params.append(.init(name:"types",value:lora ? "LORA" : "Checkpoint")) }
        if lora { params.append(.init(name:"baseModels",value:base)) }
        if category == .video { params.append(.init(name:"tag",value:"video")) }
        let url = URL(string:"https://civitai.com/api/v1/models")!.appending(queryItems:params)
        let page = try await search("",type:"",page:url.absoluteString,token:token)
        return page.items.filter { item in
            guard item.visible else { return false }
            return item.modelVersions.contains { version in
                if lora { return version.baseModel == base && item.type.uppercased() == "LORA" }
                let kind = category == .video ? "video" : "image"
                return version.images?.contains { $0.type == kind && $0.thumbnail != nil } == true
            }
        }
    }
}

private struct HotMedia:View {
    @EnvironmentObject var app:Coordinator
    let category:HotCategory
    @State private var selected = ""
    @State private var refresh = UUID()
    @State private var results = [Civitai.Item]()
    @State private var busy = false
    @State private var error = ""
    @State private var active:Int?
    private var suggestions:Bool { category == .suggestions }

    var bases:[String:String] {
        var names = [String:String]()
        for item in app.external {
            if let base = item.lora?.base_model { names[base] = base }
        }
        for model in app.state.models where !model.archived {
            if let base = model.release.civit?.base, !base.isEmpty {
                if model.release.format == "LoRA" { names[base] = names[base] ?? base }
                else { names[base] = model.release.displayName }
            }
        }
        return names
    }

    var body:some View {
        let names = bases
        let options = names.keys.sorted()
        let base = options.contains(selected) ? selected : options.first ?? ""
        let missing = suggestions && base.isEmpty
        let local = Set(app.external.compactMap { $0.lora?.model_id })
            .union(app.state.models.compactMap { $0.release.civit?.modelID })
            .union(app.state.jobs.compactMap { $0.release.civit?.modelID })
        let rows = suggestions ? results.filter { !local.contains($0.id) } : results
        VStack(alignment:.leading,spacing:10) {
            HStack {
                if suggestions && !missing {
                    Picker("Base",selection:Binding(get:{ base },set:{ selected = $0 })) {
                        ForEach(options,id:\.self) { Text($0) }
                    }.frame(maxWidth:280)
                } else {
                    Label("Hot this week",systemImage:"flame.fill").font(.headline)
                }
                Spacer()
                Button("Refresh",systemImage:"arrow.clockwise") { refresh = UUID() }.disabled(busy || missing)
            }
            if suggestions && !missing {
                Text("Hot LoRAs to go with your \(names[base] ?? base) model")
                    .font(.headline).foregroundStyle(.black).padding(8).background(.yellow,in:RoundedRectangle(cornerRadius:8))
            }
            Text("Most downloaded on Civitai this week · Video previews are stills · Samples may include mature content")
                .font(.caption).foregroundStyle(.secondary)
            if missing {
                ContentUnavailableView("No known model bases",systemImage:"square.stack",description:Text("Add a Civitai checkpoint or a LoRA with a known base to get suggestions."))
            } else if busy {
                ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if rows.isEmpty {
                ContentUnavailableView(error.isEmpty ? "No new matches this week" : error,systemImage:"photo.stack")
            } else {
                ScrollView {
                    LazyVStack(spacing:10) {
                        ForEach(rows) { item in
                            CivitRow(item:item,expanded:active == item.id,requiredBase:suggestions ? base : nil,
                                     media:suggestions ? nil : (category == .video ? "video" : "image")) {
                                active = active == item.id ? nil : item.id
                            }.modelFrame(highlight:active == item.id)
                        }
                    }.padding(3)
                }
            }
        }.padding().buttonStyle(BrandButton()).tint(.teal)
        .task(id:base + refresh.uuidString) {
            results = []; active = nil; error = ""
            guard !missing else { return }
            busy = true
            do {
                let items = try await Civitai.weekly(category,base:base,token:Credentials.read(civit:true))
                guard !Task.isCancelled else { return }
                results = items
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}
