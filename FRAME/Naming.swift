import Foundation

enum Naming {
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
            .map { sanitize($0) }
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
                if w != "unknown", !words.contains(w) {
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
