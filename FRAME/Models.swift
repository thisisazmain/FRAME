import Foundation

enum ClipStatus: String, Codable, CaseIterable {
    case discovered
    case needsReview
    case renamed
    case cancelled
    case failed
    case unavailable
    case stale
}

struct FolderSource: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var path: String
    var bookmarkData: Data?
    var isAvailable: Bool = true
    var lastScanAt: Date?
}

struct Clip: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var folderID: UUID?
    var path: String
    var bookmarkData: Data?
    var originalFilename: String
    var currentFilename: String
    var fileExtension: String
    var fileSize: Int64 = 0
    var modifiedAt: Date?
    var fingerprint: String?
    var duration: Double = 0
    var width: Int = 0
    var height: Int = 0
    var fps: Double = 0
    var category: String = "uncategorized"
    var tags: [String] = []
    var subject: String?
    var place: String?
    var shotType: String?
    var movement: String?
    var confidence: Double = 0
    var proposedName: String?
    var status: ClipStatus = .discovered
    var errorMessage: String?
    var thumbnailFilename: String?
    var analyzedAt: Date?
    var isAvailable: Bool = true
    // v0.2.0 AI fields. Optional/defaulted so v0.1.0 stores still load
    // (see the custom decoder below).
    var clipDescription: String?
    var action: String?
    var objects: [String] = []
    var aiAnalyzed: Bool = false

    var url: URL { URL(fileURLWithPath: path) }
    var originalStem: String {
        (originalFilename as NSString).deletingPathExtension
    }
    var isUnsure: Bool { confidence < 0.35 }

    /// True when this clip has never had real AI naming (for example it
    /// was processed by v0.1.0 basic naming, or AI was unavailable then).
    /// Such clips must not be skipped forever by Organize Now.
    var needsAIAnalysis: Bool { !aiAnalyzed }

    /// Whether Organize Now should analyze this clip. Cancelled means
    /// the user said skip — it must never loop back into the queue.
    /// Unavailable clips are never queued.
    /// True when this clip was renamed by FRAME and can go back to
    /// its original filename. Availability (file actually present)
    /// is checked again at revert time in the store.
    var canRevertToOriginal: Bool {
        status == .renamed
            && !originalFilename.isEmpty
            && currentFilename != originalFilename
    }

    /// Whether this clip can be approved in Review (single or bulk):
    /// waiting for review, file present, and a non-empty suggested name.
    var canApprove: Bool {
        status == .needsReview && isAvailable
            && !(proposedName ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func isPendingOrganize(aiReady: Bool) -> Bool {
        guard isAvailable else { return false }
        if [.discovered, .stale, .failed].contains(status) { return true }
        return aiReady && needsAIAnalysis && status == .needsReview
    }
}

struct RenameRecord: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var clipID: UUID
    var oldPath: String
    var newPath: String
    var oldName: String
    var newName: String
    var date: Date = Date()
    var undone: Bool = false
}

struct AppSettings: Codable, Equatable {
    var autoOrganizeEnabled: Bool = false
    var includeOriginalSuffix: Bool = true
    var reviewLowConfidence: Bool = true
}

struct LibraryData: Codable, Equatable {
    var folders: [FolderSource] = []
    var clips: [Clip] = []
    var renames: [RenameRecord] = []
    var settings: AppSettings = AppSettings()
    /// Folders the user granted access to so FRAME may rename clips
    /// inside them (sandbox). Added in v0.2.1; older stores decode with
    /// an empty list via the custom decoder below.
    var grantedFolders: [FolderSource] = []
}

// Backward-compatible decoding for LibraryData as well: synthesized
// Decodable would fail an older library.json missing newer keys.
extension LibraryData {
    private enum CodingKeys: String, CodingKey {
        case folders, clips, renames, settings, grantedFolders
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        folders = try c.decodeIfPresent([FolderSource].self, forKey: .folders) ?? []
        clips = try c.decodeIfPresent([Clip].self, forKey: .clips) ?? []
        renames = try c.decodeIfPresent([RenameRecord].self, forKey: .renames) ?? []
        settings = try c.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
        grantedFolders = try c.decodeIfPresent([FolderSource].self,
                                               forKey: .grantedFolders) ?? []
    }
}

// Backward-compatible decoding: synthesized Decodable ignores default
// values for missing keys, so a v0.1.0 library.json (without the v0.2.0
// AI fields) would fail to load. Decode every field with a fallback.
extension Clip {
    private enum CodingKeys: String, CodingKey {
        case id, folderID, path, bookmarkData, originalFilename
        case currentFilename, fileExtension, fileSize, modifiedAt
        case fingerprint, duration, width, height, fps, category, tags
        case subject, place, shotType, movement, confidence, proposedName
        case status, errorMessage, thumbnailFilename, analyzedAt
        case isAvailable, clipDescription, action, objects, aiAnalyzed
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        folderID = try c.decodeIfPresent(UUID.self, forKey: .folderID)
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        bookmarkData = try c.decodeIfPresent(Data.self, forKey: .bookmarkData)
        originalFilename = try c.decodeIfPresent(String.self, forKey: .originalFilename) ?? ""
        currentFilename = try c.decodeIfPresent(String.self, forKey: .currentFilename)
            ?? originalFilename
        fileExtension = try c.decodeIfPresent(String.self, forKey: .fileExtension) ?? ""
        fileSize = try c.decodeIfPresent(Int64.self, forKey: .fileSize) ?? 0
        modifiedAt = try c.decodeIfPresent(Date.self, forKey: .modifiedAt)
        fingerprint = try c.decodeIfPresent(String.self, forKey: .fingerprint)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 0
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 0
        fps = try c.decodeIfPresent(Double.self, forKey: .fps) ?? 0
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "uncategorized"
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        subject = try c.decodeIfPresent(String.self, forKey: .subject)
        place = try c.decodeIfPresent(String.self, forKey: .place)
        shotType = try c.decodeIfPresent(String.self, forKey: .shotType)
        movement = try c.decodeIfPresent(String.self, forKey: .movement)
        confidence = try c.decodeIfPresent(Double.self, forKey: .confidence) ?? 0
        proposedName = try c.decodeIfPresent(String.self, forKey: .proposedName)
        status = try c.decodeIfPresent(ClipStatus.self, forKey: .status) ?? .discovered
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
        thumbnailFilename = try c.decodeIfPresent(String.self, forKey: .thumbnailFilename)
        analyzedAt = try c.decodeIfPresent(Date.self, forKey: .analyzedAt)
        isAvailable = try c.decodeIfPresent(Bool.self, forKey: .isAvailable) ?? true
        clipDescription = try c.decodeIfPresent(String.self, forKey: .clipDescription)
        action = try c.decodeIfPresent(String.self, forKey: .action)
        objects = try c.decodeIfPresent([String].self, forKey: .objects) ?? []
        aiAnalyzed = try c.decodeIfPresent(Bool.self, forKey: .aiAnalyzed) ?? false
    }
}

// MARK: - Keyword search

/// Token-based clip search. The query is split into words; EVERY
/// word must match somewhere in the clip's fields (filename,
/// original/suggested name, category, shot, action, subject, place,
/// objects, tags, description), so "holding knife", "cutting knife"
/// and "potato knife" all find the right clip even though no single
/// field contains that exact phrase. Underscores count as spaces,
/// matching is case-insensitive, and a word matches partially
/// ("knif" finds "knife"). Score ranks better matches first:
/// exact word > word prefix > substring, plus a phrase bonus.
enum ClipSearch {
    static func tokens(in text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    static func searchableFields(of clip: Clip) -> [String] {
        [clip.currentFilename, clip.originalFilename,
         clip.proposedName ?? "", clip.category,
         clip.shotType ?? "", clip.movement ?? "",
         clip.action ?? "", clip.subject ?? "", clip.place ?? "",
         clip.clipDescription ?? ""]
            + clip.objects + clip.tags
    }

    /// nil when the clip does not match; higher is a better match.
    /// An empty query matches everything with score 0.
    static func score(clip: Clip, query: String) -> Int? {
        let queryTokens = tokens(in: query)
        if queryTokens.isEmpty { return 0 }
        let fields = searchableFields(of: clip)
        let words = fields.flatMap { tokens(in: $0) }
        let haystack = fields.joined(separator: " ").lowercased()
            .replacingOccurrences(of: "_", with: " ")
        var total = 0
        for token in queryTokens {
            if words.contains(token) {
                total += 3
            } else if words.contains(where: { $0.hasPrefix(token) }) {
                total += 2
            } else if haystack.contains(token) {
                total += 1
            } else {
                return nil
            }
        }
        // Exact phrase (e.g. a "holding knife" tag) ranks first.
        if queryTokens.count > 1,
           haystack.contains(queryTokens.joined(separator: " ")) {
            total += 5
        }
        return total
    }
}
