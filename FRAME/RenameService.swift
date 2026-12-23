import Foundation

enum RenameError: LocalizedError {
    case sourceMissing
    case destinationExists
    case invalidName
    case permissionDenied(folder: String)
    case emptyName
    case clipNotFound

    var errorDescription: String? {
        switch self {
        case .sourceMissing: return "The original file could not be found."
        case .destinationExists: return "A file with that name already exists. Nothing was overwritten."
        case .invalidName: return "That filename is not valid."
        case .emptyName: return "Name is empty. Nothing renamed."
        case .clipNotFound: return "That clip is no longer in the library."
        case .permissionDenied(let folder):
            return "Rename needs permission for the \"\(folder)\" folder. "
                + "Nothing was renamed. Approve again and grant access to that folder."
        }
    }
}

enum RenameService {
    /// Renames a file in place. Never overwrites: if the desired name is taken
    /// (case-insensitive), a deterministic _002, _003, ... suffix is used.
    /// Returns the final URL.
    static func safeRename(source: URL, desiredFilename: String) throws -> URL {
        guard !desiredFilename.isEmpty,
              !desiredFilename.contains("/"),
              desiredFilename != ".", desiredFilename != ".." else {
            throw RenameError.invalidName
        }
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else {
            throw RenameError.sourceMissing
        }
        if source.lastPathComponent == desiredFilename {
            return source
        }
        let directory = source.deletingLastPathComponent()
        let siblings = (try? fm.contentsOfDirectory(atPath: directory.path)) ?? []
        let others = Set(siblings.filter { $0 != source.lastPathComponent })
        let finalName = Naming.collisionFreeName(desired: desiredFilename, existing: others)
        let destination = directory.appendingPathComponent(finalName)
        guard !fm.fileExists(atPath: destination.path) else {
            throw RenameError.destinationExists
        }
        try fm.moveItem(at: source, to: destination)
        return destination
    }

    /// Undo helper: moves a file back to its original name, only if that name
    /// is free. Never overwrites.
    static func renameBack(current: URL, originalFilename: String) throws -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: current.path) else {
            throw RenameError.sourceMissing
        }
        let destination = current.deletingLastPathComponent()
            .appendingPathComponent(originalFilename)
        if destination.path == current.path { return current }
        guard !fm.fileExists(atPath: destination.path) else {
            throw RenameError.destinationExists
        }
        try fm.moveItem(at: current, to: destination)
        return destination
    }
}
