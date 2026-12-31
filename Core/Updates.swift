import Foundation

enum Updates {
    /// Use published ancestry, not timestamps or lexical ordering of model names.
    static func newer(_ release: Release, token: String?) async throws -> Release? {
        let head = try await Catalog.info(release.repo, token: token)
        if head.sha == release.revision { return nil }
        let previous = try await Catalog.info(release.repo, revision: release.revision, token: token)
        guard let changed = try candidate(release, previous: previous, head: head) else { return nil }

        struct Commit: Decodable { let id: String }
        var url = try Catalog.api(release.repo).appending(path: "commits/" + head.sha)
        for _ in 0..<10 {
            let (commits, next) = try await Catalog.fetch([Commit].self, url: url, token: token)
            if commits.contains(where: { $0.id == release.revision }) { return changed }
            guard let next, let page = URL(string: next), page.path == url.path else { break }
            url = page
        }
        throw HubError.review
    }

    static func candidate(_ installed: Release, previous: Catalog.Model, head: Catalog.Model) throws -> Release? {
        guard previous.id == installed.repo, previous.sha == installed.revision,
              head.id == previous.id, let base = lineage(previous), lineage(head) == base else { throw HubError.review }
        let oldFiles = try Catalog.artifacts(installed, model: previous)
        var variant = installed.variant
        if variant == "Default" {
            // Follow an old single-file installation by exact filename. Never
            // replace a legacy multi-checkpoint bundle with just one alternative.
            let oldWeights = oldFiles.filter { $0.path.lowercased().hasSuffix(".safetensors") }
            if oldWeights.count == 1, head.bundles.contains(where:{ $0.release.variant == oldWeights[0].path }) {
                variant = oldWeights[0].path
            } else if !previous.bundles.contains(where:{ $0.release == installed }) {
                throw HubError.review
            }
        }
        guard let next = head.bundles.first(where: {
            $0.release.format == installed.format && $0.release.variant == variant
        })?.release else { throw HubError.review }
        let newFiles = try Catalog.artifacts(next, model: head)
        func weights(_ files: [Artifact]) -> [String] {
            files.filter {
                let path = $0.path.lowercased()
                return path.hasSuffix(".gguf") || path.hasSuffix(".safetensors")
            }.map(\.sha256)
        }
        return weights(oldFiles) == weights(newFiles) ? nil : next
    }

    private static func lineage(_ model: Catalog.Model) -> String? {
        let tags = (model.tags ?? []).map { $0.lowercased() }
        let labels = [model.id.lowercased()] + tags
        let derived = #"(^|[^a-z])(fine[-_ ]?tun(e|ed|ing)|ft|lora|qlora|peft|adapter|merge|sft|dpo|rlhf|instruct|chat)([^a-z]|$)"#
        guard !labels.contains(where: { $0.range(of: derived, options: .regularExpression) != nil }),
              !model.siblings.contains(where: { $0.rfilename.hasSuffix("adapter_config.json") }) else { return nil }
        let parents = tags.filter { $0.hasPrefix("base_model:") }
        let quantized = parents.filter { $0.hasPrefix("base_model:quantized:") }
        let family = model.config?.model_type ?? ""
        if parents.isEmpty {
            guard !family.isEmpty else { return nil }
            return model.id.lowercased() + ":" + family
        }
        guard quantized.count == 1 else { return nil }
        let source = String(quantized[0].dropFirst("base_model:quantized:".count))
        guard source.contains("/"), parents.allSatisfy({ $0 == quantized[0] || $0 == "base_model:" + source }) else { return nil }
        return source + ":" + family
    }
}
