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

    func install(_ app:Coordinator) {
        guard !busy, let release = available else { return }
        busy = true
        status = "Verifying installer…"
        Task {
            defer { busy = false }
            do {
                guard let asset = try release.update(current:current) else { return }
                let file = try await Self.fetch(asset)
                guard app.progress == nil else { throw TransferError("Pause model downloads before updating.") }
                guard NSWorkspace.shared.open(file) else { throw TransferError("Could not open Installer.") }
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
