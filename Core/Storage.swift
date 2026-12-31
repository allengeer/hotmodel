import Foundation
import Darwin

struct TransferError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// All managed folders are direct children of the chosen library or its private archive.
/// Never walk symlinks or recursively remove an arbitrary folder from a model provider.
enum Storage {
    static let receipt = ".hotmodel-receipt.json"
    static let archiveName = ".hotmodel-archive"
    static let partialName = ".hotmodel-partials"
    private static let fm = FileManager.default

    static func validate(_ name: String) throws {
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"),
              !name.contains(":"), !name.contains("\\"), !name.contains("\0") else {
            throw TransferError("Unsafe file or folder name: \(name)")
        }
    }

    static func folder(_ url: URL) throws {
        guard url.isFileURL,
              try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory else {
            throw TransferError("Folder unavailable or unsafe: \(url.path)")
        }
    }

    static func child(_ parent: URL, _ name: String) throws -> URL {
        try folder(parent)
        let dir = parent.appendingPathComponent(name, isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        try folder(dir)
        return dir
    }

    static func installRoot(_ root:URL,loRA:Bool) throws -> URL {
        try loRA ? child(root,"loras") : root
    }

    static func regular(_ url: URL) throws {
        let attrs = try fm.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              (attrs[.referenceCount] as? NSNumber)?.intValue == 1 else {
            throw TransferError("Refusing linked or non-regular file: \(url.lastPathComponent)")
        }
    }

    static func managed(_ url: URL, in parent: URL) throws {
        try folder(parent)
        try validate(url.lastPathComponent)
        guard url.standardizedFileURL.deletingLastPathComponent().path == parent.standardizedFileURL.path else {
            throw TransferError("This folder is outside the managed library.")
        }
        try inspect(url)
    }

    private static func inspect(_ folderURL: URL) throws {
        try folder(folderURL)
        let manifest = folderURL.appendingPathComponent(receipt)
        try regular(manifest)
        let files = try JSONDecoder().decode([Artifact].self, from: Data(contentsOf: manifest))
        guard !files.isEmpty else { throw TransferError("Empty model receipt.") }
        var allowed: Set<String> = [receipt]
        for file in files {
            var path = ""
            for part in file.path.components(separatedBy: "/") {
                try validate(part)
                path += path.isEmpty ? part : "/" + part
                allowed.insert(path)
            }
        }
        func check(_ base: URL, _ prefix: String) throws {
            for item in try fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) {
                let relative = prefix + item.lastPathComponent
                guard allowed.contains(relative) || item.lastPathComponent == ".DS_Store" else {
                    throw TransferError("Additional files found in model folder. Review \(relative) before continuing.")
                }
                if try fm.attributesOfItem(atPath: item.path)[.type] as? FileAttributeType == .typeDirectory {
                    try check(item, relative + "/")
                } else {
                    try regular(item)
                }
            }
        }
        try check(folderURL, "")
    }

    /// Exclusive rename prevents a collision from overwriting a different installation.
    private static func move(_ url: URL, to destination: URL, swap: Bool = false) throws -> URL {
        let result = renamex_np(url.path, destination.path, UInt32(swap ? RENAME_SWAP : RENAME_EXCL))
        if result != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return destination
    }

    static func archive(_ folder: URL, root: URL) throws -> URL {
        try managed(folder, in: root)
        let archive = try child(root, archiveName)
        return try move(folder, to: archive.appendingPathComponent(folder.lastPathComponent))
    }

    static func restore(_ folder: URL, root: URL) throws -> URL {
        try self.folder(root)
        try managed(folder, in: root.appendingPathComponent(archiveName))
        return try move(folder, to: root.appendingPathComponent(folder.lastPathComponent))
    }

    static func delete(_ folder: URL, root: URL) throws {
        try self.folder(root)
        let archived = folder.deletingLastPathComponent().lastPathComponent == archiveName
        try managed(folder, in: archived ? root.appendingPathComponent(archiveName) : root)
        try fm.trashItem(at: folder, resultingItemURL: nil)
    }

    /// A single filesystem transaction places the verified model at its final URL.
    /// A crash either leaves the old version active or a cleanup journal beside it.
    static func activate(_ payload: URL, target: URL, root: URL, replace: Bool) throws -> URL {
        try validate(target.lastPathComponent)
        try inspect(payload)
        let job = payload.deletingLastPathComponent()
        if replace {
            try managed(target, in: root)
            let journal = job.appendingPathComponent("activation.json")
            let id = try payload.resourceValues(forKeys: [.fileResourceIdentifierKey])
            guard id.fileResourceIdentifier != nil,
                  let inode = try fm.attributesOfItem(atPath: payload.path)[.systemFileNumber] as? NSNumber else {
                throw TransferError("Cannot identify the staged folder.")
            }
            let record = Activation(name: target.lastPathComponent, inode: inode.uint64Value)
            try JSONEncoder().encode(record).write(to: journal, options: .atomic)
            _ = try move(payload, to: target, swap: true)
            try? finish(job, root: root)
        } else {
            _ = try move(payload, to: target)
            try? clearJob(job)
        }
        return target
    }

    private struct Activation: Codable { let name: String; let inode: UInt64 }

    private static func clearJob(_ job: URL) throws {
        for file in ["progress.json", "activation.json"] {
            let url = job.appendingPathComponent(file)
            if fm.fileExists(atPath: url.path) {
                try regular(url)
                try fm.removeItem(at: url)
            }
        }
        _ = rmdir(job.path)
    }

    private static func finish(_ job: URL, root: URL) throws {
        let marker = job.appendingPathComponent("activation.json")
        guard fm.fileExists(atPath: marker.path) else { return }
        try regular(marker)
        let record = try JSONDecoder().decode(Activation.self, from: Data(contentsOf: marker))
        try validate(record.name)
        let target = root.appendingPathComponent(record.name)
        let payload = job.appendingPathComponent("payload")
        try managed(target, in: root)
        let active = try fm.attributesOfItem(atPath: target.path)[.systemFileNumber] as? NSNumber
        if active?.uint64Value == record.inode {
            if fm.fileExists(atPath: payload.path) {
                try inspect(payload)
                try fm.removeItem(at: payload)
            }
            try clearJob(job)
        } else {
            // Swap never committed. Preserve the original and the downloaded bytes.
            try fm.removeItem(at: marker)
        }
    }

    static func recover(root: URL) throws {
        try folder(root)
        let staging = root.appendingPathComponent(partialName)
        guard fm.fileExists(atPath: staging.path) else { return }
        try folder(staging)
        for job in try fm.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)
            where job.lastPathComponent.count == 64 && job.lastPathComponent.allSatisfy(\.isHexDigit) {
            try folder(job)
            try finish(job, root: root)
        }
    }
}
