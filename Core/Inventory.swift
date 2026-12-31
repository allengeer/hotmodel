import Foundation
import CoreServices

enum Inventory {
    private struct Ollama: Decodable {
        struct Entry: Decodable { let name: String; let size: Int64? }
        let models: [Entry]
    }
    private struct Studio: Decodable {
        struct Entry: Decodable {
            let id: String
            let state: String?
        }
        let data: [Entry]
    }

    private static func local<T: Decodable>(_ type: T.Type, _ endpoint: String) async -> T? {
        guard let url = URL(string: endpoint) else { return nil }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func scan(root: URL?) async -> [LocalItem] {
        async let tags = local(Ollama.self, "http://127.0.0.1:11434/api/tags")
        async let running = local(Ollama.self, "http://127.0.0.1:11434/api/ps")
        async let studio = local(Studio.self, "http://127.0.0.1:1234/api/v0/models")
        let home = FileManager.default.homeDirectoryForCurrentUser
        var items = Set<String>()
        var result: [LocalItem] = []
        for directory in [".lmstudio/models", ".cache/lm-studio/models"] {
            for file in files(at: home.appending(path: directory), provider: "LM Studio") {
                if items.insert(file.path).inserted { result.append(file) }
            }
        }
        if let root {
            let catalog = LocalLoRA.catalog(root)
            for var file in files(at: root, provider: "Local") {
                if file.format == "LoRA" { file.lora = catalog[file.path] }
                if items.insert(file.path).inserted { result.append(file) }
            }
        }
        let active = Set(await running?.models.map(\.name) ?? [])
        for entry in await tags?.models ?? [] {
            result.append(LocalItem(name: entry.name, path: "ollama://" + entry.name, provider: "Ollama",
                                    lastUsed: active.contains(entry.name) ? Date() : nil,bytes:entry.size))
        }
        for entry in await studio?.data ?? [] {
            result.append(LocalItem(name: entry.id, path: "lmstudio://" + entry.id, provider: "LM Studio",
                                    lastUsed: entry.state == "loaded" ? Date() : nil))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func files(at root: URL, provider: String) -> [LocalItem] {
        let root = root.resolvingSymlinksInPath().standardizedFileURL
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentAccessDateKey, .contentModificationDateKey, .fileSizeKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var indexed = [String: LocalItem]()
        var representatives = [String:String]()
        let fm = FileManager.default
        for case let file as URL in walker {
            if Task.isCancelled { break }
            let ext = file.pathExtension.lowercased()
            guard ext == "gguf" || ext == "safetensors",
                  let info = try? file.resourceValues(forKeys: Set(keys)),
                  info.isRegularFile == true, info.isSymbolicLink != true else { continue }
            let directory = file.deletingLastPathComponent()
            let name = file.lastPathComponent
            let suffix = name.range(of: #"[-_]\d+[-_]of[-_]\d+\.(gguf|safetensors)$"#, options:[.regularExpression,.caseInsensitive])
            let stem = suffix.map { String(name[..<$0.lowerBound]) } ?? file.deletingPathExtension().lastPathComponent
            let bundle = ext == "safetensors" && stem.lowercased() == "model" &&
                ["config.json","model.safetensors.index.json"].contains { fm.fileExists(atPath:directory.appending(path:$0).path) }
            // Only child components belong to a pipeline. Its root can also hold
            // standalone checkpoints, including one named model.safetensors.
            let parent = directory.deletingLastPathComponent()
            let atManifest = fm.fileExists(atPath:directory.appending(path:"model_index.json").path)
            let inComponent = walker.level > 1 && !atManifest &&
                fm.fileExists(atPath:parent.appending(path:"model_index.json").path)
            let pipeline = inComponent ? parent : nil
            let standalone = suffix == nil && (atManifest ||
                fm.fileExists(atPath:directory.appending(path:"model.safetensors.index.json").path))
            let group = pipeline ?? (bundle && !atManifest && !standalone ? directory : nil)
            let key = group?.path ?? (directory.path + "/" + stem + (suffix == nil ? "." : ".shards.") + ext)
            let location = group ?? file
            let title = group?.lastPathComponent ?? (suffix == nil ? name : stem + "." + ext)
            let lora = walker.level > 1 && file.pathComponents.suffix(walker.level).first?.lowercased() == "loras"
            let format = lora ? "LoRA" : ext == "gguf" ? "GGUF" : "Safetensors"
            let path = min(representatives[key] ?? location.path,location.path)
            representatives[key] = path
            // The initial write and checksum pass are not evidence that a model was used.
            var used: Date?
            if let item = MDItemCreateWithURL(nil, file as CFURL) {
                used = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
            }
            if let access = info.contentAccessDate, let modified = info.contentModificationDate,
               access.timeIntervalSince(modified) > 300, access <= Date() {
                used = max(used ?? .distantPast, access)
            }
            if let prior = indexed[key]?.lastUsed { used = max(prior, used ?? .distantPast) }
            let total = (indexed[key]?.bytes ?? 0) + Int64(info.fileSize ?? 0)
            indexed[key] = LocalItem(name:title, path:path, provider:provider, lastUsed:used,
                                     parts:(indexed[key]?.parts ?? []) + [file.path],
                                     format:pipeline == nil ? format : "Pipeline", bytes:total)
        }
        return indexed.values.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}

struct LocalLoRA:Decodable,Hashable,Sendable {
    let name:String
    let version_id:Int
    let model_id:Int
    let base_model:String
    let relative_path:String
    let creator:String?
    let triggers:[String]?
    struct Stats:Decodable,Hashable {
        let downloadCount:Int?
        let thumbsUpCount:Int?
    }
    let stats:Stats?
    var category:String?

    static func catalog(_ root:URL) -> [String:LocalLoRA] {
        struct Group:Decodable { let category:String; let candidates:[LocalLoRA] }
        let folder = root.appending(path:"loras/catalog")
        let files = (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? []
        var entries = [String:LocalLoRA]()
        for url in files.sorted(by:{ $0.path < $1.path }) where url.pathExtension == "json" {
            guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size < 8_000_000,
                  let data = try? Data(contentsOf:url),let group = try? JSONDecoder().decode(Group.self,from:data) else { continue }
            for var model in group.candidates {
                let file = root.appending(path:"loras").appendingPathComponent(model.relative_path)
                guard let ref = CivitReference(file.lastPathComponent), ref.model == model.model_id,
                      ref.version == model.version_id else { continue }
                model.category = group.category.capitalized
                entries[file.path] = model
            }
        }
        return entries
    }
}
