import Foundation

/// Local, deterministic matching against published metadata. No inference or network calls.
struct DiscoveryQuery {
    let comparison: Bool
    let groups: [[String]]
    let sort: String
    let ceiling: Int64?
    let wantsSmall: Bool

    init(_ request:String) {
        var text = " " + SearchIndex.tokens(request).joined(separator:" ") + " "
        text = text.replacingOccurrences(of:" what s ",with:" what ").replacingOccurrences(of:" i m ",with:" i ")
        comparison = [" compare "," comparison "," versus "," vs "," difference "," differences "].contains { text.contains($0) }
        sort = text.contains(" liked ") || text.contains(" likes ") ? "likes" :
            text.contains(" popular ") || text.contains(" downloads ") || text.contains(" downloaded ") ? "downloads" :
            text.contains(" trending ") ? "trend" : text.contains(" rated ") || text.contains(" rating ") ? "rating" : ""
        wantsSmall = [" small "," smallest "," compact "," lightweight "].contains { text.contains($0) }
        var limit:Int64?
        if let match = text.firstMatch(of:#/ (?:under|below|less than|fewer than) ([0-9]{1,4}) ?(?:b|billion)(?: parameters)? /#),
           let count = Int64(match.1) {
            limit = count * 1_000_000_000
            text.replaceSubrange(match.range,with:" ")
        }
        ceiling = limit
        for (phrase,token) in [
            ("analyze images","vision"),("analyse images","vision"),("image analysis","vision"),
            ("transcribing speech","transcribe"),("audio to text","transcribe"),
            ("summarizing documents","summarize"),("summarize documents","summarize"),
            ("generating code","coding"),("coding tasks","coding"),("writing software","coding"),
            ("loras","lora"),("videos","video"),("styles","style"),("video generation","video"),
            ("top 10",""),("top ten",""),("ranked by",""),("rank",""),
            ("writing code","coding"),("code generation","coding"),("software development","coding"),
            ("transcribing audio","transcribe"),("audio transcription","transcribe"),
            ("speech recognition","transcribe"),("generating images","draw"),("image generation","draw"),
            ("describing images","vision"),("image understanding","vision"),
            ("apple silicon","mlx"),("my mac","mlx"),("macos","mlx"),
            ("transcribe audio","transcribe"),("speech to text","transcribe"),
            ("text to speech","tts"),("read aloud","tts"),
            ("text to image","draw"),("generate images","draw"),("create images","draw"),
            ("describe images","vision"),("understand images","vision"),("image captioning","vision"),
            ("answer questions about images","vision"),("semantic search","embeddings"),
            ("write code","coding"),("generate code","coding"),("coding assistant","coding"),
            ("most popular","popular"),("side by side","compare"),("in the list",""),("on discover","")
        ] { text = text.replacingOccurrences(of:" " + phrase + " ",with:" " + token + " ") }
        let stop = Set("a an the this these those it its of for from to with as at by me i my we you your on in is are be have has that which what would could should can will do does perform find suggest recommend show give want need looking models model llm llms support supports supported supporting run runs running using use uses handle work works well good best please help compatible between compare comparison difference differences most top popular downloaded downloads liked likes trending rating rated highest small smallest compact lightweight and all list discover how many more their them about task".split(separator:" ").map(String.init))
        if comparison { text = text.replacingOccurrences(of:" and ",with:" or ") }
        for separator in ["vs","versus"] { text = text.replacingOccurrences(of:" " + separator + " ",with:" or ") }
        groups = text.components(separatedBy:" or ").map { part in
            part.split(separator:" ").map(String.init).filter { !stop.contains($0) }
        }.filter { !$0.isEmpty }
    }

    func results(_ models:[ModelProfile], state:LibraryState) -> [ModelProfile] {
        func matches(_ model:ModelProfile,_ terms:[String]) -> Bool {
            let index = SearchIndex(model.searchFields)
            let task = model.pipeline_tag ?? ""
            return terms.allSatisfy { term in
                switch term {
                case "vision","images","photos","pictures": return task.contains("image") && task != "text-to-image" || index.matches(["vision"])
                case "transcribe","transcribes","transcription": return task == "automatic-speech-recognition"
                case "tts": return task == "text-to-speech"
                case "draw": return task == "text-to-image" || (model.civitID != nil && model.tags?.contains("image") == true)
                case "coding","code","programming":
                    return SearchIndex.tokens(([model.id] + (model.tags ?? [])).joined(separator:" ")).contains {
                        $0.hasPrefix("code") || ["coding","programming"].contains($0)
                    }
                case "embeddings","embedding": return task == "feature-extraction" || index.matches(["embed"])
                case "summarize","summarise","summarizes": return index.matches(["summar"])
                case "translate","translates": return index.matches(["translat"])
                case "chat","chatbot": return index.matches(["chat"]) || index.matches(["conversational"])
                default: return index.matches([term])
                }
            }
        }
        func score(_ model:ModelProfile) -> Double {
            if wantsSmall { return -Double(model.safetensors?.total ?? .max) }
            switch sort {
            case "likes": return Double(model.likes ?? -1)
            case "downloads": return Double(model.downloads ?? -1)
            case "trend": return model.trendingScore ?? -1
            case "rating": return Double(state.rating(model.id))
            default: return 0
            }
        }
        var seen = Set<String>()
        var buckets = (groups.isEmpty ? [[]] : groups).map { terms in
            models.filter { model in
                if let ceiling, (model.safetensors?.total ?? .max) >= ceiling { return false }
                return matches(model,terms) && seen.insert(model.id).inserted
            }.sorted { score($0) > score($1) }
        }
        // Keep one result from each named family at the front for comparisons.
        var first = [ModelProfile]()
        for i in buckets.indices where !buckets[i].isEmpty { first.append(buckets[i].removeFirst()) }
        return first + buckets.flatMap { $0 }
    }
}
