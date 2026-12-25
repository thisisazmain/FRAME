import Foundation

enum Naming {
    /// Common objects the model may hallucinate. Used only to detect
    /// self-contradiction between fields, never to add names.
    static let knownObjects: Set<String> = [
        "knife", "blade", "phone", "laptop", "mug", "cup", "book",
        "glasses", "keyboard", "mouse", "camera", "pen", "pencil",
        "notebook", "watch", "bottle", "plate", "bowl", "spoon",
        "fork", "scissors", "tool", "guitar", "microphone", "headphones",
        "monitor", "tablet", "wallet", "keys", "bag", "chair", "lamp"
    ]

    /// True when action/description mention a known object that the
    /// objects list does not contain — the fields disagree, so the
    /// name cannot be trusted without a deeper look.
    static func isInconsistent(action: String?, objects: [String],
                               description: String?) -> Bool {
        let objectWords = Set(objects.flatMap {
            $0.split(separator: "_").map(String.init) })
        var mentioned = Set<String>()
        for text in [action ?? "", (description ?? "").lowercased()] {
            for word in text.split(whereSeparator: {
                !$0.isLetter }) {
                let w = String(word)
                if knownObjects.contains(w) { mentioned.insert(w) }
            }
        }
        return !mentioned.subtracting(objectWords).isEmpty
    }

    static func sanitize(_ value: String) -> String {
        let folded = value.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                   locale: Locale(identifier: "en_US"))
        var result = ""
        var lastWasUnderscore = true
        for scalar in folded.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar), scalar.isASCII {
                result.unicodeScalars.append(scalar)
                lastWasUnderscore = false
            } else if !lastWasUnderscore {
                result.append("_")
                lastWasUnderscore = true
            }
        }
        while result.hasSuffix("_") { result.removeLast() }
        return result
    }

    private static func cleanOriginalStem(_ value: String) -> String {
        var result = ""
        for scalar in value.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar), scalar.isASCII {
                result.unicodeScalars.append(scalar)
            } else {
                result.append("_")
            }
        }
        while result.hasPrefix("_") { result.removeFirst() }
        while result.hasSuffix("_") { result.removeLast() }
        return result
    }

    /// Builds e.g. overhead_table_coffee_001__C0001.mp4 from the fields that
    /// are actually known. Unknown or empty fields are omitted, never guessed.
    static func proposedName(shot: String?,
                             movement: String?,
                             subject: String?,
                             place: String?,
                             sequence: Int = 1,
                             originalStem: String,
                             fileExtension: String,
                             includeOriginalSuffix: Bool = true) -> String {
        let fields = [shot, movement, subject, place]
            .compactMap { $0 }
            .map { sanitize($0).split(separator: "_")
                .map(String.init)
                .filter { !Self.genericWords.contains($0) }
                .joined(separator: "_") }
            .filter { !$0.isEmpty && $0 != "unknown" }
        var descriptive = fields.isEmpty ? "clip" : fields.joined(separator: "_")
        if descriptive.count > 110 {
            descriptive = String(descriptive.prefix(110))
            while descriptive.hasSuffix("_") { descriptive.removeLast() }
        }
        let seq = String(format: "%03d", max(1, sequence))
        var stem = "\(descriptive)_\(seq)"
        if includeOriginalSuffix {
            let original = cleanOriginalStem(originalStem)
            if !original.isEmpty {
                stem += "__\(original)"
            }
        }
        let ext = fileExtension.hasPrefix(".") ? String(fileExtension.dropFirst()) : fileExtension
        return ext.isEmpty ? stem : "\(stem).\(ext)"
    }


    /// Builds a name from AI fields, e.g.
    /// side_profile_working_laptop_drinking_mug_001__C0781.mp4
    /// Words are de-duplicated in order; unknown/empty parts are omitted.
    static func aiProposedName(shotAngle: String?,
                               action: String?,
                               objects: [String],
                               sequence: Int = 1,
                               originalStem: String,
                               fileExtension: String,
                               includeOriginalSuffix: Bool = true) -> String {
        var words: [String] = []
        func add(_ raw: String?) {
            guard let raw else { return }
            for word in sanitize(raw).split(separator: "_") {
                let w = String(word)
                if w != "unknown", !Self.genericWords.contains(w),
                   !words.contains(w) {
                    words.append(w)
                }
            }
        }
        add(shotAngle)
        add(action)
        for object in objects.prefix(4) { add(object) }
        // Keep names scannable while editing: at most 8 descriptive words.
        let descriptive = words.isEmpty ? "clip" : words.prefix(8).joined(separator: "_")
        let seq = String(format: "%03d", max(1, sequence))
        var stem = "\(descriptive)_\(seq)"
        if includeOriginalSuffix {
            let original = cleanOriginalStem(originalStem)
            if !original.isEmpty { stem += "__\(original)" }
        }
        let ext = fileExtension.hasPrefix(".") ? String(fileExtension.dropFirst()) : fileExtension
        return ext.isEmpty ? stem : "\(stem).\(ext)"
    }

    /// Words too generic to help find a clip while editing. They must
    /// never reach a filename or tag list ("holding_object" tells the
    /// editor nothing; "holding_knife" does). Confidence words leak in
    /// from model output too and are dropped the same way.
    static let genericWords: Set<String> = [
        "object", "objects", "item", "items", "thing", "things",
        "person", "people", "someone", "something", "stuff",
        "unknown", "none", "high", "medium", "low", "confidence"
    ]

    /// Specific visible objects only: generic words removed, duplicates
    /// removed, order kept. "potato knife" stays one phrase.
    static func cleanObjects(_ raw: [String]) -> [String] {
        var result: [String] = []
        for entry in raw {
            let words = sanitize(entry).split(separator: "_")
                .map(String.init)
                .filter { !genericWords.contains($0) }
            guard !words.isEmpty else { continue }
            let phrase = words.joined(separator: "_")
            if !result.contains(phrase) { result.append(phrase) }
        }
        return Array(result.prefix(4))
    }

    /// Cleans an action phrase. A generic word is replaced by the first
    /// specific object when one is known ("holding_object" + knife ->
    /// "holding_knife"); otherwise generic words are dropped.
    static func cleanAction(_ raw: String?, objects: [String]) -> String? {
        guard let raw else { return nil }
        var words: [String] = []
        for word in sanitize(raw).split(separator: "_").map(String.init) {
            if genericWords.contains(word) {
                if let first = objects.first,
                   !words.contains(first) {
                    words.append(contentsOf: first.split(separator: "_").map(String.init))
                }
            } else if !words.contains(word) {
                words.append(word)
            }
        }
        return words.isEmpty ? nil : words.joined(separator: "_")
    }

    /// Search tags a filmmaker would actually type: each specific
    /// object, action+object phrases ("holding knife", "cutting
    /// potato"), the action, shot angle and place, plus the model's
    /// own tags — de-duplicated, generic/confidence words removed.
    /// This fixes the v0.2.1 "front, front, front, front, object,
    /// glasses, high" tag list.
    static func searchTags(modelTags: [String],
                           action: String?,
                           objects: [String],
                           shotAngle: String?,
                           place: String?) -> [String] {
        var result: [String] = []
        func add(_ raw: String?) {
            guard let raw else { return }
            let words = sanitize(raw).split(separator: "_")
                .map(String.init)
                .filter { !genericWords.contains($0) }
            guard !words.isEmpty else { return }
            let tag = words.joined(separator: " ")
            if !result.contains(tag) { result.append(tag) }
        }
        let cleanObjs = cleanObjects(objects)
        for object in cleanObjs {
            add(object)
            // Individual words too: "potato knife" must match "knife".
            for word in object.split(separator: "_") { add(String(word)) }
        }
        if let action {
            add(action)
            let verb = sanitize(action).split(separator: "_").first.map(String.init)
            if let verb, !genericWords.contains(verb) {
                for object in cleanObjs {
                    add("\(verb) \(object.replacingOccurrences(of: "_", with: " "))")
                }
            }
        }
        add(shotAngle)
        add(place)
        for tag in modelTags { add(tag) }
        return Array(result.prefix(12))
    }

    /// Returns `desired` if free, otherwise the same name with a deterministic
    /// _002, _003, ... suffix. Comparison is case-insensitive.
    static func collisionFreeName(desired: String, existing: Set<String>) -> String {
        let taken = Set(existing.map { $0.lowercased() })
        if !taken.contains(desired.lowercased()) { return desired }
        let nsName = desired as NSString
        let ext = nsName.pathExtension
        let stem = nsName.deletingPathExtension
        var counter = 2
        while true {
            let candidate = ext.isEmpty
                ? "\(stem)_\(String(format: "%03d", counter))"
                : "\(stem)_\(String(format: "%03d", counter)).\(ext)"
            if !taken.contains(candidate.lowercased()) { return candidate }
            counter += 1
        }
    }
}

enum CategoryMapper {
    /// Flexible variety-filmmaking categories shared by Vision and AI naming.
    static let allCategories = ["food", "nature", "city", "workspace",
                                "home", "people", "travel", "product", "other"]

    private static let groups: [(category: String, keywords: [String])] = [
        ("food", ["food", "meal", "coffee", "drink", "restaurant", "kitchen", "cooking", "fruit", "vegetable", "dessert", "beverage", "cup", "plate"]),
        ("nature", ["nature", "tree", "plant", "flower", "mountain", "forest", "river", "ocean", "sea", "beach", "sky", "sunset", "animal", "bird", "landscape", "garden"]),
        ("city", ["city", "street", "building", "architecture", "road", "traffic", "bridge", "urban", "town"]),
        ("workspace", ["desk", "computer", "laptop", "office", "workspace", "keyboard", "monitor", "notebook", "table", "chair"]),
        ("home", ["home", "room", "interior", "bedroom", "living", "window", "door", "furniture", "house"]),
        ("people", ["person", "people", "man", "woman", "face", "portrait", "child", "human", "hand"]),
        ("travel", ["travel", "car", "vehicle", "train", "airplane", "boat", "bicycle", "airport", "journey"]),
        ("product", ["product", "object", "device", "phone", "camera", "watch", "bag", "shoe", "tool"])
    ]

    static func category(for labels: [String]) -> String {
        let lowered = labels.map { $0.lowercased() }
        for group in groups {
            for label in lowered {
                if group.keywords.contains(where: { label.contains($0) }) {
                    return group.category
                }
            }
        }
        return "other"
    }

    static func place(for labels: [String]) -> String? {
        let places = ["outdoor", "indoor", "beach", "forest", "mountain", "city",
                      "street", "room", "kitchen", "garden", "office", "restaurant"]
        for label in labels.map({ $0.lowercased() }) {
            if let match = places.first(where: { label.contains($0) }) {
                return match
            }
        }
        return nil
    }

    /// Only set a shot type when a label actually says so.
    static func shotType(for labels: [String]) -> String? {
        let lowered = labels.map { $0.lowercased() }
        if lowered.contains(where: { $0.contains("overhead") || $0.contains("top_down") || $0.contains("aerial") }) {
            return "overhead"
        }
        if lowered.contains(where: { $0.contains("close_up") || $0.contains("closeup") }) {
            return "closeup"
        }
        if lowered.contains(where: { $0.contains("macro") }) {
            return "macro"
        }
        if lowered.contains(where: { $0.contains("landscape") || $0.contains("panorama") }) {
            return "wide"
        }
        return nil
    }
}
