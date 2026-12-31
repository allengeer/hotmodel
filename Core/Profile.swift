import Foundation

typealias ModelProfile = HotFeed.Candidate

struct SearchIndex {
    private let words: String
    private let joined: String

    static func tokens(_ value:String) -> [String] {
        value.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .components(separatedBy:CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    init(_ fields:[String]) {
        let normalized = fields.map { Self.tokens($0) }
        words = normalized.flatMap { $0 }.joined(separator:" ")
        joined = normalized.map { $0.joined() }.joined(separator:" ")
    }
    func matches(_ terms:[String]) -> Bool {
        terms.allSatisfy { words.contains($0) || joined.contains($0) }
    }
}

extension ModelProfile {
    static let fields = ["trendingScore","likes","downloads","pipeline_tag","library_name","tags","safetensors"]
    static var expansion: [URLQueryItem] { fields.map { .init(name:"expand[]",value:$0) } }
    var summaryOnly: Self {
        var copy = self
        copy.evalResults = nil
        return copy
    }
    var task: String {
        if let civitSummary { return civitSummary }
        switch pipeline_tag {
        case "image-text-to-text": return "Visual language model"
        case "text-generation": return "Text generation"
        case "automatic-speech-recognition": return "Speech recognition"
        default: return pipeline_tag?.replacingOccurrences(of:"-",with:" ").capitalized ?? "Task unspecified"
        }
    }
    var flow: String? {
        switch pipeline_tag {
        case "text-generation","text2text-generation","translation","summarization": return "Text → Text"
        case "image-text-to-text": return "Image + text → Text"
        case "image-to-text": return "Image → Text"
        case "text-to-image": return "Text → Image"
        case "image-to-image": return "Image → Image"
        case "text-to-video": return "Text → Video"
        case "automatic-speech-recognition": return "Audio → Text"
        case "text-to-speech","text-to-audio": return "Text → Audio"
        case "feature-extraction","sentence-similarity": return pipeline_tag == "feature-extraction" ? "Text → Embeddings" : "Text pair → Similarity"
        case "text-classification": return "Text → Labels"
        case "image-classification": return "Image → Labels"
        case "audio-classification": return "Audio → Labels"
        default: return nil
        }
    }
    var platform: String? {
        if library_name == "mlx" || tags?.contains("mlx") == true { return "MLX · Apple silicon" }
        if tags?.contains("gguf") == true { return "GGUF · llama.cpp" }
        return library_name?.replacingOccurrences(of:"-",with:" ").capitalized
    }
    var summary: String {
        var parts = [task]
        if let total = safetensors?.total, total > 0 {
            parts.append(total.formatted(.number.notation(.compactName)) + " parameters")
        }
        if let base = tags?.first(where:{ $0.hasPrefix("base_model:") })?.split(separator:":").last {
            parts.append("Based on " + base)
        }
        if let license = tags?.first(where:{ $0.hasPrefix("license:") }) {
            parts.append(String(license.dropFirst(8)))
        }
        return parts.joined(separator:" · ")
    }
    var searchFields: [String] {
        [id,pipeline_tag ?? "",summary,flow ?? "",platform ?? "",library_name ?? ""] + (tags ?? [])
    }
    static func load(_ repo:String) async throws -> Self {
        let url = try Catalog.api(repo).appending(queryItems:expansion)
        let (model,_) = try await Catalog.fetch(Self.self,url:url,token:Credentials.read())
        guard model.id.lowercased() == repo.lowercased() else { throw HubError.invalid }
        return model
    }
}

extension LibraryState {
    func rating(_ key:String) -> Int { ratings?[key] ?? 0 }
    mutating func rate(_ key:String, stars:Int) {
        guard (0...5).contains(stars) else { return }
        if ratings == nil { ratings = [:] }
        ratings?[key] = stars == 0 ? nil : stars
    }
}

enum CardExcerpt {
    static func extract(_ markdown:String) -> String? {
        let lines = markdown.components(separatedBy:.newlines)
        var header = lines.first?.trimmingCharacters(in:.whitespaces) == "---"
        var code = false
        for raw in lines.dropFirst(header ? 1 : 0) {
            let line = raw.trimmingCharacters(in:.whitespaces)
            if header { if line == "---" { header = false }; continue }
            if line.hasPrefix("```") { code.toggle(); continue }
            guard !code, line.count >= 45, !line.contains("<"), !line.contains("!["),
                  line.first?.isLetter == true || line.hasPrefix("**") else { continue }
            let plain = line.replacingOccurrences(of:#"\[([^\]]+)\]\([^)]+\)"#,with:"$1",options:.regularExpression)
                .replacingOccurrences(of:"**",with:"").replacingOccurrences(of:"`",with:"")
            return String(plain.prefix(320)) + (plain.count > 320 ? "…" : "")
        }
        return nil
    }
    static func load(_ repo:String) async throws -> String? {
        _ = try Catalog.api(repo)
        let url = URL(string:"https://huggingface.co")!.appending(path:repo).appending(path:"raw/main/README.md")
        var request = URLRequest(url:url,timeoutInterval:12)
        request.setValue("bytes=0-32767",forHTTPHeaderField:"Range")
        if let token = Credentials.read(), !token.isEmpty { request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization") }
        let (bytes,response) = try await URLSession.shared.bytes(for:request)
        guard let http = response as? HTTPURLResponse, [200,206].contains(http.statusCode) else { return nil }
        var buffer = Data()
        for try await byte in bytes.prefix(32768) { buffer.append(byte) }
        return extract(String(decoding:buffer,as:UTF8.self))
    }
}
