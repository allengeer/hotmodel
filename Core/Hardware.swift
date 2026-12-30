import Foundation
import Metal

enum Hardware {
    static let device = MTLCreateSystemDefaultDevice()
    static var budget: UInt64 {
        min(device?.recommendedMaxWorkingSetSize ?? 0, ProcessInfo.processInfo.physicalMemory * 2 / 3)
    }
    static func fit(_ release: Release, limit: UInt64 = budget) -> Bool? {
        guard limit > 0, release.bytes > 0, ["gguf","mlx","safetensors"].contains(release.format.lowercased()) else { return nil }
        return Double(release.bytes) * 1.35 < Double(limit)
    }
    static func hint(_ release: Release) -> String {
        guard let fits = fit(release) else { return "GPU fit unknown" }
        return fits ? "Likely fits GPU memory" : "May exceed GPU memory"
    }
    static func volume(_ url: URL) -> String? {
        try? url.resourceValues(forKeys:[.volumeUUIDStringKey]).volumeUUIDString
    }
    static func free(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey,.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? Int64(values?.volumeAvailableCapacity ?? 0)
    }
    static func benchmark(_ root: URL) throws -> Double {
        let url = root.appendingPathComponent(".hotmodel-bench-" + UUID().uuidString)
        let fd = open(url.path,O_RDWR | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw POSIXError(.EACCES) }
        defer { close(fd); try? FileManager.default.removeItem(at:url) }
        guard fcntl(fd,F_NOCACHE,1) == 0 else { throw POSIXError(.ENOTSUP) }
        let count = 1024 * 1024
        var block = [UInt8](repeating:0,count:count)
        for _ in 0..<64 {
            arc4random_buf(&block,count)
            guard write(fd,&block,count) == count else { throw POSIXError(.ENOSPC) }
        }
        guard fsync(fd) == 0, lseek(fd,0,SEEK_SET) == 0 else { throw POSIXError(.EIO) }
        let start = ProcessInfo.processInfo.systemUptime
        for _ in 0..<64 {
            guard read(fd,&block,count) == count else { throw POSIXError(.EIO) }
        }
        return Double(count * 64) / 1e6 / max(0.000001,ProcessInfo.processInfo.systemUptime - start)
    }
}

func sizeLabel(_ bytes:Int64) -> String {
    ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
}
