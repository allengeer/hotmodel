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
        let configuration:ModelConfiguration
        if !memory, Bundle.main.bundleIdentifier == "codes.lonestar.hotmodel.debug" {
            // Ad hoc builds have no signed team container. Never open the production store.
            let directory = URL.applicationSupportDirectory.appending(path:"HotModel Debug")
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            configuration = ModelConfiguration(url:directory.appending(path:"library.store"))
        } else {
            configuration = ModelConfiguration(isStoredInMemoryOnly:memory)
        }
        container = try ModelContainer(for:LibraryRecord.self,configurations:configuration)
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
