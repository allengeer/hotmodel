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
    var label: String { "\(repo) · \(variant)" }
}

struct LocalItem: Hashable, Sendable {
    let name: String
    let path: String
    let provider: String
    let lastUsed: Date?
    var format: String? = nil
    var bytes: Int64? = nil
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
    var root: URL?
    var volume: String?
    var rate: Double?
    var models = [Installed]()
    var jobs = [Job]()
    var observed = [String:Date]()
    var lastCheck: Date?
    var hours = 24
    var days = 90
    var automatic = false
    var replace = false
    var gpuOnly = false
    var format = "All"
    var task = ""
}
