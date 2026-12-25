import Foundation
import CoreGraphics
import FoundationModels

/// Plain Sendable result of AI naming, safe to pass between actors.
struct AIFields: Sendable {
    var shotAngle: String?
    var action: String?
    var subject: String?
    var objects: [String] = []
    var place: String?
    var category: String = "other"
    var tags: [String] = []
    var confidence: Double = 0
    var clipDescription: String?
}

/// Real AI naming via Apple Foundation Models (macOS 27 image prompts).
///
/// Proven before building: on the user's M1 Mac (macOS 27.3) the `fm` CLI
/// read a 2x2 contact sheet of his clip and correctly answered "working
/// on a laptop while drinking from a mug; side view".
///
/// Everything runs on-device. When the model is unavailable (older macOS,
/// Apple Intelligence off/unavailable, no vision capability) callers fall
/// back to the Vision analyzer and the UI explains why in plain words.
enum AIAnalyzer {

    /// nil when AI naming is ready; otherwise a plain user-facing reason.
    static func unavailableReason() -> String? {
        guard #available(macOS 27.0, *) else {
            return "AI naming needs macOS 27 with Apple Intelligence. "
                + "Basic naming is being used instead."
        }
        let model = SystemLanguageModel.default
        guard model.isAvailable else {
            return "Apple Intelligence is not available on this Mac right now, "
                + "so basic naming is being used instead."
        }
        guard model.capabilities.contains(.vision) else {
            return "This Mac's Apple Intelligence model cannot look at images, "
                + "so basic naming is being used instead."
        }
        return nil
    }

    static var isReady: Bool { unavailableReason() == nil }

    /// Analyzes one contact sheet (2x2 standard, 3x3 deeper
    /// re-analyze). Throws on model errors so the caller can fall
    /// back per clip without failing the whole run.
    static func analyze(contactSheet: CGImage,
                        frameCount: Int = 4) async throws -> AIFields {
        guard #available(macOS 27.0, *) else {
            throw AIAnalyzerError.unavailable
        }
        return try await analyze27(contactSheet: contactSheet,
                                   frameCount: frameCount)
    }

    @available(macOS 27.0, *)
    private static func analyze27(contactSheet: CGImage,
                                  frameCount: Int) async throws -> AIFields {
        let layout = frameCount > 4
            ? "9 frames in a 3 by 3 grid, in order left to right, top to bottom"
            : "4 frames in order from a single clip (top-left, top-right, bottom-left, bottom-right)"
        let session = LanguageModelSession(instructions: """
            You name B-roll video clips for a filmmaker so shots can be \
            found while editing. You are shown one image containing \
            \(layout) from a single clip. Describe only what is visible. \
            Never invent details, people, places, or actions that are not \
            clearly shown. If something is unclear, say "unknown". Use \
            short lowercase words separated by underscores for shotAngle, \
            action, subject, objects, place, and tags. The action must \
            capture what happens across the frames, for example \
            "working_laptop_drinking" or "walking_towards_camera". \
            Judge the shot angle from the subject's head and body \
            orientation relative to the camera, using exactly these \
            definitions: side_profile = the subject is seen from the \
            side, face in profile looking toward the left or right edge \
            of the frame, not toward the camera; front = the subject \
            faces the camera, both eyes visible looking toward the lens; \
            three_quarter = face turned partly toward the camera, between \
            front and side_profile; overhead = camera looks down from \
            above the subject; top_down = camera points straight down at \
            a surface; close_up = subject fills most of the frame; \
            wide = subject is small in a large space; medium = subject \
            shown from about the waist up; low_angle = camera below the \
            subject looking up; high_angle = camera above looking down at \
            an angle; over_shoulder = shot from behind the subject's \
            shoulder. A person sitting sideways at a desk is side_profile, \
            never front. If the angle truly cannot be told, use "unknown". \
            Name only objects you can clearly SEE in the frames. \
            NEVER guess an object from context: a hand near a desk is \
            not holding anything unless the thing is visible in the \
            hand. If you cannot clearly see what is held or used, \
            leave it out and set confidence low. NEVER use generic \
            words like object, item, thing, person, someone, or stuff \
            in the action, objects, subject, or tags. The action, \
            objects, tags, and description must all agree about the \
            same visible things — never name one object in the \
            description and a different object in the action. Tags \
            are search keywords an editor would type: each clearly \
            visible object on its own, plus action+object phrases \
            built only from those same objects. Do not repeat a tag, \
            and never put confidence words (high, medium, low) in tags.
            """)
        let response = try await session.respond(
            generating: GenerableClipAnalysis.self,
            options: GenerationOptions(samplingMode: .greedy)
        ) {
            """
            These frames are in order from one video clip. What is the \
            subject doing across the frames, which objects are \
            clearly visible (never just "object", never a guess), what \
            is the shot angle, and where is it? For the shot angle, \
            look at which way the subject's face and body point: toward \
            the camera means front, toward the side of the frame means \
            side_profile. Fill every field. Use "unknown" rather than guessing.
            """
            Attachment(contactSheet)
        }
        let content = response.content
        var fields = AIFields()
        fields.shotAngle = clean(content.shotAngle)
        // Deterministic cleanup on top of the prompt: generic words
        // ("object", "person", confidence words) and duplicate tags
        // never reach the filename or the search index, even when the
        // model ignores the instruction.
        fields.objects = Naming.cleanObjects(content.objects)
        fields.action = Naming.cleanAction(clean(content.action),
                                           objects: fields.objects)
        fields.subject = Naming.cleanAction(clean(content.subject),
                                            objects: [])
        fields.place = clean(content.place)
        fields.category = content.category.rawValue
        fields.tags = Naming.searchTags(
            modelTags: content.tags,
            action: fields.action,
            objects: fields.objects,
            shotAngle: fields.shotAngle,
            place: fields.place)
        fields.confidence = content.confidence.value
        // Consistency guard: if the description/action name a known
        // object that is not in the objects list (or the reverse),
        // the model contradicted itself — a hallucination sign.
        // Cap confidence so the store automatically re-checks this
        // clip with more frames before it reaches Review.
        if Naming.isInconsistent(action: fields.action,
                                 objects: fields.objects,
                                 description: content.description) {
            fields.confidence = min(fields.confidence, 0.25)
        }
        let description = content.description
            .trimmingCharacters(in: .whitespacesAndNewlines)
        fields.clipDescription = description.isEmpty ? nil : description
        return fields
    }

    private static func clean(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if trimmed.isEmpty || trimmed == "unknown" || trimmed == "none" {
            return nil
        }
        return trimmed
    }
}

enum AIAnalyzerError: LocalizedError {
    case unavailable
    var errorDescription: String? {
        "AI naming is not available on this Mac."
    }
}

// MARK: - Structured model output (macOS 27)

@available(macOS 27.0, *)
@Generable
enum GenerableCategory: String {
    case food
    case nature
    case city
    case workspace
    case home
    case people
    case travel
    case product
    case other
}

@available(macOS 27.0, *)
@Generable
enum GenerableConfidence: String {
    case low
    case medium
    case high

    var value: Double {
        switch self {
        case .low: return 0.25
        case .medium: return 0.60
        case .high: return 0.90
        }
    }
}

@available(macOS 27.0, *)
@Generable
struct GenerableClipAnalysis {
    @Guide(description: "Shot angle judged by head/body orientation, one of: side_profile (seen from the side, face in profile looking to frame edge), front (facing camera, both eyes toward lens), three_quarter (partly toward camera), overhead, top_down, close_up, wide, medium, low_angle, high_angle, over_shoulder, unknown")
    var shotAngle: String

    @Guide(description: "What the subject does across the frames, short lowercase underscore verb phrase naming SPECIFIC objects, for example working_laptop_drinking, reading_book, typing_keyboard. Only name an object in the action if it is clearly visible. Never holding_object. Unknown if unclear.")
    var action: String

    @Guide(description: "Main subject in lowercase underscore words, specific, for example man, woman, hands, coffee_cup, city_street. Never just person or object. Unknown if unclear.")
    var subject: String

    @Guide(description: "SPECIFIC visible objects involved in the action, each one or two lowercase underscore words, at most 4, for example laptop, mug, book, glasses, phone. Only objects clearly visible in the frames, never guessed. Never generic words: object, item, thing, person, stuff.")
    var objects: [String]

    @Guide(description: "Place in lowercase underscore words, for example desk, kitchen, street, beach, bedroom. Unknown if unclear.")
    var place: String

    @Guide(description: "Best fitting category for this clip")
    var category: GenerableCategory

    @Guide(description: "Search keywords an editor would type, lowercase underscore words, at most 8, no repeats: each clearly visible object alone plus action+object phrases built from those same objects, place, mood or time of day when clearly visible. Never object, item, thing, person, high, medium, low.")
    var tags: [String]

    @Guide(description: "How confident you are overall: low if frames are dark or unclear, high only when everything is clearly visible")
    var confidence: GenerableConfidence

    @Guide(description: "One short plain sentence describing the clip, for example: Side profile of a man drinking from a mug while working on a laptop at night.")
    var description: String
}
