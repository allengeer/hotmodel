import Foundation

struct Snapshot: Codable {
    static var scheme:String { Bundle.main.object(forInfoDictionaryKey:"HotModelScheme") as? String ?? "hotmodel" }
    var refreshed: Date?
    var entries: [Entry]
    var pick: String?
    var pickDate: Date?
    var pickReason: String?
    var compactReason: String?
    var pickType:String?
    var likes:Int?
    struct Entry: Codable {
        var name: String
        var version: String
        var status: String
    }
    private static var file: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey:"SharedGroup") as? String,
              !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("status.json")
    }
    static func read() -> Snapshot? {
        guard let file else { return nil }
        return try? JSONDecoder().decode(Self.self, from:Data(contentsOf:file))
    }
    func write() throws -> Bool {
        guard let file = Self.file else { throw CocoaError(.fileNoSuchFile) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(self)
        guard (try? Data(contentsOf:file)) != data else { return false }
        try data.write(to:file,options:.atomic)
        return true
    }
}
