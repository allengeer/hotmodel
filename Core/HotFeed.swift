import Foundation

struct HotFeed: Codable, Equatable {
    struct Pick: Codable, Equatable {
        let repo: String
        let reason: String
        var profile: ModelProfile?
        var widgetText: String?
        var compactText: String?
    }
    let date: Date
    let picks: [Pick]

    var records: [String:Double]?

    struct Candidate: Codable, Equatable {
        var civitID: Int?
        var civitSummary: String?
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
        var leaders = [String:(detail:String, widget:String, compact:String)]()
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
                let skill: String
                switch title {
                case "GPQA Diamond": skill = "graduate-level science questions"
                case "MMLU-Pro": skill = "reasoning across academic subjects"
                default: skill = "fixing real software issues"
                }
                let tied = group.values.filter { $0 == best }.count > 1
                let score = best.formatted(.number.precision(.fractionLength(0...2)))
                let lead = tied ? "tied for first" : "ranked first"
                var detail = "It \(lead) among \(group.count) models in today’s sample that reported \(title) scores. It scored \(score) on \(skill)."
                if let previous, best > previous {
                    detail += " That beats the previous high of \(previous.formatted()) recorded on this Mac."
                }
                let widget = "It \(lead) among \(group.count) models on \(title) with a reported score of \(score)."
                let compact = "\(tied ? "Tied for first" : "First") of \(group.count) on \(title)"
                for (repo,value) in group where value == best {
                    leaders[repo] = (detail,widget,compact)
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
            let detail: String
            let widget: String
            let compact: String
            if let lead = leaders[model.id] {
                (detail, widget, compact) = lead
            } else if let score = model.trendingScore, score > 0 {
                let rank = 1 + candidates.filter { ($0.trendingScore ?? 0) > score }.count
                let position = "#\(rank) of \(candidates.count)"
                detail = "It ranks \(position) by Hugging Face trend score among the text models HotModel screened today."
                widget = "It ranks \(position) by trend score in today’s sample."
                compact = "\(position) by trend score"
            } else { continue }
            var explanation = detail
            if let downloads = model.downloads, downloads > 0 {
                let count = downloads.formatted()
                explanation += " Hugging Face recorded \(count) \(downloads == 1 ? "download" : "downloads") in the past 30 days."
            }
            if fresh { explanation += " The repository was added in the past 30 days." }
            picks.append(Pick(repo:model.id,reason:explanation,profile:model.summaryOnly,widgetText:widget,compactText:compact))
            if picks.count == 12 { break }
        }
        return HotFeed(date:now,picks:picks,records:highs)
    }
}
