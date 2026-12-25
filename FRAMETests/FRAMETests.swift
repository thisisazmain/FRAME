import XCTest
@testable import FRAME

final class FRAMETests: XCTestCase {

    func testSanitize() {
        XCTAssertEqual(Naming.sanitize("Overhead Table! Coffee"), "overhead_table_coffee")
        XCTAssertEqual(Naming.sanitize("  --Hello__World-- "), "hello_world")
        XCTAssertEqual(Naming.sanitize("Café"), "cafe")
    }

    func testProposedNameOmitsUnknownAndKeepsOriginalSuffix() {
        let name = Naming.proposedName(
            shot: "overhead", movement: "unknown", subject: "table",
            place: nil, sequence: 1, originalStem: "C0001",
            fileExtension: "mp4", includeOriginalSuffix: true)
        XCTAssertEqual(name, "overhead_table_001__C0001.mp4")
    }

    func testProposedNameWithoutSuffixAndNoFields() {
        let name = Naming.proposedName(
            shot: nil, movement: nil, subject: nil, place: nil,
            sequence: 2, originalStem: "C0009", fileExtension: "MOV",
            includeOriginalSuffix: false)
        XCTAssertEqual(name, "clip_002.MOV")
    }

    func testCollisionSuffixIsDeterministicAndCaseInsensitive() {
        let existing: Set<String> = ["overhead_table_001__C0001.mp4",
                                     "overhead_table_001__C0001_002.mp4"]
        let result = Naming.collisionFreeName(
            desired: "Overhead_Table_001__C0001.MP4", existing: existing)
        XCTAssertEqual(result, "Overhead_Table_001__C0001_003.MP4")
    }

    func testAutoOrganizeDefaultsOff() {
        XCTAssertFalse(AppSettings().autoOrganizeEnabled)
        XCTAssertFalse(LibraryData().settings.autoOrganizeEnabled)
    }

    func testCategoryMapping() {
        XCTAssertEqual(CategoryMapper.category(for: ["coffee", "cup"]), "food")
        XCTAssertEqual(CategoryMapper.category(for: ["mountain", "sky"]), "nature")
        XCTAssertEqual(CategoryMapper.category(for: ["somethingelse"]), "other")
        XCTAssertEqual(CategoryMapper.shotType(for: ["aerial_view"]), "overhead")
        XCTAssertNil(CategoryMapper.shotType(for: ["coffee"]))
    }

    func testFingerprintStableAndChangesWithContent() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("clip.mp4")
        try Data(repeating: 7, count: 200_000).write(to: file)
        let first = try Fingerprint.sampledFingerprint(of: file)
        let second = try Fingerprint.sampledFingerprint(of: file)
        XCTAssertEqual(first, second)
        try Data(repeating: 9, count: 200_000).write(to: file)
        let changed = try Fingerprint.sampledFingerprint(of: file)
        XCTAssertNotEqual(first, changed)
    }

    func testSafeRenameNeverOverwrites() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("C0001.mp4")
        let existing = dir.appendingPathComponent("overhead_table_001__C0001.mp4")
        try Data([1]).write(to: source)
        try Data([2]).write(to: existing)
        let result = try RenameService.safeRename(
            source: source, desiredFilename: "overhead_table_001__C0001.mp4")
        XCTAssertEqual(result.lastPathComponent, "overhead_table_001__C0001_002.mp4")
        XCTAssertTrue(FileManager.default.fileExists(atPath: existing.path))
        XCTAssertEqual(try Data(contentsOf: existing), Data([2]))

        let restored = try RenameService.renameBack(current: result,
                                                    originalFilename: "C0001.mp4")
        XCTAssertEqual(restored.lastPathComponent, "C0001.mp4")
    }

    func testAIProposedNameFromFields() {
        // The proven example: side profile, working on laptop, drinking mug.
        let name = Naming.aiProposedName(
            shotAngle: "side_profile",
            action: "working_laptop_drinking",
            objects: ["laptop", "mug"],
            sequence: 1, originalStem: "C0781",
            fileExtension: "mp4", includeOriginalSuffix: true)
        XCTAssertEqual(name,
                       "side_profile_working_laptop_drinking_mug_001__C0781.mp4")
    }

    func testAIProposedNameOmitsUnknownAndDedupes() {
        let name = Naming.aiProposedName(
            shotAngle: "unknown",
            action: "Cutting Ginger!",
            objects: ["ginger", "knife", "unknown", ""],
            sequence: 3, originalStem: "C0780",
            fileExtension: "MP4", includeOriginalSuffix: false)
        XCTAssertEqual(name, "cutting_ginger_knife_003.MP4")
    }

    func testAIProposedNameEmptyFallsBackToClip() {
        let name = Naming.aiProposedName(
            shotAngle: nil, action: nil, objects: [],
            sequence: 1, originalStem: "C0001",
            fileExtension: "mov", includeOriginalSuffix: true)
        XCTAssertEqual(name, "clip_001__C0001.mov")
    }

    /// A v0.1.0 library.json has no AI fields; it must still decode.
    func testClipDecodesV010StoreWithoutAIFields() throws {
        let json = """
        {"id":"123E4567-E89B-12D3-A456-426614174000",
         "path":"/tmp/C0778.MP4","originalFilename":"C0778.MP4",
         "currentFilename":"C0778.MP4","fileExtension":"MP4",
         "category":"people","tags":["person"],"confidence":0.5,
         "status":"needsReview","isAvailable":true}
        """
        let clip = try JSONDecoder().decode(Clip.self, from: Data(json.utf8))
        XCTAssertEqual(clip.currentFilename, "C0778.MP4")
        XCTAssertEqual(clip.objects, [])
        XCTAssertNil(clip.action)
        XCTAssertNil(clip.clipDescription)
        XCTAssertFalse(clip.aiAnalyzed)
    }

    func testCategoriesIncludeVarietySet() {
        XCTAssertTrue(CategoryMapper.allCategories.contains("workspace"))
        XCTAssertTrue(CategoryMapper.allCategories.contains("other"))
        XCTAssertEqual(Set(CategoryMapper.allCategories).count,
                       CategoryMapper.allCategories.count)
    }

    func testNeedsAIAnalysisPredicate() {
        var clip = Clip(path: "/tmp/C0778.MP4",
                        originalFilename: "C0778.MP4",
                        currentFilename: "C0778.MP4",
                        fileExtension: "MP4")
        // Processed by v0.1.0 basic naming: must be re-analyzed, not skipped.
        clip.status = .needsReview
        clip.aiAnalyzed = false
        XCTAssertTrue(clip.needsAIAnalysis)
        clip.aiAnalyzed = true
        XCTAssertFalse(clip.needsAIAnalysis)
    }

    /// A v0.2.0 library.json has no grantedFolders key; it must still load.
    func testLibraryDataDecodesWithoutGrantedFolders() throws {
        let json = """
        {"folders":[],"clips":[],"renames":[],
         "settings":{"autoOrganizeEnabled":false,
                     "includeOriginalSuffix":true,
                     "reviewLowConfidence":true}}
        """
        let data = try JSONDecoder().decode(LibraryData.self, from: Data(json.utf8))
        XCTAssertEqual(data.grantedFolders, [])
        XCTAssertFalse(data.settings.autoOrganizeEnabled)
    }

    func testPermissionDeniedMessageIsPlain() {
        let message = RenameError.permissionDenied(folder: "Check")
            .errorDescription ?? ""
        XCTAssertTrue(message.contains("Check"))
        XCTAssertTrue(message.contains("Nothing was renamed"))
    }

    /// The exact v0.2.1 failure: "front, front, front, front, object,
    /// glasses, high" must become clean, specific, de-duplicated tags.
    func testSearchTagsDedupeAndDropGenericAndConfidence() {
        let tags = Naming.searchTags(
            modelTags: ["front", "front", "front", "front", "object",
                        "glasses", "high"],
            action: "holding_knife",
            objects: ["knife", "potato"],
            shotAngle: "front",
            place: nil)
        XCTAssertEqual(Set(tags).count, tags.count, "tags must be unique")
        XCTAssertFalse(tags.contains("object"))
        XCTAssertFalse(tags.contains("high"))
        XCTAssertEqual(tags.filter { $0 == "front" }.count, 1)
        XCTAssertTrue(tags.contains("knife"))
        XCTAssertTrue(tags.contains("potato"))
        XCTAssertTrue(tags.contains("holding knife"))
        XCTAssertTrue(tags.contains("glasses"))
    }

    func testSearchTagsIncludeActionObjectPhrases() {
        let tags = Naming.searchTags(
            modelTags: [], action: "cutting_potato",
            objects: ["potato", "knife"], shotAngle: "close_up",
            place: "kitchen")
        XCTAssertTrue(tags.contains("cutting potato"))
        XCTAssertTrue(tags.contains("knife"))
        XCTAssertTrue(tags.contains("close up"))
        XCTAssertTrue(tags.contains("kitchen"))
    }

    func testCleanObjectsAndActionDropGenericWords() {
        XCTAssertEqual(Naming.cleanObjects(["object", "knife", "knife",
                                            "potato knife", "person"]),
                       ["knife", "potato_knife"])
        XCTAssertEqual(Naming.cleanAction("holding_object",
                                          objects: ["knife"]),
                       "holding_knife")
        XCTAssertEqual(Naming.cleanAction("holding_object", objects: []),
                       "holding")
        XCTAssertNil(Naming.cleanAction("person", objects: []))
    }

    func testAIProposedNameNeverContainsGenericWords() {
        let name = Naming.aiProposedName(
            shotAngle: "front", action: "holding_object",
            objects: ["object", "knife"],
            sequence: 1, originalStem: "C0779",
            fileExtension: "MP4", includeOriginalSuffix: true)
        XCTAssertEqual(name, "front_holding_knife_001__C0779.MP4")
    }

    /// Cancelled clips must never loop back into Organize Now, and
    /// unavailable clips are never queued (v0.2.3 audit).
    func testPendingOrganizePredicate() {
        var clip = Clip(path: "/tmp/C0779.MP4",
                        originalFilename: "C0779.MP4",
                        currentFilename: "C0779.MP4",
                        fileExtension: "MP4")
        clip.status = .discovered
        XCTAssertTrue(clip.isPendingOrganize(aiReady: true))
        clip.status = .cancelled
        clip.aiAnalyzed = false
        XCTAssertFalse(clip.isPendingOrganize(aiReady: true))
        clip.status = .needsReview
        XCTAssertTrue(clip.isPendingOrganize(aiReady: true))
        XCTAssertFalse(clip.isPendingOrganize(aiReady: false))
        clip.aiAnalyzed = true
        XCTAssertFalse(clip.isPendingOrganize(aiReady: true))
        clip.status = .discovered
        clip.isAvailable = false
        XCTAssertFalse(clip.isPendingOrganize(aiReady: true))
    }

    // MARK: - v0.2.4 keyword search + revert

    private func knifeClip() -> Clip {
        var clip = Clip(
            path: "/tmp/side_profile_cutting_potato_knife_001__C0780.MP4",
            originalFilename: "C0780.MP4",
            currentFilename: "side_profile_cutting_potato_knife_001__C0780.MP4",
            fileExtension: "MP4")
        clip.category = "food"
        clip.shotType = "side_profile"
        clip.action = "cutting_potato"
        clip.subject = "hands"
        clip.place = "desk"
        clip.objects = ["knife", "potato"]
        clip.tags = ["knife", "potato", "cutting potato", "holding knife"]
        clip.clipDescription = "hands hold knife cutting potato on desk."
        clip.status = .renamed
        return clip
    }

    func testKeywordSearchUserExamples() {
        let clip = knifeClip()
        // Every word must match somewhere, not as one exact phrase.
        XCTAssertNotNil(ClipSearch.score(clip: clip, query: "holding knife"))
        XCTAssertNotNil(ClipSearch.score(clip: clip, query: "cutting knife"))
        XCTAssertNotNil(ClipSearch.score(clip: clip, query: "potato knife"))
        XCTAssertNotNil(ClipSearch.score(clip: clip, query: "knife"))
        XCTAssertNotNil(ClipSearch.score(clip: clip, query: "CUTTING_POTATO"))
        XCTAssertNotNil(ClipSearch.score(clip: clip, query: "side profile"))
        XCTAssertNotNil(ClipSearch.score(clip: clip, query: "food desk"))
        // Partial word matches.
        XCTAssertNotNil(ClipSearch.score(clip: clip, query: "knif"))
        // A word that appears nowhere excludes the clip.
        XCTAssertNil(ClipSearch.score(clip: clip, query: "holding mug"))
        XCTAssertNil(ClipSearch.score(clip: clip, query: "laptop"))
        // Empty query matches everything.
        XCTAssertEqual(ClipSearch.score(clip: clip, query: "  "), 0)
    }

    func testKeywordSearchRanking() {
        let clip = knifeClip()
        var other = Clip(path: "/tmp/front_typing_laptop_001__C0781.MP4",
                         originalFilename: "C0781.MP4",
                         currentFilename: "front_typing_laptop_001__C0781.MP4",
                         fileExtension: "MP4")
        other.objects = ["laptop"]
        other.tags = ["laptop", "typing laptop"]
        // Exact phrase tag outranks scattered token matches.
        let phrase = ClipSearch.score(clip: clip, query: "holding knife") ?? 0
        let scattered = ClipSearch.score(clip: clip, query: "desk knife") ?? 0
        XCTAssertGreaterThan(phrase, scattered)
        XCTAssertNil(ClipSearch.score(clip: other, query: "knife"))
    }

    func testRevertEligibility() {
        var clip = knifeClip()
        XCTAssertTrue(clip.canRevertToOriginal)
        clip.status = .needsReview
        XCTAssertFalse(clip.canRevertToOriginal)
        clip.status = .renamed
        clip.currentFilename = clip.originalFilename
        XCTAssertFalse(clip.canRevertToOriginal)
        clip.currentFilename = "renamed_001__C0780.MP4"
        clip.originalFilename = ""
        XCTAssertFalse(clip.canRevertToOriginal)
    }

    // MARK: - v0.2.5 bulk approve + deeper re-analyze

    func testApproveEligibility() {
        var clip = knifeClip()
        clip.status = .needsReview
        clip.proposedName = "side_profile_cutting_potato_knife_001__C0780.MP4"
        XCTAssertTrue(clip.canApprove)
        // Not waiting for review: bulk approve must skip it.
        clip.status = .renamed
        XCTAssertFalse(clip.canApprove)
        clip.status = .needsReview
        // Empty/blank suggestion: skip, never rename to nothing.
        clip.proposedName = "   "
        XCTAssertFalse(clip.canApprove)
        clip.proposedName = nil
        XCTAssertFalse(clip.canApprove)
        // Unavailable file: skip.
        clip.proposedName = "cutting_potato_001__C0780.MP4"
        clip.isAvailable = false
        XCTAssertFalse(clip.canApprove)
    }

    func testAnalysisDepthFrameCounts() {
        XCTAssertEqual(AnalysisDepth.standard.frameCount, 4)
        XCTAssertEqual(AnalysisDepth.deep.frameCount, 9)
        XCTAssertEqual(AnalysisDepth.standard.fractions.count, 4)
        XCTAssertEqual(AnalysisDepth.deep.fractions.count, 9)
        // Fractions stay inside the clip and in order, and the deep
        // pass covers more of the clip than the standard pass.
        for depth in [AnalysisDepth.standard, .deep] {
            XCTAssertTrue(depth.fractions.allSatisfy { $0 > 0 && $0 < 1 })
            XCTAssertEqual(depth.fractions, depth.fractions.sorted())
        }
        XCTAssertLessThan(AnalysisDepth.deep.fractions.first ?? 1,
                          AnalysisDepth.standard.fractions.first ?? 0)
        XCTAssertGreaterThan(AnalysisDepth.deep.fractions.last ?? 0,
                             AnalysisDepth.standard.fractions.last ?? 1)
    }

    func testInconsistentFieldsDetected() {
        XCTAssertTrue(Naming.isInconsistent(
            action: "holding_phone", objects: ["knife"],
            description: "Man holding a knife at a desk."))
        XCTAssertFalse(Naming.isInconsistent(
            action: "typing_laptop", objects: ["laptop"],
            description: "Hands typing on a laptop at a desk."))
    }
}
