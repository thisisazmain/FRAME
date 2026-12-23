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
