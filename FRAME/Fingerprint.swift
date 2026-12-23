import Foundation
import CryptoKit

enum Fingerprint {
    /// Sampled content fingerprint: file size plus SHA-256 of the head,
    /// middle and tail chunks. Fast on large files and stable across renames.
    static func sampledFingerprint(of url: URL) throws -> String {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let chunk: UInt64 = 64 * 1024
        var hasher = SHA256()
        hasher.update(data: Data("size:\(size);".utf8))

        let offsets: [UInt64]
        if size <= Int64(chunk) {
            offsets = [0]
        } else {
            offsets = [0, UInt64(size) / 2, UInt64(size) - chunk]
        }
        for offset in offsets {
            try handle.seek(toOffset: offset)
            let data = handle.readData(ofLength: Int(chunk))
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
