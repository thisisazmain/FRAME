import Foundation
import AppKit

/// Persistent library store. v0.2.0 uses a Codable JSON file in Application
/// Support (portable, easy to inspect and export). The store is kept behind
/// this type so a SQLite implementation can replace it later without
/// changing the views.
@MainActor
final class LibraryStore: ObservableObject {
    @Published var data = LibraryData()
    @Published var isWorking = false
    @Published var statusMessage = "Add clips or a folder, then press Organize Now."
    /// Plain reason AI naming is unavailable, nil when it is ready.
    @Published var aiNote: String? = AIAnalyzer.unavailableReason()
    private var cancelRequested = false

    private var accessedURLs: [URL] = []

    private var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("FRAME", isDirectory: true)
    }

    var thumbnailDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("FRAME/thumbnails", isDirectory: true)
    }

    private var storeURL: URL {
        supportDirectory.appendingPathComponent("library.json")
    }

    init() {
        load()
        resolveAllAccess()
        refreshAvailability()
    }

    // MARK: - Persistence

    private func load() {
        guard let raw = try? Data(contentsOf: storeURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(LibraryData.self, from: raw) {
            data = decoded
        }
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let raw = try? encoder.encode(data) else { return }
        try? FileManager.default.createDirectory(at: supportDirectory,
                                                 withIntermediateDirectories: true)
        try? raw.write(to: storeURL, options: .atomic)
    }

    // MARK: - Security-scoped access

    private func beginAccess(_ url: URL) {
        if url.startAccessingSecurityScopedResource() {
            accessedURLs.append(url)
        }
    }

    private func bookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: .withSecurityScope,
                              includingResourceValuesForKeys: nil,
                              relativeTo: nil)
    }

    private func resolveAllAccess() {
        for folder in data.folders {
            if let bookmark = folder.bookmarkData,
               let url = resolve(bookmark) {
                beginAccess(url)
            }
        }
        for clip in data.clips {
            if let bookmark = clip.bookmarkData,
               let url = resolve(bookmark) {
                beginAccess(url)
            }
        }
    }

    private func resolve(_ bookmark: Data) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark,
                        options: .withSecurityScope,
                        relativeTo: nil,
                        bookmarkDataIsStale: &stale)
    }

    func refreshAvailability() {
        for index in data.folders.indices {
            data.folders[index].isAvailable =
                FileManager.default.fileExists(atPath: data.folders[index].path)
        }
        for index in data.clips.indices {
            data.clips[index].isAvailable =
                FileManager.default.fileExists(atPath: data.clips[index].path)
        }
    }

    // MARK: - Import

    func addURLs(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        var added = 0
        for url in urls {
            beginAccess(url)
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path,
                                                        isDirectory: &isDirectory)
            guard exists else { continue }
            if isDirectory.boolValue {
                let folder = ensureFolder(url)
                added += scan(folder: folder)
            } else if Scanner.isSupported(url) {
                if addClipFile(url, folderID: nil) { added += 1 }
            }
        }
        refreshAvailability()
        save()
        statusMessage = added > 0
            ? "Added \(added) clip(s). Press Organize Now to analyze them."
            : "No new video clips found there."
    }

    private func ensureFolder(_ url: URL) -> FolderSource {
        if let existing = data.folders.first(where: { $0.path == url.path }) {
            return existing
        }
        let folder = FolderSource(name: url.lastPathComponent,
                                  path: url.path,
                                  bookmarkData: bookmark(for: url))
        data.folders.append(folder)
        return folder
    }

    @discardableResult
    private func scan(folder: FolderSource) -> Int {
        let folderURL = URL(fileURLWithPath: folder.path)
        var added = 0
        for file in Scanner.videoFiles(in: folderURL) {
            if addClipFile(file, folderID: folder.id) { added += 1 }
        }
        if let index = data.folders.firstIndex(where: { $0.id == folder.id }) {
            data.folders[index].lastScanAt = Date()
            data.folders[index].isAvailable =
                FileManager.default.fileExists(atPath: folder.path)
        }
        return added
    }

    /// Adds a clip record, or reconciles an existing one. Identity is the
    /// sampled fingerprint, so a file renamed outside FRAME is recognized.
    @discardableResult
    private func addClipFile(_ url: URL, folderID: UUID?) -> Bool {
        if data.clips.contains(where: { $0.path == url.path }) {
            return false
        }
        let fingerprint = try? Fingerprint.sampledFingerprint(of: url)
        if let fingerprint,
           let index = data.clips.firstIndex(where: {
               $0.fingerprint == fingerprint &&
               !FileManager.default.fileExists(atPath: $0.path)
           }) {
            // Same content, old path gone: this is the same clip, renamed/moved.
            data.clips[index].path = url.path
            data.clips[index].currentFilename = url.lastPathComponent
            data.clips[index].isAvailable = true
            return false
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let clip = Clip(
            folderID: folderID,
            path: url.path,
            bookmarkData: folderID == nil ? bookmark(for: url) : nil,
            originalFilename: url.lastPathComponent,
            currentFilename: url.lastPathComponent,
            fileExtension: url.pathExtension,
            fileSize: (attrs?[.size] as? NSNumber)?.int64Value ?? 0,
            modifiedAt: attrs?[.modificationDate] as? Date,
            fingerprint: fingerprint
        )
        data.clips.append(clip)
        return true
    }

    func removeFolder(_ folder: FolderSource) {
        data.folders.removeAll { $0.id == folder.id }
        save()
        statusMessage = "Folder removed from FRAME. Your files were not touched."
    }

    // MARK: - Organize

    func organizeNow() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }

        cancelRequested = false
        aiNote = AIAnalyzer.unavailableReason()
        // Re-scan known folders for new clips. This is manual only;
        // Auto Organize is OFF and no monitoring runs in v0.2.0.
        for folder in data.folders where folder.isAvailable {
            scan(folder: folder)
        }
        refreshAvailability()

        var processed = 0
        var skipped = 0
        let pendingIDs = data.clips
            .filter { [.discovered, .stale, .failed].contains($0.status) }
            .map { $0.id }
        skipped = data.clips.count - pendingIDs.count

        var aiUsed = 0
        var aiFailed = 0
        for (offset, id) in pendingIDs.enumerated() {
            if cancelRequested {
                statusMessage = "Stopped. \(processed) clip(s) analyzed so far."
                save()
                return
            }
            statusMessage = "Analyzing clip \(offset + 1) of \(pendingIDs.count)..."
            let outcome = await process(clipID: id)
            if outcome.usedAI { aiUsed += 1 }
            if outcome.aiFailed { aiFailed += 1 }
            processed += 1
            save()
        }
        let reviewCount = data.clips.filter { $0.status == .needsReview }.count
        var summary = "Done. Analyzed \(processed), skipped \(skipped) already processed. \(reviewCount) waiting for your review."
        if aiUsed > 0 { summary += " AI named \(aiUsed)." }
        if aiFailed > 0 { summary += " AI failed on \(aiFailed), basic naming used there." }
        statusMessage = summary
        save()
    }

    func cancelOrganize() {
        cancelRequested = true
        statusMessage = "Stopping after the current clip..."
    }

    func reanalyze(clipID: UUID) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        if let index = data.clips.firstIndex(where: { $0.id == clipID }) {
            data.clips[index].status = .discovered
        }
        _ = await process(clipID: clipID)
        save()
        statusMessage = "Re-analyzed. Check the Review tab."
    }

    @discardableResult
    private func process(clipID: UUID) async -> (usedAI: Bool, aiFailed: Bool) {
        guard let index = data.clips.firstIndex(where: { $0.id == clipID }) else {
            return (false, false)
        }
        let url = data.clips[index].url
        guard FileManager.default.fileExists(atPath: url.path) else {
            data.clips[index].isAvailable = false
            return (false, false)
        }
        guard await Scanner.isStable(url) else {
            data.clips[index].status = .failed
            data.clips[index].errorMessage = "File is still copying or empty. Try Organize Now again."
            return (false, false)
        }

        // Changed content under the same path becomes stale and is re-analyzed.
        let newFingerprint = try? Fingerprint.sampledFingerprint(of: url)
        let meta = await Analyzer.metadata(of: url)
        let thumbDir = thumbnailDirectory
        let clipIDForThumb = clipID
        let useAI = AIAnalyzer.isReady
        let outcome = await Task.detached(priority: .userInitiated) { () -> (AnalysisResult, String?)? in
            let frames = Analyzer.sampleFrames(of: url, duration: meta.duration)
            guard !frames.isEmpty else { return nil }
            var analysis = Analyzer.analyze(frames: frames)
            // Real AI naming: 4 frames as one contact sheet, on-device.
            // One clip at a time; failure falls back to Vision per clip.
            if useAI, let sheet = Analyzer.contactSheet(frames: frames) {
                do {
                    let ai = try await AIAnalyzer.analyze(contactSheet: sheet)
                    analysis.category = ai.category
                    analysis.tags = ai.tags
                    analysis.subject = ai.subject
                    analysis.place = ai.place
                    analysis.shotType = ai.shotAngle
                    analysis.confidence = ai.confidence
                    analysis.action = ai.action
                    analysis.objects = ai.objects
                    analysis.clipDescription = ai.clipDescription
                    analysis.usedAI = true
                } catch {
                    analysis.aiError = error.localizedDescription
                }
            }
            var thumb: String? = nil
            if let first = frames.first {
                thumb = Analyzer.saveThumbnail(frame: first, clipID: clipIDForThumb,
                                               cacheDirectory: thumbDir)
            }
            return (analysis, thumb)
        }.value
        guard let (analysis, thumbnailName) = outcome else {
            if let i = data.clips.firstIndex(where: { $0.id == clipID }) {
                data.clips[i].status = .failed
                data.clips[i].errorMessage = "Could not read frames from this clip. Format may be unsupported."
            }
            return (false, false)
        }
        guard let index = data.clips.firstIndex(where: { $0.id == clipID }) else {
            return (false, false)
        }

        var clip = data.clips[index]
        clip.fingerprint = newFingerprint
        clip.duration = meta.duration
        clip.width = meta.width
        clip.height = meta.height
        clip.fps = meta.fps
        clip.category = analysis.category
        clip.tags = analysis.tags
        clip.subject = analysis.subject
        clip.place = analysis.place
        clip.shotType = analysis.shotType
        clip.movement = nil
        clip.confidence = analysis.confidence
        clip.action = analysis.action
        clip.objects = analysis.objects
        clip.clipDescription = analysis.clipDescription
        clip.aiAnalyzed = analysis.usedAI
        clip.analyzedAt = Date()
        clip.errorMessage = nil
        clip.thumbnailFilename = thumbnailName
        clip.isAvailable = true
        if analysis.usedAI {
            clip.proposedName = Naming.aiProposedName(
                shotAngle: clip.shotType,
                action: clip.action,
                objects: clip.objects,
                sequence: 1,
                originalStem: clip.originalStem,
                fileExtension: clip.fileExtension,
                includeOriginalSuffix: data.settings.includeOriginalSuffix
            )
        } else {
            clip.proposedName = Naming.proposedName(
                shot: clip.shotType,
                movement: clip.movement,
                subject: clip.subject,
                place: clip.place,
                sequence: 1,
                originalStem: clip.originalStem,
                fileExtension: clip.fileExtension,
                includeOriginalSuffix: data.settings.includeOriginalSuffix
            )
        }
        clip.status = .needsReview
        data.clips[index] = clip
        return (analysis.usedAI, analysis.aiError != nil)
    }

    // MARK: - Review actions

    func approve(clipID: UUID, editedName: String) {
        guard let index = data.clips.firstIndex(where: { $0.id == clipID }) else { return }
        var clip = data.clips[index]
        let desired = editedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desired.isEmpty else {
            statusMessage = "Name is empty. Nothing renamed."
            return
        }
        // Keep the original extension, whatever was typed.
        var finalDesired = desired
        let typedExt = (desired as NSString).pathExtension
        if typedExt.isEmpty {
            finalDesired = desired + "." + clip.fileExtension
        } else if typedExt.lowercased() != clip.fileExtension.lowercased() {
            finalDesired = (desired as NSString).deletingPathExtension + "." + clip.fileExtension
        }
        do {
            let oldURL = clip.url
            let newURL = try RenameService.safeRename(source: oldURL,
                                                      desiredFilename: finalDesired)
            data.renames.append(RenameRecord(
                clipID: clip.id,
                oldPath: oldURL.path,
                newPath: newURL.path,
                oldName: oldURL.lastPathComponent,
                newName: newURL.lastPathComponent
            ))
            clip.path = newURL.path
            clip.currentFilename = newURL.lastPathComponent
            clip.proposedName = nil
            clip.status = .renamed
            clip.errorMessage = nil
            data.clips[index] = clip
            save()
            statusMessage = "Renamed to \(newURL.lastPathComponent)"
        } catch {
            data.clips[index].errorMessage = error.localizedDescription
            statusMessage = error.localizedDescription
            save()
        }
    }

    func cancel(clipID: UUID) {
        guard let index = data.clips.firstIndex(where: { $0.id == clipID }) else { return }
        data.clips[index].status = .cancelled
        data.clips[index].proposedName = nil
        save()
        statusMessage = "Skipped. The file was not renamed."
    }

    var canUndo: Bool {
        data.renames.contains { !$0.undone }
    }

    func undoLastRename() {
        guard let recordIndex = data.renames.lastIndex(where: { !$0.undone }) else {
            statusMessage = "Nothing to undo."
            return
        }
        let record = data.renames[recordIndex]
        do {
            let restored = try RenameService.renameBack(
                current: URL(fileURLWithPath: record.newPath),
                originalFilename: record.oldName)
            data.renames[recordIndex].undone = true
            if let clipIndex = data.clips.firstIndex(where: { $0.id == record.clipID }) {
                data.clips[clipIndex].path = restored.path
                data.clips[clipIndex].currentFilename = restored.lastPathComponent
                data.clips[clipIndex].status = .cancelled
            }
            save()
            statusMessage = "Undone. Back to \(restored.lastPathComponent)"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    // MARK: - Settings / cache

    func updateSettings(_ settings: AppSettings) {
        data.settings = settings
        save()
    }

    func clearThumbnailCache() {
        try? FileManager.default.removeItem(at: thumbnailDirectory)
        for index in data.clips.indices {
            data.clips[index].thumbnailFilename = nil
        }
        save()
        statusMessage = "Thumbnail cache cleared. Clip data was kept."
    }

    func thumbnailURL(for clip: Clip) -> URL? {
        guard let name = clip.thumbnailFilename else { return nil }
        let url = thumbnailDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
