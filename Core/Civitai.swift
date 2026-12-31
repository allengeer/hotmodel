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
        let modelVersions:[Version]
        var key:String { "\(name) · Civitai #\(id)" }
        var category:String {
            let values = (tags ?? []).map { $0.lowercased() }
            return ["character","style","clothing","pose","concept","background","vehicle","animal","motion"].first { values.contains($0) }?.capitalized ?? "Other"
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
                guard nsfwLevel == 1, type == "image" || type == "video",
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

    static func search(_ text:String,type:String,page:String?,token:String?) async throws -> Page {
        let endpoint = URL(string:"https://civitai.com/api/v1/models")!
        var url = endpoint.appending(queryItems:[.init(name:"limit",value:"15"),.init(name:"nsfw",value:"false")])
        if !text.isEmpty { url.append(queryItems:[.init(name:"query",value:text)]) }
        if !type.isEmpty { url.append(queryItems:[.init(name:"types",value:type)]) }
        if let page {
            guard let next = URL(string:page),next.scheme == "https",next.host == endpoint.host,
                  next.path == endpoint.path,next.user == nil,next.password == nil,next.port == nil else { throw URLError(.badURL) }
            url = next
        }
        var request = URLRequest(url:url,timeoutInterval:30)
        if let token,!token.isEmpty { request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization") }
        let (data,response) = try await URLSession.shared.data(for:request)
        guard let http = response as? HTTPURLResponse,http.statusCode == 200 else {
            throw TransferError("Civitai search failed. Check connectivity and your Civitai API key.")
        }
        return try JSONDecoder().decode(Page.self,from:data)
    }
}
