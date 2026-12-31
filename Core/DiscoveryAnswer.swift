import Foundation

struct DiscoveryAnswer {
    let text:String
    let rows:[ModelProfile]
    let total:Int
    let purpose:String
    let needsPurpose:Bool

    static func answer(_ request:String, models:[ModelProfile], state:LibraryState,
                       previous:String = "") -> Self {
        let raw = request.trimmingCharacters(in:.whitespacesAndNewlines)
        let question = DiscoveryQuery(raw)
        var scope = models
        var purpose = raw
        if question.comparison {
            if let separator = raw.range(of:" for ",options:.caseInsensitive) {
                let names = DiscoveryQuery(String(raw[..<separator.lowerBound]))
                if !names.groups.isEmpty { scope = names.results(models,state:state) }
                purpose = String(raw[separator.upperBound...])
            } else if !question.groups.isEmpty && question.groups.allSatisfy({ terms in
                models.contains { SearchIndex([$0.id]).matches(terms) }
            }) && question.groups.count > 1 {
                scope = question.results(models,state:state)
                purpose = ""
            }
        }
        var query = DiscoveryQuery(purpose)
        if query.groups.isEmpty && query.sort.isEmpty && query.ceiling == nil && !query.wantsSmall {
            if !previous.isEmpty && SearchIndex.tokens(raw).contains("this") {
                purpose = previous
                query = DiscoveryQuery(previous)
            } else {
                return Self(text:"What should I compare these models for? Try coding, describing images, or transcription. You can also ask for the most downloaded models under 8B parameters.",
                            rows:scope,total:scope.count,purpose:"",needsPurpose:true)
            }
        }
        let matches = query.results(scope,state:state)
        let terms = Set(query.groups.flatMap { $0 })
        let explicit = query.wantsSmall || !query.sort.isEmpty
        func evidence(_ model:ModelProfile) -> Int {
            guard !explicit else { return 0 }
            let tasks = ["automatic-speech-recognition":["transcribe","transcription","transcribes"],
                         "text-to-speech":["tts"],"text-to-image":["draw"],
                         "image-text-to-text":["vision","images","photos","pictures"],
                         "image-to-text":["vision","images","photos","pictures"],
                         "feature-extraction":["embeddings","embedding"],"summarization":["summarize","summarise"],
                         "translation":["translate"]]
            if let task = model.pipeline_tag, let aliases = tasks[task], !terms.isDisjoint(with:aliases) { return 2 }
            let tags = Set(SearchIndex.tokens((model.tags ?? []).joined(separator:" ")))
            if !tags.isDisjoint(with:terms) { return 1 }
            if !terms.isDisjoint(with:["code","coding","programming"]) && !tags.isDisjoint(with:["code","coding","programming","coder"]) { return 1 }
            return 0
        }
        let ranked = explicit ? matches : matches.map { ($0,evidence($0)) }.sorted { a,b in
            if a.1 != b.1 { return a.1 > b.1 }
            if a.0.downloads != b.0.downloads { return (a.0.downloads ?? -1) > (b.0.downloads ?? -1) }
            return (a.0.likes ?? -1) > (b.0.likes ?? -1)
        }.map { $0.0 }
        guard let first = ranked.first else {
            return Self(text:"I couldn’t find a match in the metadata for \(scope.count) models. Try a broader task or load another page in Discover.",rows:[],total:0,purpose:purpose,needsPurpose:false)
        }
        let civit = first.civitID != nil
        let order:String
        switch query.wantsSmall ? "size" : query.sort {
        case "size": order = "smallest reported parameter count first"
        case "likes": order = "most likes first"
        case "downloads": order = civit ? "most downloads first" : "most downloads in the past 30 days first"
        case "rating": order = "highest personal rating first"
        case "trend": order = "highest Hub trend score first"
        default: order = "task and tag matches first, then downloads and likes"
        }
        let top = Array(ranked.prefix(10))
        var lines = ["I found \(ranked.count) \(ranked.count == 1 ? "match" : "matches") among \(scope.count) models."]
        func reason(_ item:ModelProfile) -> String {
            var facts = [String]()
            if let flow = item.flow { facts.append("its listed workflow is \(flow)") }
            else if item.pipeline_tag != nil { facts.append("its published task is \(item.task.lowercased())") }
            if let platform = item.platform { facts.append("it lists \(platform)") }
            if let size = item.safetensors?.total, query.wantsSmall || query.ceiling != nil {
                facts.append("it has \(size.formatted(.number.notation(.compactName))) reported parameters")
            }
            switch query.sort {
            case "likes": if let n = item.likes { facts.append("it has \(n.formatted()) likes") }
            case "rating": if let n = state.ratings?[item.id] { facts.append("you rated it \(n)/5") }
            case "trend": if let n = item.trendingScore { facts.append("its trend score is \(n.formatted())") }
            default: if let n = item.downloads { facts.append("it had \(n.formatted()) downloads" + (civit ? "" : " in 30 days")) }
            }
            return facts.isEmpty ? "its name or tags match your search" : facts.formatted(.list(type:.and))
        }
        lines.append("I’d start with \(first.id) because \(reason(first)).")
        if top.count > 1 { lines.append("Also consider \(top[1].id) because \(reason(top[1])).") }
        lines.append("I ranked matches with \(order). Performance hasn’t been tested.")
        return Self(text:lines.joined(separator:"\n"),rows:top,total:ranked.count,purpose:purpose,needsPurpose:false)
    }
}
