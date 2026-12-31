import Foundation

struct Snapshot: Codable {
    var refreshed: Date?
    var entries: [Entry]
    var pick: String?
    var pickDate: Date?
    var pickReason: String?
    var compactReason: String?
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
    func write() throws {
        guard let file = Self.file else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(self).write(to:file, options:.atomic)
    }
}
