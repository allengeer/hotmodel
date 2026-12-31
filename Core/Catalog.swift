import Foundation

enum HubError: LocalizedError {
    case invalid, missingDigest(String), http(Int), review

    var errorDescription: String? {
        switch self {
        case .invalid: return "Invalid or incomplete Hugging Face metadata."
        case .missingDigest(let path): return "No trusted checksum for \(path). Installation blocked."
        case .http(401), .http(403): return "Check model access and your Hugging Face token."
        case .http(let code): return "Hugging Face returned HTTP \(code)."
        case .review: return "Review on Hugging Face. A compatible newer base release could not be verified."
        }
    }
}

enum Catalog {
    struct Model: Decodable {
        struct Config: Decodable { let model_type: String? }
        struct File: Decodable {
            struct LFS: Decodable { let sha256: String? }
            let rfilename: String
            let size: Int64?
            let blobId: String?
            let lfs: LFS?

            var fingerprint: String? {
                if let lfs { return lfs.sha256.flatMap { Catalog.isHex($0, 64) ? $0 : nil } }
                guard let blobId, Catalog.isHex(blobId, 40) else { return nil }
                return "git-sha1:" + blobId
            }
        }

        let id: String
        let sha: String
        let tags: [String]?
        let config: Config?
        let library_name: String?
        let siblings: [File]

        var bundles: [(release: Release, files: [File])] { makeBundles(legacy:false) }

        // Existing queued jobs pin the old Default bundle by revision and size.
        func bundle(for release:Release) -> [File]? {
            if let match = bundles.first(where:{ $0.release == release }) { return match.files }
            guard release.variant == "Default" else { return nil }
            return makeBundles(legacy:true).first(where:{ $0.release == release })?.files
        }

        private func makeBundles(legacy:Bool) -> [(release:Release,files:[File])] {
            var groups: [String: [File]] = [:]
            var weights: [String: [File]] = [:]
            var extras: [String: [File]] = [:]
            for file in siblings {
                let path = file.rfilename
                guard Catalog.safePath(path) else { continue }
                let folder = (path as NSString).deletingLastPathComponent
                let name = (path as NSString).lastPathComponent.lowercased()
                if name.hasSuffix(".gguf"), !name.hasPrefix("mmproj") {
                    let key = path.replacingOccurrences(of: #"(?i)[-_]\d+[-_]of[-_]\d+\.gguf$"#,
                                                       with: ".gguf", options: .regularExpression)
                    groups[key, default: []].append(file)
                } else if name.hasSuffix(".safetensors") {
                    weights[folder, default: []].append(file)
                } else if ["json", "model", "txt", "jinja", "tiktoken", "vocab", "spm"].contains((name as NSString).pathExtension) {
                    extras[folder, default: []].append(file)
                }
            }
            let mlx = library_name == "mlx" || tags?.contains("mlx") == true
            var results: [(Release, [File])] = []
            func add(_ files: [File], _ variant: String, _ format: String) {
                var total: Int64 = 0
                for file in files {
                    guard let bytes = file.size, bytes >= 0, bytes <= Int64.max - total else { return }
                    total += bytes
                }
                guard total > 0 else { return }
                results.append((Release(repo: id, revision: sha, variant: variant, format: format, bytes: total),
                                files.sorted { $0.rfilename < $1.rfilename }))
            }
            for (key, files) in groups where Self.complete(files) { add(files, key, "GGUF") }
            let format = mlx ? "MLX" : "Safetensors"
            for (folder, files) in weights {
                let sidecars = extras[folder] ?? []
                if !folder.isEmpty || legacy {
                    if Self.complete(files) { add(files + sidecars, folder.isEmpty ? "Default" : folder, format) }
                    continue
                }
                // Pipeline manifests describe child directories. Root checkpoints are alternatives.
                let pipeline = sidecars.contains { $0.rfilename == "model_index.json" } ||
                    weights.keys.contains { ["unet","vae","transformer","text_encoder"].contains($0) }
                let sets = Dictionary(grouping:files) { file in
                    file.rfilename.replacingOccurrences(of: #"(?i)[-_]\d+[-_]of[-_]\d+\.safetensors$"#,
                                                        with:"",options:.regularExpression)
                }
                for (key, parts) in sets where Self.complete(parts) {
                    let split = key != parts[0].rfilename
                    let canonical = key.lowercased() == (split ? "model" : "model.safetensors")
                    if !pipeline && (canonical || mlx) && sets.count == 1 {
                        add(parts + sidecars,"Default",format)
                    } else {
                        let name = split ? key + " (sharded)" : key
                        let support = !pipeline && (canonical || mlx || sidecars.contains { $0.rfilename == "config.json" })
                            ? sidecars.filter { !$0.rfilename.hasSuffix(".safetensors.index.json") || (split && $0.rfilename == key + ".safetensors.index.json") }
                            : []
                        add(parts + support,name,format)
                    }
                }
            }
            return results.sorted { $0.0.variant < $1.0.variant }
        }

        // Never present a split model as a collection of separately installable shards.
        private static func complete(_ files: [File]) -> Bool {
            var sets: [String: Set<Int>] = [:]
            var counts: [String: Int] = [:]
            for file in files {
                let path = file.rfilename
                guard let range = path.range(of: #"(?i)[-_]\d+[-_]of[-_]\d+\.(gguf|safetensors)$"#, options: .regularExpression)
                else { continue }
                let fields = path[range].split { $0 == "-" || $0 == "_" || $0 == "." }
                guard let i = Int(fields[0]), let n = Int(fields[2]), i > 0, i <= n else { return false }
                let prefix = String(path[..<range.lowerBound])
                if let count = counts[prefix], count != n { return false }
                sets[prefix, default: []].insert(i)
                counts[prefix] = n
            }
            return sets.allSatisfy { counts[$0.key] == $0.value.count }
        }
    }

    private static let endpoint = URL(string: "https://huggingface.co/api/models")!

    static func isHex(_ value: String, _ length: Int) -> Bool {
        value.utf8.count == length && value.allSatisfy { $0.isHexDigit && $0.isASCII }
    }

    static func safePath(_ path: String) -> Bool {
        !path.contains("\\") && !path.contains("%") && !path.contains("\0") &&
        path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && $0 != "." && $0 != ".."
        }
    }

    static func api(_ repo: String) throws -> URL {
        guard safePath(repo), repo.split(separator: "/").count <= 2,
              repo.range(of: #"[^a-zA-Z0-9._/-]"#, options: .regularExpression) == nil else { throw HubError.invalid }
        return endpoint.appending(path: repo)
    }

    static func fetch<T: Decodable>(_ type: T.Type, url: URL, token: String?) async throws -> (T, String?) {
        guard url.scheme == "https", url.host == endpoint.host, url.port == nil,
              url.user == nil, url.password == nil else { throw HubError.invalid }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        if let token, !token.isEmpty { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw HubError.invalid }
        guard http.statusCode == 200 else { throw HubError.http(http.statusCode) }
        return (try JSONDecoder().decode(type, from: data), nextLink(http.value(forHTTPHeaderField: "Link")))
    }

    static func nextLink(_ header: String?) -> String? {
        for entry in header?.components(separatedBy: ",") ?? [] where entry.contains("rel=\"next\"") {
            if let start = entry.firstIndex(of: "<"), let end = entry.firstIndex(of: ">"), start < end {
                return String(entry[entry.index(after: start)..<end])
            }
        }
        return nil
    }

    static func search(_ query: String, page: String?, token: String?, format: String? = nil, task: String? = nil) async throws
        -> (repos: [ModelProfile], next: String?) {
        var url = endpoint.appending(queryItems: [URLQueryItem(name: "limit", value: "40")] + ModelProfile.expansion)
        if !query.isEmpty { url.append(queryItems: [URLQueryItem(name: "search", value: query)]) }
        if let tag = format?.lowercased(), ["gguf", "mlx", "safetensors"].contains(tag) {
            url.append(queryItems: [URLQueryItem(name: "filter", value: tag)])
        }
        if let task, !task.isEmpty { url.append(queryItems: [URLQueryItem(name: "pipeline_tag", value: task)]) }
        if let page {
            guard let next = URL(string: page), next.path == endpoint.path else { throw HubError.invalid }
            url = next
        }
        let (rows, next) = try await fetch([ModelProfile].self, url: url, token: token)
        return (rows.filter { (try? api($0.id)) != nil }, next)
    }

    static func info(_ repo: String, revision: String? = nil, token: String?) async throws -> Model {
        var url = try api(repo)
        if let revision {
            guard isHex(revision, 40) else { throw HubError.invalid }
            url.append(path: "revision/" + revision)
        }
        url.append(queryItems: [URLQueryItem(name: "blobs", value: "true")])
        let model = try await fetch(Model.self, url: url, token: token).0
        guard isHex(model.sha, 40), revision == nil || model.sha == revision,
              model.id.caseInsensitiveCompare(repo) == .orderedSame else { throw HubError.invalid }
        return model
    }

    static func variants(repo: String, token: String?) async throws -> [Release] {
        try await info(repo, token: token).bundles.map(\.release)
    }

    static func files(_ release: Release, token: String?) async throws -> [Artifact] {
        let model = try await info(release.repo, revision: release.revision, token: token)
        return try artifacts(release, model: model)
    }

    static func artifacts(_ release: Release, model: Model) throws -> [Artifact] {
        guard let files = model.bundle(for:release) else { throw HubError.invalid }
        let base = URL(string: "https://huggingface.co")!.appending(path: release.repo)
            .appending(path: "resolve/" + release.revision)
        return try files.map { file in
            guard let digest = file.fingerprint, let size = file.size else { throw HubError.missingDigest(file.rfilename) }
            return Artifact(path: file.rfilename, url: base.appending(path: file.rfilename), size: size, sha256: digest)
        }
    }
}
