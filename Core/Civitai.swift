import Foundation

struct CivitFile: Codable, Hashable, Sendable {
    let modelID:Int
    let versionID:Int
    let digest:String
    let filename:String
    let base:String
    let category:String
    var card:URL { URL(string:"https://civitai.com/models/\(modelID)?modelVersionId=\(versionID)")! }
    func artifact(bytes:Int64) throws -> Artifact {
        try Storage.validate(filename)
        guard versionID > 0, bytes > 0, filename.lowercased().hasSuffix(".safetensors"),
              Catalog.isHex(digest,64) else { throw TransferError("Missing trusted Civitai file metadata.") }
        return Artifact(path:filename,url:URL(string:"https://civitai.com/api/download/models/\(versionID)")!,size:bytes,sha256:digest)
    }
}

struct LoRAStack: Codable, Equatable, Identifiable {
    var id = UUID()
    var name:String
    var category:String
    var members = [Release]()
    var base:String? { members.first?.civit?.base }
    mutating func add(_ release:Release) throws {
        guard let file = release.civit, release.format == "LoRA", !file.base.isEmpty else {
            throw TransferError("Choose a LoRA with a known base model.")
        }
        guard base == nil || base == file.base else { throw TransferError("Choose a stack for \(file.base).") }
        guard !members.contains(where:{ $0.civit?.modelID == file.modelID }) else {
            throw TransferError("This LoRA is already in the stack.")
        }
        members.append(release)
    }
}

extension LibraryState {
    func containsCivit(_ release:Release) -> Bool {
        guard let digest = release.civit?.digest else { return false }
        return models.contains { $0.release.civit?.digest == digest } || jobs.contains { $0.release.civit?.digest == digest }
    }
    mutating func queueCivit(_ releases:[Release], available:Int64) throws {
        var free = available - 64*1024*1024
        for job in jobs { free -= min(max(0,free),job.release.bytes) }
        var pending = [Job]()
        var hashes = Set<String>()
        for release in releases {
            guard let file = release.civit, !containsCivit(release), hashes.insert(file.digest).inserted else { continue }
            _ = try file.artifact(bytes:release.bytes)
            guard free >= release.bytes else { throw TransferError("Not enough free space for this download and the current queue.") }
            free -= release.bytes
            pending.append(Job(release:release,replace:nil))
        }
        guard !pending.isEmpty else { throw TransferError("All files are already installed, archived or queued.") }
        jobs += pending
    }
}

enum Civitai {
    static let browsingLevel = 31
    static let types = ["Checkpoint","TextualInversion","Hypernetwork","AestheticGradient","LORA","LoCon","DoRA","Controlnet","Upscaler","MotionModule","VAE","TextEncoder","UNet","CLIPVision","Poses","Wildcards","Workflows","ComfyWorkflows","Detection","VisionLanguage","CLIP","LLM","Other"]
    static func allows(_ level:Int?) -> Bool {
        guard let level, level > 0 else { return false }
        return level & browsingLevel == level
    }

    static func checkAccount(_ data:Data,status:Int) throws {
        struct Account:Decodable { let id:Int; let status:String? }
        if status == 401 || status == 403 { throw TransferError("Civitai rejected this API key.") }
        guard status == 200, let user = try? JSONDecoder().decode(Account.self,from:data),
              user.id > 0, user.status != "banned" else {
            throw TransferError("Couldn’t verify Civitai account access. Try again later.")
        }
    }

    static func validateKey(_ token:String) async throws {
        guard !token.isEmpty, !token.contains(where:{ $0.isWhitespace }) else {
            throw TransferError("Enter a Civitai API key without spaces.")
        }
        var request = URLRequest(url:URL(string:"https://civitai.com/api/v1/me")!,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:15)
        request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        let session = URLSession(configuration:.ephemeral)
        defer { session.invalidateAndCancel() }
        let (data,response) = try await session.data(for:request)
        guard response.url == request.url, let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        try checkAccount(data,status:http.statusCode)
    }

    struct Page:Decodable {
        struct Metadata:Decodable { let nextPage:String? }
        let items:[Item]
        let metadata:Metadata?
    }
    struct Item:Decodable,Identifiable {
        struct Stats:Decodable { let downloadCount:Int?; let thumbsUpCount:Int? }
        struct Creator:Decodable { let username:String? }
        let id:Int
        let type:String
        let name:String
        let tags:[String]?
        let stats:Stats?
        let creator:Creator?
        let nsfw:Bool?
        let nsfwLevel:Int?
        var visible:Bool { nsfwLevel.map { ($0 & Civitai.browsingLevel) != 0 } ?? (nsfw == false) }
        let modelVersions:[Version]
        var key:String { "\(name) · Civitai #\(id)" }
        var category:String {
            let values = (tags ?? []).map { $0.lowercased() }
            return ["character","style","clothing","pose","concept","background","vehicle","animal","motion"].first { values.contains($0) }?.capitalized ?? "Other"
        }
        var browseIndex:SearchIndex {
            let words = modelVersions.flatMap { [$0.name] + ($0.trainedWords ?? []) }
            return SearchIndex(profile.searchFields + words)
        }
        var profile:ModelProfile {
            let bases = Set(modelVersions.compactMap(\.baseModel)).sorted()
            let video = bases.contains { $0.lowercased().contains("video") } ||
                modelVersions.first?.images?.contains(where:{ $0.type == "video" }) == true
            var model = ModelProfile(likes:stats?.thumbsUpCount,downloads:stats?.downloadCount,pipeline_tag:nil,
                library_name:nil,safetensors:nil,id:key,trendingScore:nil,createdAt:nil,
                tags:(tags ?? []) + bases + [type,category,creator?.username ?? "",video ? "video" : "image"])
            model.civitID = id
            model.civitSummary = ([type,category] + bases).joined(separator:" · ")
            return model
        }
    }
    struct Version:Decodable,Identifiable {
        struct File:Decodable {
            struct Hashes:Decodable { let SHA256:String? }
            let name:String
            let sizeKB:Double?
            let type:String
            let primary:Bool?
            let hashes:Hashes?
            let virusScanResult:String?
            let pickleScanResult:String?
        }
        struct Sample:Decodable {
            let type:String?
            let url:String?
            let nsfwLevel:Int?
            var thumbnail:URL? {
                guard Civitai.allows(nsfwLevel), type == "image" || type == "video",
                      let url, let source = URL(string:url), source.scheme == "https",
                      source.host == "image.civitai.com",source.pathComponents.count == 5 else { return nil }
                let parts = source.pathComponents
                let options = type == "video" ? "width=320,transcode=true,anim=false" : "width=320"
                return URL(string:"https://image.civitai.com")!.appending(path:parts[1]).appending(path:parts[2])
                    .appending(path:options).appending(path:source.deletingPathExtension().lastPathComponent + ".jpeg")
            }
        }
        let id:Int
        let name:String
        let baseModel:String?
        let images:[Sample]?
        let files:[File]?
        let trainedWords:[String]?
        func release(_ item:Item) -> Release? {
            guard let file = files?.first(where:{ $0.primary == true && $0.type == "Model" }),
                  file.virusScanResult == "Success",file.pickleScanResult == "Success",
                  let hash = file.hashes?.SHA256,let kb = file.sizeKB,kb > 0,kb < 1e10 else { return nil }
            let bytes = Int64((kb*1024).rounded())
            let ref = CivitFile(modelID:item.id,versionID:id,digest:hash.lowercased(),filename:file.name,
                                base:baseModel ?? "",category:item.category)
            guard (try? ref.artifact(bytes:bytes)) != nil else { return nil }
            return Release(repo:item.key,revision:String(id),variant:name,format:item.type.uppercased() == "LORA" ? "LoRA" : item.type,bytes:bytes,civit:ref)
        }
    }

    static func searchURL(_ text:String,type:String,page:String?) throws -> URL {
        let endpoint = URL(string:"https://civitai.com/api/v1/models")!
        var url = endpoint.appending(queryItems:[.init(name:"limit",value:"15"),.init(name:"nsfw",value:"true"),.init(name:"browsinglevel",value:String(browsingLevel))])
        if !text.isEmpty { url.append(queryItems:[.init(name:"query",value:text)]) }
        if !type.isEmpty { url.append(queryItems:[.init(name:"types",value:type)]) }
        if let page {
            guard let next = URL(string:page),next.scheme == "https",next.host == endpoint.host,
                  next.path == endpoint.path,next.user == nil,next.password == nil,next.port == nil else { throw URLError(.badURL) }
            guard var components = URLComponents(url:next,resolvingAgainstBaseURL:false) else { throw URLError(.badURL) }
            let rest = (components.queryItems ?? []).filter { $0.name.lowercased() != "browsinglevel" }
            components.queryItems = rest + [.init(name:"browsinglevel",value:String(browsingLevel))]
            guard let pageURL = components.url else { throw URLError(.badURL) }
            url = pageURL
        }
        return url
    }

    static func search(_ text:String,type:String,page:String?,token:String?) async throws -> Page {
        let url = try searchURL(text,type:type,page:page)
        var request = URLRequest(url:url,timeoutInterval:30)
        if let token,!token.isEmpty { request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization") }
        let (data,response) = try await URLSession.shared.data(for:request)
        guard let http = response as? HTTPURLResponse,http.statusCode == 200 else {
            throw TransferError("Civitai search failed. Check connectivity and your Civitai API key.")
        }
        return try JSONDecoder().decode(Page.self,from:data)
    }
}

extension Release {
    var displayName:String {
        guard let civit else { return repo }
        let suffix = " · Civitai #\(civit.modelID)"
        return repo.hasSuffix(suffix) ? String(repo.dropLast(suffix.count)) : repo
    }
}

extension LocalItem {
    var displayName:String {
        guard format == "LoRA", name.lowercased().hasSuffix(".safetensors") else { return name }
        if let lora { return lora.name }
        let stem = String(name.dropLast(".safetensors".count))
        return CivitReference(stem)?.title ?? stem
    }
}

struct StackQuery {
    var search = ""
    var base = ""
    var category = ""
    var order = "Name"
    var reverse = false

    func apply(_ stacks:[LoRAStack]) -> [LoRAStack] {
        let terms = SearchIndex.tokens(search)
        return stacks.filter { stack in
            guard base.isEmpty || stack.base == base, category.isEmpty || stack.category == category else { return false }
            let fields = stack.members.flatMap { [$0.repo,$0.variant,$0.civit?.filename ?? "",$0.civit?.category ?? ""] }
            return SearchIndex([stack.name,stack.category,stack.base ?? ""] + fields).matches(terms)
        }.sorted { a,b in
            let left = reverse ? b : a
            let right = reverse ? a : b
            switch order {
            case "Size" where left.totalBytes != right.totalBytes: return left.totalBytes > right.totalBytes
            case "Members" where left.members.count != right.members.count: return left.members.count > right.members.count
            default: return left.name.localizedStandardCompare(right.name) == .orderedAscending
            }
        }
    }
}

extension LoRAStack {
    var totalBytes:Int64 { members.reduce(0) { $0 + $1.bytes } }
}

struct CivitReference:Equatable,Sendable {
    let model:Int
    let version:Int
    let title:String

    init?(_ filename:String) {
        let fields = filename.split(separator:"-",maxSplits:2,omittingEmptySubsequences:false)
        guard fields.count == 3, let model = Int(fields[0]), let version = Int(fields[1]),
              model > 0, version > 0, !fields[2].isEmpty else { return nil }
        self.model = model
        self.version = version
        title = String(fields[2])
    }
}
