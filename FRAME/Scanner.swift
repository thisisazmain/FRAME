import Foundation

enum Scanner {
    static let supportedExtensions: Set<String> = ["mp4", "mov", "m4v"]

    static func isSupported(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    /// Recursive scan. Returns supported video files only. Does not modify anything.
    static func videoFiles(in folder: URL) -> [URL] {
        var results: [URL] = []
        let keys: [URLResourceKey] = [.isRegularFileKey, .isHiddenKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return isSupported(folder) ? [folder] : []
        }
        for case let url as URL in enumerator {
            if isSupported(url) {
                results.append(url)
            }
        }
        return results.sorted { $0.path < $1.path }
    }

    /// A file is ready when it is non-empty and its size and modification
    /// time do not change over a short interval (i.e. it is not still copying).
    static func isStable(_ url: URL) async -> Bool {
        func snapshot() -> (Int64, Date?)? {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
                return nil
            }
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            return (size, attrs[.modificationDate] as? Date)
        }
        guard let first = snapshot(), first.0 > 0 else { return false }
        try? await Task.sleep(nanoseconds: 250_000_000)
        guard let second = snapshot() else { return false }
        return first.0 == second.0 && first.1 == second.1
    }
}
