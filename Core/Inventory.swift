import Foundation
import CoreServices

enum Inventory {
    private struct Ollama: Decodable {
        struct Entry: Decodable { let name: String }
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

    static func scan(root: URL) async -> [LocalItem] {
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
        for file in files(at: root, provider: "Local") {
            if items.insert(file.path).inserted { result.append(file) }
        }
        let active = Set(await running?.models.map(\.name) ?? [])
        for entry in await tags?.models ?? [] {
            result.append(LocalItem(name: entry.name, path: "ollama://" + entry.name, provider: "Ollama",
                                    lastUsed: active.contains(entry.name) ? Date() : nil))
        }
        for entry in await studio?.data ?? [] {
            result.append(LocalItem(name: entry.id, path: "lmstudio://" + entry.id, provider: "LM Studio",
                                    lastUsed: entry.state == "loaded" ? Date() : nil))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func files(at root: URL, provider: String) -> [LocalItem] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentAccessDateKey, .contentModificationDateKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var indexed = [String: LocalItem]()
        for case let file as URL in walker {
            if Task.isCancelled { break }
            let ext = file.pathExtension.lowercased()
            guard ext == "gguf" || ext == "safetensors",
                  let info = try? file.resourceValues(forKeys: Set(keys)),
                  info.isRegularFile == true, info.isSymbolicLink != true else { continue }
            let location = ext == "gguf" ? file : file.deletingLastPathComponent()
            // The initial write and checksum pass are not evidence that a model was used.
            var used: Date?
            if let item = MDItemCreateWithURL(nil, file as CFURL) {
                used = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
            }
            if let access = info.contentAccessDate, let modified = info.contentModificationDate,
               access.timeIntervalSince(modified) > 300, access <= Date() {
                used = max(used ?? .distantPast, access)
            }
            if let prior = indexed[location.path]?.lastUsed { used = max(prior, used ?? .distantPast) }
            indexed[location.path] = LocalItem(name: location.lastPathComponent, path: location.path,
                                              provider: provider, lastUsed: used)
        }
        return Array(indexed.values)
    }
}
