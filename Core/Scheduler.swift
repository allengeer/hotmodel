import Foundation

enum Scheduler {
    static func due(_ state: LibraryState, now: Date = Date()) -> Bool {
        guard state.root != nil else { return false }
        guard let last = state.lastCheck else { return true }
        return now.timeIntervalSince(last) >= Double(max(1,state.hours)) * 3600
    }
    static func forgotten(_ date: Date?, days: Int, now: Date = Date()) -> Bool {
        guard let date else { return false }
        return now.timeIntervalSince(date) >= Double(max(1,days)) * 86400
    }
    static func automaticJobs(_ state: LibraryState) -> [Job] {
        guard state.automatic else { return [] }
        var seen = Set(state.models.map(\.release) + state.jobs.map(\.release))
        return state.models.compactMap { model in
            guard !model.archived, model.note == nil, let update = model.update,
                  seen.insert(update).inserted else { return nil }
            return Job(release:update, replace:state.replace ? model.id : nil)
        }
    }
}
