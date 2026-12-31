import Foundation

struct Artifact: Codable, Sendable, Equatable {
    let path: String
    let url: URL
    let size: Int64
    let sha256: String
}

struct Release: Codable, Hashable, Sendable {
    let repo: String
    let revision: String
    let variant: String
    let format: String
    let bytes: Int64
    var civit: CivitFile?
    var label: String { "\(repo) · \(variant)" }
}

struct LocalItem: Hashable, Sendable {
    let name: String
    let path: String
    let provider: String
    var lastUsed: Date?
    var parts: [String] = []
    var format: String? = nil
    var bytes: Int64? = nil
    var lora:LocalLoRA?
    var details: String {
        [format, bytes.map(sizeLabel)].compactMap { $0 }.joined(separator:" · ")
    }
}

struct Installed: Codable, Identifiable, Equatable {
    var id = UUID()
    var release: Release
    var folder: URL
    var update: Release?
    var checked = false
    var archived = false
    var lastUsed: Date?
    var note: String?
    var status: String {
        if release.civit != nil { return archived ? "Archived" : "Pinned Civitai version" }
        if archived { return "Archived" }
        if let note { return note }
        if update != nil { return "Update available" }
        return checked ? "No verified update" : "Unchecked"
    }
}

struct Job: Codable, Identifiable, Equatable {
    var id = UUID()
    var release: Release
    var replace: UUID?
    var name: String {
        let safe = release.repo.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }
        return String(safe.prefix(42)) + "-" + id.uuidString.prefix(10)
    }
}

struct LibraryState: Codable, Equatable {
    var stacks: [LoRAStack]?
    var ratings: [String:Int]?
    var profiles: [String:ModelProfile]?
    var hotFeed: HotFeed?
    var root: URL?
    var volume: String?
    var rate: Double?
    var models = [Installed]()
    var jobs = [Job]()
    var observed = [String:Date]()
    var activity: [String:[Date]]?
    var lastCheck: Date?
    var hours = 24
    var days = 90
    var automatic = false
    var replace = false
    var gpuOnly = false
    var format = "All"
    var task = ""
}

extension LibraryState {
    // Count distinct calendar days. Polling one loaded model repeatedly counts once.
    func activeDays(_ key:String, last:Date?, now:Date = Date()) -> [Date] {
        let calendar = Calendar.current
        let start = calendar.date(byAdding:.day,value:-29,to:calendar.startOfDay(for:now))!
        let dates = (activity?[key] ?? []) + [last].compactMap { $0 }
        return Set(dates.filter { $0 >= start && $0 <= now }.map { calendar.startOfDay(for:$0) }).sorted()
    }
    mutating func recordDay(_ date:Date,key:String) {
        let days = activeDays(key,last:date)
        if activity == nil { activity = [:] }
        if activity?[key] != days { activity?[key] = days }
    }
}

struct ModelEntry: Identifiable {
    let item: LocalItem
    let managed: Installed?
    let frequency: Int?
    let forgotten: Bool
    let profile: ModelProfile?
    let rating: Int
    let index: SearchIndex
    var displayName:String { managed?.release.displayName ?? item.displayName }
    var ratingKey: String { managed?.release.repo ?? "local:" + item.path }
    var id:String { managed?.id.uuidString ?? item.path }
    init(_ item:LocalItem, state:LibraryState, managed:Installed? = nil) {
        self.item = item
        self.managed = managed
        profile = managed.flatMap { state.profiles?[$0.release.repo] }
        rating = state.rating(managed?.release.repo ?? "local:" + item.path)
        let fields = [item.name,item.path,item.provider,item.format ?? "",managed?.release.variant ?? ""]
        let civit = managed?.release.civit.map { [$0.category,$0.base,$0.filename] } ?? []
        let local = item.lora.map { [$0.name,$0.creator ?? "",$0.base_model,$0.category ?? ""] + ($0.triggers ?? []) } ?? []
        index = SearchIndex(fields + item.parts + (profile?.searchFields ?? []) + civit + local)
        let key = managed?.id.uuidString ?? item.path
        frequency = item.lastUsed == nil ? nil : state.activeDays(key,last:item.lastUsed).count
        forgotten = Scheduler.forgotten(item.lastUsed,days:state.days)
    }
}

struct ModelQuery: Equatable {
    var search = ""
    var format = ""
    var source = ""
    var usage = ""
    var base = ""
    var category = ""
    var order = "Name"
    var reverse = false
    func apply(_ entries:[ModelEntry]) -> [ModelEntry] {
        let terms = SearchIndex.tokens(search)
        let matches = entries.filter { row in
            let item = row.item
            guard format.isEmpty || item.format == format,
                  source.isEmpty || item.provider == source,
                  base.isEmpty || (row.managed?.release.civit?.base ?? item.lora?.base_model) == base,
                  category.isEmpty || (row.managed?.release.civit?.category ?? item.lora?.category) == category,
                  row.index.matches(terms) else { return false }
            switch usage {
            case "Forgotten": return row.forgotten
            case "Active this month": return (row.frequency ?? 0) > 0
            case "Unknown use": return row.frequency == nil
            default: return true
            }
        }
        return matches.sorted { a,b in
            func compare<T:Comparable>(_ x:T?,_ y:T?) -> Bool? {
                guard x != y else { return nil }
                guard let x,let y else { return x != nil }
                return reverse ? x < y : x > y
            }
            let result:Bool?
            switch order {
            case "Rating": result = compare(a.rating,b.rating)
            case "Downloads": result = compare(a.profile?.downloads ?? a.item.lora?.stats?.downloadCount,b.profile?.downloads ?? b.item.lora?.stats?.downloadCount)
            case "Likes": result = compare(a.profile?.likes ?? a.item.lora?.stats?.thumbsUpCount,b.profile?.likes ?? b.item.lora?.stats?.thumbsUpCount)
            case "Size": result = compare(a.item.bytes,b.item.bytes)
            case "Last use": result = compare(a.item.lastUsed,b.item.lastUsed)
            case "Frequency": result = compare(a.frequency,b.frequency)
            default: result = nil
            }
            if let result { return result }
            let name = a.displayName.localizedStandardCompare(b.displayName)
            if name == .orderedSame { return a.id < b.id }
            return order == "Name" && reverse ? name == .orderedDescending : name == .orderedAscending
        }
    }
}
