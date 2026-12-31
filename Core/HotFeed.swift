import Foundation

struct HotFeed: Codable, Equatable {
    struct Pick: Codable, Equatable {
        let repo: String
        let reason: String
        var profile: ModelProfile?
    }
    let date: Date
    let picks: [Pick]

    var records: [String:Double]?

    struct Candidate: Codable, Equatable {
        let likes: Int?
        let downloads: Int?
        let pipeline_tag: String?
        let library_name: String?
        struct Weights: Codable, Equatable { let total: Int64? }
        let safetensors: Weights?
        let id: String
        let trendingScore: Double?
        let createdAt: String?
        let tags: [String]?
        var evalResults: [Evaluation]?
        struct Evaluation: Codable, Equatable {
            struct Score: Codable, Equatable {
                struct Dataset: Codable, Equatable { let id: String; let task_id: String? }
                let dataset: Dataset
                let value: Double
            }
            let data: Score?
            init(from decoder: Decoder) throws {
                let object = try decoder.container(keyedBy: Keys.self)
                data = try? object.decode(Score.self, forKey: .data)
            }
            enum Keys: CodingKey { case data }
        }
    }

    static func fetch(records:[String:Double] = [:]) async throws -> HotFeed {
        let url = URL(string:"https://huggingface.co/api/models")!.appending(queryItems: [
            .init(name:"pipeline_tag",value:"text-generation"), .init(name:"sort",value:"trendingScore"),
            .init(name:"direction",value:"-1"), .init(name:"limit",value:"100")
        ] + (ModelProfile.fields + ["createdAt","evalResults"]).map { .init(name:"expand[]",value:$0) })
        let (rows,_) = try await Catalog.fetch([Candidate].self,url:url,token:nil)
        return rank(rows, now:Date(), records:records)
    }

    static func rank(_ rows:[Candidate], now:Date, records:[String:Double] = [:]) -> HotFeed {
        var highs = records
        let candidates = rows.filter {
            (try? Catalog.api($0.id)) != nil && ($0.tags ?? []).contains { ["gguf","safetensors"].contains($0) }
        }.sorted { ($0.trendingScore ?? 0) > ($1.trendingScore ?? 0) }
        var leaders = [String:String]()
        for benchmark in ["Idavidrein/gpqa","TIGER-Lab/MMLU-Pro","SWE-bench/SWE-bench_Verified"] {
            var scores = [String:[String:Double]]()
            for model in candidates {
                for evaluation in model.evalResults ?? [] {
                    guard let score = evaluation.data, score.dataset.id == benchmark,
                          let task = score.dataset.task_id, (1...100).contains(score.value) else { continue }
                    scores[task,default:[:]][model.id,default:0] = max(scores[task]?[model.id] ?? 0,score.value)
                }
            }
            for task in scores.keys.sorted() {
                guard let group = scores[task], group.count >= 3, let best = group.values.max() else { continue }
                let key = benchmark + "/" + task
                let previous = records[key]
                highs[key] = max(previous ?? 0,best)
                let title: String
                switch key {
                case "Idavidrein/gpqa/diamond": title = "GPQA Diamond"
                case "TIGER-Lab/MMLU-Pro/mmlu_pro": title = "MMLU-Pro"
                case "SWE-bench/SWE-bench_Verified/swe_bench_%_resolved": title = "SWE-bench Verified"
                default: continue
                }
                let record = previous.map { best > $0 } == true ? "New local high · " : ""
                for (repo,value) in group where value == best {
                    leaders[repo] = "\(record)\(title) · \(best.formatted(.number.precision(.fractionLength(0...2)))) · highest of \(group.count) reporting"
                }
            }
        }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        var picks = [Pick]()
        for model in candidates.sorted(by: { (leaders[$0.id] != nil) && leaders[$1.id] == nil }) {
            guard !picks.contains(where: { $0.repo == model.id }) else { continue }
            let age = model.createdAt.flatMap(parser.date).map { now.timeIntervalSince($0) }
            let fresh = age.map { (0.0...2592000.0).contains($0) } == true
            let reason: String
            if let lead = leaders[model.id] { reason = lead }
            else if let score = model.trendingScore, score > 0 { reason = "Hugging Face trend score · \(score.formatted(.number.precision(.fractionLength(0...2))))" }
            else { continue }
            picks.append(Pick(repo:model.id,reason:(fresh ? "New · " : "") + reason,profile:model.summaryOnly))
            if picks.count == 12 { break }
        }
        return HotFeed(date:now,picks:picks,records:highs)
    }
}
