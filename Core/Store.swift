import SwiftData
import Foundation

@Model final class LibraryRecord {
    var schema: Int = 1
    var payload: Data
    init(payload: Data) { self.payload = payload }
}

@MainActor final class Store {
    let container: ModelContainer
    init(memory: Bool = false) throws {
        container = try ModelContainer(for: LibraryRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: memory))
    }
    func load() throws -> LibraryState {
        guard let record = try container.mainContext.fetch(FetchDescriptor<LibraryRecord>()).first else {
            return LibraryState()
        }
        guard record.schema == 1 else { throw CocoaError(.fileReadUnknown) }
        return try JSONDecoder().decode(LibraryState.self, from: record.payload)
    }
    func save(_ state: LibraryState) throws {
        let context = container.mainContext
        let payload = try JSONEncoder().encode(state)
        if let record = try context.fetch(FetchDescriptor<LibraryRecord>()).first {
            record.payload = payload
        } else {
            context.insert(LibraryRecord(payload: payload))
        }
        do { try context.save() } catch { context.rollback(); throw error }
    }
}
