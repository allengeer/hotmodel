import SwiftUI
import ServiceManagement
import WidgetKit

@MainActor final class Coordinator: ObservableObject {
    let updater = AppUpdater()
    @Published var state = LibraryState()
    @Published var modelParts = [UUID:[String]]()
    @Published var external = [LocalItem]()
    @Published var checking = false
    @Published var progress: Double?
    @Published var message = ""
    @Published var fatal = ""
    @Published var available: Int64 = 0
    @Published var hasCivitKey = false
    @Published var keyBusy = false
    @Published var keyNote = ""
    @Published var hotCategory = HotCategory.text
    @Published var section = "Library"
    @Published var paused = false
    private var store: Store?
    private let downloads = Downloads()
    private var transfer: Task<Void,Never>?
    private var retryAfter = Date.distantPast
    private var timer: Timer?
    private var wake: NSObjectProtocol?
    private var started = false
    private var recovered = false
    var updates: [Installed] {
        state.models.filter { !$0.archived && $0.update != nil && $0.note == nil }
    }
    var online: Bool {
        guard let root = state.root, FileManager.default.fileExists(atPath:root.path) else { return false }
        return state.volume == nil || Hardware.volume(root) == state.volume
    }
    init() {
        do {
            let storage = try Store(memory:NSClassFromString("XCTestCase") != nil)
            state = try storage.load()
            store = storage
        } catch { fatal = error.localizedDescription }
    }
    private var refreshedProfiles = Set<String>()
    func indexManaged(_ repos:[String]) async {
        for repo in repos {
            guard !Task.isCancelled else { return }
            guard !refreshedProfiles.contains(repo) else { continue }
            guard let model = try? await ModelProfile.load(repo), !Task.isCancelled else { continue }
            refreshedProfiles.insert(repo)
            if state.profiles == nil { state.profiles = [:] }
            if state.profiles?[repo] != model { state.profiles?[repo] = model }
        }
    }

    func start() {
        guard !started, fatal.isEmpty else { return }
        started = true
        timer = Timer.scheduledTimer(withTimeInterval:60,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification,
            object:nil,queue:.main) { [weak self] _ in Task { @MainActor in self?.tick() } }
        // Let the window appear before probing removable storage and starting downloads.
        Task { @MainActor in
            await Task.yield()
            tick()
            if !checking { await scan() }
        }
    }
    @Published var loadingHot = false
    @Published var hotError = ""
    private var retryHot = Date.distantPast
    var today: [HotFeed.Pick] {
        guard let feed = state.hotFeed, Calendar.current.isDateInToday(feed.date) else { return [] }
        return feed.picks.filter { pick in
            !state.models.contains { $0.release.repo == pick.repo } &&
            !state.jobs.contains { $0.release.repo == pick.repo }
        }
    }
    func refreshHot(manual:Bool = false) {
        guard !loadingHot, state.root != nil, fatal.isEmpty else { return }
        if !manual {
            guard !checking, updates.isEmpty, !updater.busy, updater.available == nil,
                  Date() >= retryHot, state.hotFeed.map({ Calendar.current.isDateInToday($0.date) && $0.picks.allSatisfy { $0.widgetText != nil } }) != true else { return }
        }
        loadingHot = true
        hotError = ""
        Task {
            defer { loadingHot = false }
            do {
                let feed = try await HotFeed.fetch(records:state.hotFeed?.records ?? [:])
                state.hotFeed = feed
                save()
            } catch {
                retryHot = Date().addingTimeInterval(1800)
                hotError = "Couldn’t refresh today’s picks. " + error.localizedDescription
            }
        }
    }
    func tick() {
        updater.check { [weak self] in self?.refreshHot() }
        guard let root = state.root, fatal.isEmpty else { return }
        guard online else { available = 0; message = "Reconnect the model volume to continue."; return }
        if !recovered {
            do { try Storage.recover(root:root); recovered = true }
            catch { fatal = error.localizedDescription; return }
        }
        available = Hardware.free(root)
        if Scheduler.due(state), Date() >= retryAfter { check() }
        refreshHot()
        if !paused { runQueue() }
    }
    func save() {
        do { try store?.save(state) } catch { fatal = error.localizedDescription; return }
        guard started else { return }
        let snapshot = Snapshot(refreshed:state.lastCheck,entries:state.models.filter { !$0.archived }.map {
            .init(name:$0.release.displayName,version:$0.release.civit == nil ? String($0.release.revision.prefix(8)) : $0.release.variant,status:$0.status)
        } + external.map { .init(name:$0.displayName,version:$0.provider,status:"External") },
            pick:today.first?.repo, pickDate:state.hotFeed?.date, pickReason:today.first?.widgetText ?? today.first?.reason,
            compactReason:today.first?.compactText,pickType:today.first?.profile?.task,likes:today.first?.profile?.likes)
        do {
            if try snapshot.write() { WidgetCenter.shared.reloadTimelines(ofKind:"HotModelWidget") }
        } catch { message = "Could not refresh the widget. " + error.localizedDescription }
    }
    func configure(root: URL, rate: Double?, login: Bool) {
        state.root = root
        state.volume = Hardware.volume(root)
        state.rate = rate
        save()
        if login { setLogin(true) }
        tick()
    }
    func setLogin(_ enabled:Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch { message = "Login item: " + error.localizedDescription }
    }
    func scan() async {
        guard let root = state.root, online else { return }
        let items = await Inventory.scan(root:root)
        for item in items {
            if let date = item.lastUsed { state.recordDay(date,key:item.path); state.observed[item.path] = max(state.observed[item.path] ?? .distantPast,date) }
        }
        external = items.filter { item in
            !state.models.contains { model in
                let path = model.folder.path
                return item.path == path || item.path.hasPrefix(path + "/")
            }
        }.map { item in var copy = item; copy.lastUsed = state.observed[item.path]; return copy }
        for i in state.models.indices {
            let path = state.models[i].folder.path
            let matches = items.filter { $0.path == path || $0.path.hasPrefix(path + "/") }
            let key = state.models[i].id
            modelParts[key] = matches.flatMap(\.parts)
            for date in matches.compactMap(\.lastUsed) { state.recordDay(date,key:key.uuidString) }
            if let used = matches.compactMap(\.lastUsed).max(),
               used > (state.models[i].lastUsed ?? .distantPast) {
                state.models[i].lastUsed = used
            }
        }
        save()
    }
    func check() {
        guard !checking, online, fatal.isEmpty else { return }
        checking = true
        Task {
            defer { checking = false; refreshHot() }
            await scan()
            var failed = false
            let token = Credentials.read()
            for model in state.models where !model.archived && model.release.civit == nil {
                do {
                    let result = try await Updates.newer(model.release,token:token)
                    guard let i = state.models.firstIndex(where: { $0.id == model.id && $0.release == model.release && !$0.archived }) else { continue }
                    state.models[i].update = result.flatMap { r in state.models.contains { $0.release == r } ? nil : r }
                    state.models[i].note = nil
                    state.models[i].checked = true
                } catch {
                    failed = true
                    if let i = state.models.firstIndex(where: { $0.id == model.id }) {
                        state.models[i].note = error.localizedDescription
                    }
                }
            }
            if failed { retryAfter = Date().addingTimeInterval(3600); message = "Some releases could not be verified. See Library." }
            else { state.lastCheck = Date(); retryAfter = .distantPast }
            state.jobs += Scheduler.automaticJobs(state)
            save()
            if !paused { runQueue() }
        }
    }
    func queueCivit(_ releases:[Release]) {
        do {
            try state.queueCivit(releases,available:available)
            save()
            if !paused { runQueue() }
        } catch { message = error.localizedDescription }
    }
    func enqueue(_ release: Release, replacing: UUID? = nil) {
        guard !state.jobs.contains(where: { $0.release == release }),
              !state.models.contains(where: { $0.release == release }) else {
            message = "This version is already installed or queued."
            return
        }
        state.jobs.append(Job(release:release,replace:replacing))
        save()
        if !paused { runQueue() }
    }
    func pause() { paused = true; transfer?.cancel() }
    func runQueue() {
        guard progress == nil, let job = state.jobs.first, let root = state.root,
              online, fatal.isEmpty else { return }
        paused = false
        progress = 0
        transfer = Task { [self] in
            defer { progress = nil; transfer = nil; if !paused { runQueue() } }
            do {
                let token = Credentials.read(civit:job.release.civit != nil)
                let files:[Artifact]
                if let ref = job.release.civit {
                    files = [try ref.artifact(bytes:job.release.bytes)]
                } else {
                    files = try await Catalog.files(job.release,token:token)
                }
                try Task.checkCancellation()
                let previous = state.models.first { $0.id == job.replace && !$0.archived }
                guard online, job.replace == nil || previous != nil else { throw CocoaError(.fileNoSuchFile) }
                let destination = try Storage.installRoot(root,loRA:job.release.format == "LoRA")
                let target = previous?.folder ?? destination.appendingPathComponent(job.name,isDirectory:true)
                let folder: URL
                // A crash can occur after atomic activation but before the database commit.
                if (try? Storage.managed(target,in:destination)) != nil,
                   let data = try? Data(contentsOf:target.appendingPathComponent(Storage.receipt)),
                   (try? JSONDecoder().decode([Artifact].self,from:data)) == files {
                    folder = target
                } else {
                    folder = try await downloads.install(files:files,root:root,name:job.name,
                    replacing:previous?.folder,token:token,loRA:job.release.format == "LoRA") { [weak self] fraction in
                        Task { @MainActor [weak self] in
                            if self?.state.jobs.first?.id == job.id && self?.progress != nil {
                                self?.progress = fraction
                            }
                        }
                    }
                }
                state.models.removeAll { $0.id == job.replace }
                state.models.append(Installed(release:job.release,folder:folder))
                for i in state.models.indices where state.models[i].update == job.release {
                    state.models[i].update = nil
                }
                state.jobs.removeFirst()
                available = Hardware.free(root)
                save()
                await scan()
            } catch {
                if !paused { message = "Transfer paused. " + error.localizedDescription }
                paused = true
            }
        }
    }
    func manage(_ item: Installed, delete: Bool = false) {
        guard let root = state.root, online, progress == nil, !checking,
              !state.jobs.contains(where: { $0.replace == item.id }),
              let i = state.models.firstIndex(where: { $0.id == item.id }) else {
            message = "Reconnect the volume and finish pending transfers or checks first."
            return
        }
        do {
            let parent = item.archived ? item.folder.deletingLastPathComponent().deletingLastPathComponent() : item.folder.deletingLastPathComponent()
            let nested = item.release.format == "LoRA" && parent.standardizedFileURL.path == root.appendingPathComponent("loras").standardizedFileURL.path
            let root = try Storage.installRoot(root,loRA:nested)
            if delete {
                try Storage.delete(item.folder,root:root)
                state.models.remove(at:i)
            } else {
                state.models[i].folder = try item.archived ? Storage.restore(item.folder,root:root) : Storage.archive(item.folder,root:root)
                state.models[i].archived.toggle()
            }
            available = Hardware.free(root)
            save()
        } catch { message = error.localizedDescription }
    }
}
