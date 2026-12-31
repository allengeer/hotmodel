import AppKit
import CryptoKit

struct GitHubRelease: Decodable, Sendable {
    struct Asset: Decodable, Sendable {
        let name: String
        let browser_download_url: URL
        let digest: String?
    }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    static func components(_ value: String) -> [Int]? {
        let raw = value.hasPrefix("v") ? String(value.dropFirst()) : value
        let parts = raw.split(separator:".",omittingEmptySubsequences:false)
        guard (2...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy({ $0.isASCII && $0.isNumber }) && Int($0) != nil }) else { return nil }
        return parts.compactMap { Int($0) } + (parts.count == 2 ? [0] : [])
    }

    func update(current:String) throws -> Asset? {
        guard !draft, !prerelease else { return nil }
        guard let local = Self.components(current), let remote = Self.components(tag_name) else {
            throw TransferError("Unrecognized release version.")
        }
        guard local.lexicographicallyPrecedes(remote) else { return nil }
        let expected = "https://github.com/allengeer/hotmodel/releases/download/\(tag_name)/HotModel.pkg"
        guard let pkg = assets.first(where: { $0.name == "HotModel.pkg" }),
              pkg.browser_download_url.absoluteString == expected,
              let digest = pkg.digest, digest.hasPrefix("sha256:"), digest.count == 71,
              digest.dropFirst(7).allSatisfy(\.isHexDigit) else {
            throw TransferError("The release is missing a verified HotModel installer.")
        }
        return pkg
    }
}

@MainActor final class AppUpdater: ObservableObject {
    @Published var status = ""
    @Published var available: GitHubRelease?
    @Published var busy = false
    private var nextCheck = Date.distantPast
    private let current = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""

    func check(manual:Bool = false, completion: (() -> Void)? = nil) {
        guard !busy, manual || Date() >= nextCheck else { return }
        busy = true
        nextCheck = Date().addingTimeInterval(86400)
        if manual { status = "Checking GitHub…" }
        Task {
            defer { busy = false; completion?() }
            do {
                let endpoint = URL(string:"https://api.github.com/repos/allengeer/hotmodel/releases/latest")!
                var request = URLRequest(url:endpoint,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
                request.setValue("HotModel/" + current,forHTTPHeaderField:"User-Agent")
                let (data,response) = try await URLSession.shared.data(for:request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw TransferError("GitHub release information unavailable.")
                }
                let release = try JSONDecoder().decode(GitHubRelease.self,from:data)
                available = try release.update(current:current) == nil ? nil : release
                status = available == nil && manual ? "HotModel \(current) is up to date." : ""
            } catch {
                nextCheck = Date().addingTimeInterval(3600)
                if manual { status = error.localizedDescription }
            }
        }
    }

    var usesHomebrew:Bool {
        ["/opt/homebrew","/usr/local"].contains { FileManager.default.fileExists(atPath:$0 + "/Caskroom/hotmodel/.metadata") }
    }

    func install(_ app:Coordinator) {
        guard !busy, let release = available, !usesHomebrew else { return }
        let target = Bundle.main.bundleURL
        guard target.lastPathComponent == "HotModel.app",
              FileManager.default.isWritableFile(atPath:target.deletingLastPathComponent().path) else {
            status = "The app folder is read-only. Move HotModel to a writable Applications folder."
            return
        }
        busy = true
        status = "Verifying installer…"
        Task {
            defer { busy = false }
            do {
                guard let asset = try release.update(current:current) else { return }
                let file = try await Self.fetch(asset)
                var retainOriginal = false
                defer {
                    if !retainOriginal { try? FileManager.default.removeItem(at:file.deletingLastPathComponent()) }
                }
                status = "Checking the new app…"
                let extracted = try await Task.detached {
                    try Self.extract(file,tag:release.tag_name)
                }.value
                guard app.progress == nil, !app.checking else { throw TransferError("Pause downloads and let model checks finish before updating.") }
                app.save()
                guard app.fatal.isEmpty else { throw TransferError(app.fatal) }
                let staged = try Self.stage(extracted,beside:target)
                defer {
                    if !retainOriginal { try? FileManager.default.removeItem(at:staged) }
                }
                try Self.swap(staged,target)
                retainOriginal = true
                do {
                    let config = NSWorkspace.OpenConfiguration()
                    config.createsNewApplicationInstance = true
                    _ = try await NSWorkspace.shared.openApplication(at:target,configuration:config)
                } catch {
                    do { try Self.swap(staged,target) }
                    catch { throw TransferError("Restart failed. The previous app is at " + staged.path) }
                    retainOriginal = false
                    throw error
                }
                retainOriginal = false
                try? FileManager.default.removeItem(at:staged)
                try? FileManager.default.removeItem(at:file.deletingLastPathComponent())
                NSApp.terminate(nil)
            } catch { status = error.localizedDescription }
        }
    }

    nonisolated static func fetch(_ asset:GitHubRelease.Asset) async throws -> URL {
        let (download,response) = try await URLSession.shared.download(from:asset.browser_download_url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https" else {
            throw TransferError("Installer download failed.")
        }
        let data = try Data(contentsOf:download,options:.mappedIfSafe)
        let digest = SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
        guard asset.digest == "sha256:" + digest else { throw TransferError("Installer checksum mismatch.") }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let file = dir.appendingPathComponent("HotModel.pkg")
        try fm.moveItem(at:download,to:file)
        do { try verify(file) } catch { try? fm.removeItem(at:dir); throw error }
        return file
    }

    nonisolated static func verify(_ file:URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath:"/usr/sbin/pkgutil")
        process.arguments = ["--check-signature",file.path]
        process.environment = ["LC_ALL":"C","LANG":"C"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let output = String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        process.waitUntilExit()
        let lines = output.components(separatedBy:.newlines).map { $0.trimmingCharacters(in:.whitespaces) }
        guard process.terminationStatus == 0,
              lines.contains("Status: signed by a developer certificate issued by Apple for distribution"),
              lines.contains("1. Developer ID Installer: Lone Star Observatories LLC (Z4XV8FPRJF)") else {
            throw TransferError("The installer could not be verified as signed by Lone Star Observatories.")
        }
    }
}

extension AppUpdater {
    nonisolated static func extract(_ package:URL,tag:String) throws -> URL {
        let directory = package.deletingLastPathComponent().appendingPathComponent("expanded")
        let bundle = directory.appendingPathComponent("component.pkg/Payload/HotModel.app")
        func run(_ executable:String,_ arguments:[String]) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath:executable)
            process.arguments = arguments
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw TransferError("Could not verify the update with " + executable + ".") }
        }
        try run("/usr/sbin/pkgutil",["--expand-full",package.path,directory.path])
        try run("/usr/bin/codesign",["--verify","--deep","--strict","-R=anchor apple generic and identifier \"codes.lonestar.hotmodel\" and certificate leaf[subject.OU] = \"Z4XV8FPRJF\"",bundle.path])
        try run("/usr/sbin/spctl",["--assess","--type","execute",bundle.path])
        guard let info = Bundle(url:bundle)?.infoDictionary,
              let version = info["CFBundleShortVersionString"] as? String, "v" + version == tag else {
            throw TransferError("The downloaded app does not match the release.")
        }
        return bundle
    }

    // Installer-owned directories cannot always be moved across parents by an admin.
    // Exchange siblings so the original stays in its parent until the restart succeeds.
    nonisolated static func stage(_ extracted:URL,beside target:URL) throws -> URL {
        let sibling = target.deletingLastPathComponent().appendingPathComponent(".HotModel-" + UUID().uuidString)
        try FileManager.default.moveItem(at:extracted,to:sibling)
        return sibling
    }

    // Atomic exchange leaves the original bundle available for rollback until launch succeeds.
    nonisolated static func swap(_ staged:URL,_ target:URL) throws {
        guard renamex_np(staged.path,target.path,UInt32(RENAME_SWAP)) == 0 else {
            throw TransferError("Could not exchange app bundles. " + String(cString:strerror(errno)))
        }
    }
}
