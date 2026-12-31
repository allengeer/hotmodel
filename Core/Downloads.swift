import Foundation
import CryptoKit
import Darwin

private extension Sequence where Element == UInt8 {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}

/// Bound the response before buffering. A server that ignores Range could otherwise
/// cause URLSession.data(for:) to hold an entire model in RAM.
private final class ChunkTransport: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private final class Pending {
        var bytes = Data()
        let limit: Int
        let continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>
        init(_ limit: Int, _ continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>) {
            self.limit = limit
            self.continuation = continuation
        }
    }
    private let lock = NSLock()
    private var pending = [Int: Pending]()

    func fetch(_ request: URLRequest, through session: URLSession, limit: Int) async throws -> (Data, HTTPURLResponse) {
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock { pending[task.taskIdentifier] = Pending(limit, continuation) }
                if Task.isCancelled {
                    finish(task, error: CancellationError())
                } else {
                    task.resume()
                }
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let accepted = lock.withLock {
            guard let item = pending[dataTask.taskIdentifier], data.count <= item.limit - item.bytes.count else {
                return false
            }
            item.bytes.append(data)
            return true
        }
        if !accepted {
            finish(dataTask, error: TransferError("The server sent more than the requested byte range."))
            dataTask.cancel()
        }
    }

    private func finish(_ task: URLSessionTask, error: Error?) {
        guard let item = lock.withLock({ pending.removeValue(forKey: task.taskIdentifier) }) else { return }
        if let error { item.continuation.resume(throwing: error) }
        else if let http = task.response as? HTTPURLResponse { item.continuation.resume(returning: (item.bytes, http)) }
        else { item.continuation.resume(throwing: URLError(.badServerResponse)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(task, error: error)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        guard request.url?.scheme == "https" else { completionHandler(nil); return }
        var next = request
        if next.url?.host != task.originalRequest?.url?.host || next.url?.port != task.originalRequest?.url?.port {
            next.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        next.setValue(task.originalRequest?.value(forHTTPHeaderField: "Range"), forHTTPHeaderField: "Range")
        completionHandler(next)
    }
}

actor Downloads {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    typealias Capacity = @Sendable (URL) throws -> Int64
    private let session: URLSession
    private let fetch: Fetch
    private let capacity: Capacity
    private let chunkSize: Int64
    private var running = false

    init(chunkSize: Int64 = 8 * 1024 * 1024, capacity: Capacity? = nil, fetch: Fetch? = nil) {
        self.chunkSize = max(1, chunkSize)
        self.capacity = capacity ?? { url in
            let attrs = try FileManager.default.attributesOfFileSystem(forPath: url.path)
            guard let free = attrs[.systemFreeSize] as? NSNumber else {
                throw TransferError("Could not measure free disk space.")
            }
            return free.int64Value
        }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        let transport = ChunkTransport()
        let session = URLSession(configuration: config, delegate: transport, delegateQueue: nil)
        self.session = session
        self.fetch = fetch ?? { request in
            try await transport.fetch(request, through: session, limit: Int(max(1, chunkSize)))
        }
    }

    deinit { session.invalidateAndCancel() }

    private func range(_ file: Artifact, offset: Int64, length: Int64, token: String?) async throws -> Data {
        var request = URLRequest(url: file.url)
        let end = offset + length - 1
        request.setValue("bytes=\(offset)-\(end)", forHTTPHeaderField: "Range")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if ["huggingface.co","civitai.com"].contains(file.url.host ?? ""), let token, !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        for attempt in 0...3 {
            try Task.checkCancellation()
            do {
                let (data, response) = try await fetch(request)
                let code = response.statusCode
                if file.url.host == "civitai.com", [401,403].contains(code) {
                    throw TransferError("Check Civitai access and your API key in Preferences.")
                }
                if code == 408 || code == 429 || (500...599).contains(code) {
                    throw URLError(.resourceUnavailable)
                }
                let whole = code == 200 && length == file.size && offset == 0
                let partial = code == 206 && response.value(forHTTPHeaderField: "Content-Range") ==
                    "bytes \(offset)-\(end)/\(file.size)"
                guard whole || partial, data.count == length else {
                    throw TransferError("Invalid range or changed file for \(file.path) (HTTP \(code)).")
                }
                return data
            } catch let error as URLError where attempt < 3 &&
                [.timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
                 .notConnectedToInternet, .resourceUnavailable].contains(error.code) {
                try await Task.sleep(nanoseconds: UInt64(1 << attempt) * 1_000_000_000)
            }
        }
        throw URLError(.resourceUnavailable)
    }

    private func space(_ bytes: Int64, on root: URL) throws {
        guard try capacity(root) - 64 * 1024 * 1024 >= bytes else {
            throw TransferError("Insufficient free space. Leave at least 64 MB free beyond the remaining download.")
        }
    }

    private func validate(_ files: [Artifact]) throws -> Int64 {
        var seen = Set<String>()
        var total: Int64 = 0
        for file in files {
            for part in file.path.components(separatedBy: "/") { try Storage.validate(part) }
            let digest = file.sha256.lowercased()
            let git = digest.hasPrefix("git-sha1:")
            let hex = git ? String(digest.dropFirst(9)) : digest
            guard file.url.scheme == "https", file.size >= 0, file.size < Int64.max - total,
                  seen.insert(file.path.precomposedStringWithCanonicalMapping.lowercased()).inserted,
                  hex.count == (git ? 40 : 64), hex.allSatisfy(\.isHexDigit) else {
                throw TransferError("Invalid file metadata or missing trusted checksum for \(file.path).")
            }
            total += file.size
        }
        guard total > 0 else { throw TransferError("The release has no downloadable content.") }
        return total
    }

    func install(files: [Artifact], root: URL, name: String, replacing: URL?, token: String?, loRA:Bool = false,
                 progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard !running else { throw TransferError("A transfer is already running.") }
        running = true
        defer { running = false }
        try Storage.validate(name)
        let total = try validate(files)
        let destination = try Storage.installRoot(root,loRA:loRA)
        let target = replacing ?? destination.appendingPathComponent(name, isDirectory: true)
        if let replacing {
            try Storage.managed(replacing, in: root)
        } else if FileManager.default.fileExists(atPath: target.path) {
            throw TransferError("A model with the requested name already exists.")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let receipt = try encoder.encode(files)
        let key = SHA256.hash(data: receipt + Data(target.lastPathComponent.utf8)).hexString
        let job = try Storage.child(Storage.child(root, Storage.partialName), key)
        let payload = try Storage.child(job, "payload")
        let checkpoint = job.appendingPathComponent("progress.json")
        var hashes = [String: [String]]()
        if FileManager.default.fileExists(atPath: checkpoint.path) {
            try Storage.regular(checkpoint)
            hashes = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: checkpoint))
        }
        var completed: Int64 = 0
        var remaining = total
        for file in files {
            let count = Int64(hashes[file.path]?.count ?? 0)
            if count <= file.size / chunkSize + 1 { remaining -= min(file.size, count * chunkSize) }
        }
        try space(remaining, on: root)
        for file in files {
            try Task.checkCancellation()
            let parts = file.path.components(separatedBy: "/")
            let parent = try parts.dropLast().reduce(payload) { try Storage.child($0, $1) }
            let url = parent.appendingPathComponent(parts.last!)
            let fd = open(url.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK, 0o600)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? handle.close() }
            try Storage.regular(url)
            var offset: Int64 = 0
            var index = 0
            while offset < file.size {
                try Task.checkCancellation()
                let length = min(chunkSize, file.size - offset)
                if let saved = hashes[file.path], index < saved.count {
                    let local = try handle.read(upToCount: Int(length)) ?? Data()
                    if local.count == length && SHA256.hash(data: local).hexString == saved[index] {
                        offset += length
                        index += 1
                        progress(Double(completed + offset) / Double(total))
                        continue
                    }
                    hashes[file.path] = Array(saved.prefix(index))
                    try handle.truncate(atOffset: UInt64(offset))
                }
                try space(length, on: root)
                let bytes = try await range(file, offset: offset, length: length, token: token)
                try Task.checkCancellation()
                try space(length, on: root)
                try handle.seek(toOffset: UInt64(offset))
                try handle.write(contentsOf: bytes)
                try handle.synchronize()
                hashes[file.path, default: []].append(SHA256.hash(data: bytes).hexString)
                try encoder.encode(hashes).write(to: checkpoint, options: .atomic)
                offset += length
                index += 1
                progress(Double(completed + offset) / Double(total))
            }
            try handle.truncate(atOffset: UInt64(file.size))
            try handle.seek(toOffset: 0)
            // Verify the persisted bytes, including already-completed files on resume.
            let gitBlob = file.sha256.hasPrefix("git-sha1:")
            var sha = SHA256()
            var git = Insecure.SHA1()
            if gitBlob { git.update(data: Data("blob \(file.size)\0".utf8)) }
            while let data = try handle.read(upToCount: 4 * 1024 * 1024), !data.isEmpty {
                try Task.checkCancellation()
                if gitBlob { git.update(data: data) } else { sha.update(data: data) }
            }
            let actual = gitBlob ? "git-sha1:" + git.finalize().hexString : sha.finalize().hexString
            guard actual == file.sha256.lowercased() else {
                hashes[file.path] = nil
                try encoder.encode(hashes).write(to: checkpoint, options: .atomic)
                try handle.truncate(atOffset: 0)
                throw TransferError("Checksum failed for \(file.path). The active model is unchanged.")
            }
            completed += file.size
        }
        try Task.checkCancellation()
        try receipt.write(to: payload.appendingPathComponent(Storage.receipt), options: .atomic)
        try Storage.folder(destination)
        return try Storage.activate(payload, target: target, root: destination, replace: replacing != nil)
    }
}
