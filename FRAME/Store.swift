import Foundation
import AppKit

/// Persistent library store. v0.2.5 uses a Codable JSON file in Application
/// Support (portable, easy to inspect and export). The store is kept behind
/// this type so a SQLite implementation can replace it later without
/// changing the views.
@MainActor
final class LibraryStore: ObservableObject {
    @Published var data = LibraryData()
    @Published var isWorking = false
    /// Clips being re-analyzed right now. Their Review row stays in
    /// place and shows a spinner instead of disappearing/flickering.
    @Published var analyzingClipIDs: Set<UUID> = []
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
        } else {
            // Never silently overwrite an unreadable library: keep it
            // aside so the data can be recovered by hand.
            let backup = supportDirectory
                .appendingPathComponent("library-unreadable.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.copyItem(at: storeURL, to: backup)
            statusMessage = "Library file could not be read; a copy was kept as library-unreadable.json."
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
        guard !accessedURLs.contains(where: { $0.path == url.path }) else { return }
        if url.startAccessingSecurityScopedResource() {
            accessedURLs.append(url)
        }
    }

    func refreshAINote() {
        aiNote = AIAnalyzer.unavailableReason()
    }

    private func bookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: .withSecurityScope,
                              includingResourceValuesForKeys: nil,
                              relativeTo: nil)
    }

    private func resolveAllAccess() {
        for folder in data.folders + data.grantedFolders {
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
        guard !isWorking else {
            statusMessage = "Busy analyzing. Add clips when it finishes."
            return
        }
        cancelRequested = false
        isWorking = true
        defer { isWorking = false }
        var added = 0
        for url in urls {
            if cancelRequested { break }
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
        if let index = data.folders.firstIndex(where: { $0.path == url.path }) {
            // Re-adding a known folder is a fresh grant: refresh the
            // bookmark so access survives relaunch.
            data.folders[index].bookmarkData = bookmark(for: url)
            data.folders[index].isAvailable = true
            return data.folders[index]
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
        if let index = data.clips.firstIndex(where: { $0.path == url.path }) {
            if let folderID { data.clips[index].folderID = folderID }
            if data.clips[index].bookmarkData == nil, folderID == nil {
                data.clips[index].bookmarkData = bookmark(for: url)
            }
            data.clips[index].isAvailable = true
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
        for index in data.clips.indices
        where data.clips[index].folderID == folder.id {
            data.clips[index].folderID = nil
        }
        save()
        statusMessage = "Folder removed from FRAME. Clips already in the library stay, and your files were not touched."
    }

    /// Removes a clip from the library only. The actual file on disk is
    /// never touched. Its rename history goes too, so Undo cannot act on
    /// a clip that is no longer in the library.
    func removeClip(clipID: UUID) {
        removeClips(clipIDs: [clipID])
    }

    func removeClips(clipIDs: [UUID]) {
        let ids = Set(clipIDs)
        guard !ids.isEmpty else { return }
        for clip in data.clips where ids.contains(clip.id) {
            if let thumb = thumbnailURL(for: clip) {
                try? FileManager.default.removeItem(at: thumb)
            }
        }
        let before = data.clips.count
        data.clips.removeAll { ids.contains($0.id) }
        data.renames.removeAll { ids.contains($0.clipID) }
        let removed = before - data.clips.count
        guard removed > 0 else { return }
        save()
        statusMessage = removed == 1
            ? "Removed from library. The file itself was not touched."
            : "Removed \(removed) clips from library. The files themselves were not touched."
    }

    // MARK: - Organize

    func organizeNow() async {
        guard !isWorking else { return }
        // Re-scan known folders for new clips. This is manual only;
        // Auto Organize is OFF and no monitoring runs in v0.2.5.
        for folder in data.folders where folder.isAvailable {
            scan(folder: folder)
        }
        refreshAvailability()
        aiNote = AIAnalyzer.unavailableReason()

        // Pending = never analyzed / changed / failed, PLUS clips that
        // only ever got basic naming (v0.1.0) when AI is now ready.
        // Already AI-analyzed unchanged clips stay skipped (incremental).
        let aiReady = AIAnalyzer.isReady
        let pendingIDs = data.clips
            .filter { $0.isPendingOrganize(aiReady: aiReady) }
            .map { $0.id }
        let skipped = data.clips.count - pendingIDs.count
        await runAnalysis(ids: pendingIDs, skipped: skipped, depth: .standard)
    }

    /// Re-runs analysis on clips that never got real AI naming.
    /// With includeAlreadyAI, re-runs on every available clip.
    func reanalyzeAll(includeAlreadyAI: Bool = false) async {
        guard !isWorking else { return }
        refreshAvailability()
        aiNote = AIAnalyzer.unavailableReason()
        let ids = data.clips
            .filter { clip in
                guard clip.isAvailable else { return false }
                if includeAlreadyAI { return true }
                return clip.needsAIAnalysis && clip.status != .renamed
            }
            .map { $0.id }
        guard !ids.isEmpty else {
            statusMessage = includeAlreadyAI
                ? "No available clips to re-analyze."
                : "Every clip already has AI naming. Nothing to re-analyze."
            return
        }
        await runAnalysis(ids: ids, skipped: data.clips.count - ids.count, depth: .deep)
    }

    private func runAnalysis(ids: [UUID], skipped: Int,
                             depth: AnalysisDepth) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        cancelRequested = false

        var processed = 0
        var aiUsed = 0
        var aiFailed = 0
        for (offset, id) in ids.enumerated() {
            if cancelRequested {
                statusMessage = "Stopped. \(processed) clip(s) analyzed so far."
                save()
                return
            }
            statusMessage = depth == .deep
                ? "Re-analyzing clip \(offset + 1) of \(ids.count) with a deeper look (\(depth.frameCount) frames)..."
                : "Analyzing clip \(offset + 1) of \(ids.count)..."
            let outcome = await process(clipID: id, depth: depth)
            if outcome.usedAI { aiUsed += 1 }
            if outcome.aiFailed { aiFailed += 1 }
            processed += 1
            save()
        }
        let reviewCount = data.clips.filter { $0.status == .needsReview }.count
        var summary = processed == 0
            ? "Nothing new to analyze. \(reviewCount) waiting for your review."
            : "Done. Analyzed \(processed), skipped \(skipped). \(reviewCount) waiting for your review."
        if aiUsed > 0 { summary += " AI named \(aiUsed)." }
        if aiFailed > 0 { summary += " AI failed on \(aiFailed), basic naming used there." }
        statusMessage = summary
        save()
    }

    /// Re-runs analysis on an explicit selection (multi-select bulk
    /// action). Unavailable clips are skipped and counted as skipped.
    func reanalyze(clipIDs: [UUID]) async {
        guard !isWorking, !clipIDs.isEmpty else { return }
        refreshAvailability()
        aiNote = AIAnalyzer.unavailableReason()
        let wanted = Set(clipIDs)
        let ids = data.clips
            .filter { wanted.contains($0.id) && $0.isAvailable }
            .map { $0.id }
        guard !ids.isEmpty else {
            statusMessage = "Selected clips are unavailable. Nothing re-analyzed."
            return
        }
        await runAnalysis(ids: ids, skipped: clipIDs.count - ids.count, depth: .deep)
    }

    func cancelOrganize() {
        cancelRequested = true
        statusMessage = "Stopping after the current step..."
    }

    func reanalyze(clipID: UUID) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        // Keep status untouched: the row stays exactly where it is
        // in Review with an in-place spinner, no flicker/refresh.
        analyzingClipIDs.insert(clipID)
        defer { analyzingClipIDs.remove(clipID) }
        _ = await process(clipID: clipID, depth: .deep)
        save()
        if let clip = data.clips.first(where: { $0.id == clipID }),
           clip.status == .needsReview {
            statusMessage = "Re-analyzed with a deeper look (9 frames). Check the Review tab."
        } else if let clip = data.clips.first(where: { $0.id == clipID }),
                  let error = clip.errorMessage {
            statusMessage = error
        } else {
            statusMessage = "Re-analyze did not finish. Try Organize Now."
        }
    }

    @discardableResult
    private func process(clipID: UUID,
                         depth: AnalysisDepth) async -> (usedAI: Bool, aiFailed: Bool) {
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
            let frames = Analyzer.sampleFrames(of: url, duration: meta.duration,
                                               depth: depth)
            guard !frames.isEmpty else { return nil }
            var analysis = Analyzer.analyze(frames: frames)
            // Real AI naming: frames as one contact sheet, on-device
            // (4 standard, 9 on a deeper re-analyze).
            // One clip at a time; failure falls back to Vision per clip.
            if useAI, let sheet = Analyzer.contactSheet(frames: frames) {
                do {
                    var ai = try await AIAnalyzer.analyze(
                        contactSheet: sheet, frameCount: frames.count)
                    // Low confidence or self-contradicting fields:
                    // automatically look deeper (9 frames across the
                    // whole clip) before this reaches Review, and
                    // keep whichever look the model trusts more.
                    if ai.confidence < 0.6, depth == .standard {
                        let deepFrames = Analyzer.sampleFrames(
                            of: url, duration: meta.duration, depth: .deep)
                        if deepFrames.count > frames.count,
                           let deepSheet = Analyzer.contactSheet(frames: deepFrames),
                           let deepAI = try? await AIAnalyzer.analyze(
                               contactSheet: deepSheet,
                               frameCount: deepFrames.count),
                           deepAI.confidence >= ai.confidence {
                            ai = deepAI
                        }
                    }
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

    // MARK: - Folder permission for renaming (sandbox)

    /// True for sandbox/permission failures when renaming a file whose
    /// parent folder FRAME has no access to (clip added as a single file).
    private func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && [257, 513].contains(ns.code) {
            return true
        }
        if ns.domain == NSPOSIXErrorDomain && [1, 13].contains(ns.code) {
            return true
        }
        return ns.localizedDescription.lowercased().contains("permission")
    }

    /// Begins access to any known folder (imported or previously granted)
    /// that contains the file, so rename/undo can write inside it.
    private func ensureAccessForParent(of fileURL: URL) {
        let parentPath = fileURL.deletingLastPathComponent().path
        for folder in data.folders + data.grantedFolders
        where parentPath == folder.path || parentPath.hasPrefix(folder.path + "/") {
            if let bookmark = folder.bookmarkData, let url = resolve(bookmark) {
                beginAccess(url)
            }
        }
    }

    /// Asks the user to grant access to the clip's containing folder.
    /// Returns true when access was granted (bookmark stored for next
    /// time, so this is asked once per folder).
    private func requestFolderAccess(for fileURL: URL) -> Bool {
        let parent = fileURL.deletingLastPathComponent()
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = parent
        panel.prompt = "Grant Access"
        panel.message = "FRAME needs permission to rename files inside the "
            + "\"\(parent.lastPathComponent)\" folder. Select that folder "
            + "and click Grant Access. Your files stay where they are."
        guard panel.runModal() == .OK, let chosen = panel.url else {
            return false
        }
        beginAccess(chosen)
        if !data.grantedFolders.contains(where: { $0.path == chosen.path })
            && !data.folders.contains(where: { $0.path == chosen.path }) {
            data.grantedFolders.append(FolderSource(
                name: chosen.lastPathComponent,
                path: chosen.path,
                bookmarkData: bookmark(for: chosen)))
            save()
        }
        return true
    }

    /// Runs a rename; on a permission failure, asks for folder access
    /// once and retries. Throws a plain message if the user cancels.
    private func renameWithPermissionRetry(
        fileURL: URL,
        attempt: () throws -> URL
    ) throws -> URL {
        ensureAccessForParent(of: fileURL)
        do {
            return try attempt()
        } catch {
            guard isPermissionError(error) else { throw error }
            guard requestFolderAccess(for: fileURL) else {
                let folderName = fileURL.deletingLastPathComponent().lastPathComponent
                throw RenameError.permissionDenied(folder: folderName)
            }
            ensureAccessForParent(of: fileURL)
            return try attempt()
        }
    }

    // MARK: - Review actions

    /// Approves one clip. Returns the new filename on success.
    /// Shared by single Approve and bulk Approve All/Selected, so
    /// collision safety and the folder-permission grant behave
    /// identically however many clips are approved at once.
    @discardableResult
    private func approveOne(clipID: UUID,
                            editedName: String) -> Result<String, Error> {
        guard let index = data.clips.firstIndex(where: { $0.id == clipID }) else {
            return .failure(RenameError.clipNotFound)
        }
        var clip = data.clips[index]
        let desired = editedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desired.isEmpty else {
            return .failure(RenameError.emptyName)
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
            let newURL = try renameWithPermissionRetry(fileURL: oldURL) {
                try RenameService.safeRename(source: oldURL,
                                             desiredFilename: finalDesired)
            }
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
            return .success(newURL.lastPathComponent)
        } catch {
            data.clips[index].errorMessage = error.localizedDescription
            return .failure(error)
        }
    }

    func approve(clipID: UUID, editedName: String) {
        switch approveOne(clipID: clipID, editedName: editedName) {
        case .success(let newName):
            save()
            statusMessage = "Renamed to \(newName)"
        case .failure(let error):
            save()
            statusMessage = error.localizedDescription
        }
    }

    /// Bulk approve (Review: Approve All / Approve Selected). Uses
    /// each row's edited name when given, otherwise the suggestion.
    /// Clips not waiting for review, unavailable, or with an empty
    /// name are skipped and counted; failures keep their error on
    /// the clip and stay in Review. The folder-permission grant is
    /// asked once per folder (the grant is stored and reused).
    func approveMany(clipIDs: [UUID], editedNames: [UUID: String]) {
        guard !isWorking else { return }
        refreshAvailability()
        var approved = 0
        var skipped = 0
        var failures: [String] = []
        for id in clipIDs {
            guard let clip = data.clips.first(where: { $0.id == id }),
                  clip.canApprove else {
                skipped += 1
                continue
            }
            let name = editedNames[id] ?? clip.proposedName ?? ""
            switch approveOne(clipID: id, editedName: name) {
            case .success:
                approved += 1
            case .failure(let error):
                failures.append(error.localizedDescription)
            }
        }
        save()
        if approved > 0 {
            var message = approved == 1
                ? "Approved and renamed 1 clip."
                : "Approved and renamed \(approved) clips."
            if skipped > 0 { message += " \(skipped) skipped." }
            if !failures.isEmpty {
                message += " \(failures.count) could not be renamed and stayed in Review."
            }
            statusMessage = message
        } else if let failure = failures.first {
            statusMessage = failure
        } else {
            statusMessage = "Nothing approved. Clips must be waiting in Review with a name."
        }
    }

    func cancel(clipID: UUID) {
        guard let index = data.clips.firstIndex(where: { $0.id == clipID }) else { return }
        data.clips[index].status = .cancelled
        data.clips[index].proposedName = nil
        save()
        statusMessage = "Skipped. The file was not renamed."
    }

    /// Renames clips back to their original filenames. Collision-safe:
    /// if the original name is taken, a _002-style suffix is used and
    /// nothing is overwritten. Only clips FRAME renamed (and whose
    /// file is present) are eligible; others are counted as skipped.
    func revertToOriginal(clipIDs: [UUID]) {
        guard !isWorking else { return }
        refreshAvailability()
        let wanted = Set(clipIDs)
        var reverted = 0
        var skipped = 0
        var failures: [String] = []
        for id in clipIDs where wanted.contains(id) {
            guard let index = data.clips.firstIndex(where: { $0.id == id }) else {
                skipped += 1
                continue
            }
            let clip = data.clips[index]
            guard clip.canRevertToOriginal, clip.isAvailable else {
                skipped += 1
                continue
            }
            do {
                let oldURL = clip.url
                let restored = try renameWithPermissionRetry(fileURL: oldURL) {
                    try RenameService.safeRename(
                        source: oldURL,
                        desiredFilename: clip.originalFilename)
                }
                // Earlier rename records for this clip are now spent,
                // so Undo acts on this revert, not a stale path.
                for recordIndex in data.renames.indices
                where data.renames[recordIndex].clipID == id {
                    data.renames[recordIndex].undone = true
                }
                data.renames.append(RenameRecord(
                    clipID: id,
                    oldPath: oldURL.path,
                    newPath: restored.path,
                    oldName: oldURL.lastPathComponent,
                    newName: restored.lastPathComponent
                ))
                if let i = data.clips.firstIndex(where: { $0.id == id }) {
                    data.clips[i].path = restored.path
                    data.clips[i].currentFilename = restored.lastPathComponent
                    // Keep the descriptive name searchable and visible
                    // as the suggestion; status .cancelled keeps the
                    // clip out of the Organize queue.
                    data.clips[i].proposedName = oldURL.lastPathComponent
                    data.clips[i].status = .cancelled
                    data.clips[i].errorMessage = nil
                    data.clips[i].isAvailable = true
                    if data.clips[i].bookmarkData != nil {
                        data.clips[i].bookmarkData = bookmark(for: restored)
                    }
                }
                reverted += 1
            } catch {
                failures.append(error.localizedDescription)
                if let i = data.clips.firstIndex(where: { $0.id == id }) {
                    data.clips[i].errorMessage = error.localizedDescription
                }
            }
        }
        save()
        if reverted > 0 {
            var message = reverted == 1
                ? "Reverted to the original name."
                : "Reverted \(reverted) clips to their original names."
            if skipped > 0 { message += " \(skipped) skipped (not renamed)." }
            if !failures.isEmpty { message += " \(failures.count) could not be reverted." }
            statusMessage = message
        } else if let failure = failures.first {
            statusMessage = failure
        } else {
            statusMessage = "Nothing to revert. Only clips FRAME renamed can go back to their original name."
        }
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
            let currentURL = URL(fileURLWithPath: record.newPath)
            let restored = try renameWithPermissionRetry(fileURL: currentURL) {
                try RenameService.renameBack(
                    current: currentURL,
                    originalFilename: record.oldName)
            }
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
