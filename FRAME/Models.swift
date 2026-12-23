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

    var url: URL { URL(fileURLWithPath: path) }
    var originalStem: String {
        (originalFilename as NSString).deletingPathExtension
    }
    var isUnsure: Bool { confidence < 0.35 }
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
}
