import SwiftUI
import AVKit
import AVFoundation
import AppKit
import UniformTypeIdentifiers

enum AppSection: String, CaseIterable, Identifiable {
    case library = "Library"
    case review = "Review"
    case importClips = "Import"
    case settings = "Settings"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .library: return "film.stack"
        case .review: return "checkmark.seal"
        case .importClips: return "square.and.arrow.down"
        case .settings: return "gearshape"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var section: AppSection? = .library

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 0) {
                List(AppSection.allCases, selection: $section) { item in
                    Label(item.rawValue, systemImage: item.symbol)
                        .tag(item)
                }
                .listStyle(.sidebar)
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("FRAME v0.1.0")
                        .font(.headline)
                    Text("Auto Organize: OFF")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(store.data.clips.count) clips · \(reviewCount) to review")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button {
                        Task { await store.organizeNow() }
                    } label: {
                        Label("Organize Now", systemImage: "wand.and.stars")
                    }
                    .disabled(store.isWorking)
                    Button {
                        store.undoLastRename()
                    } label: {
                        Label("Undo Rename", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(!store.canUndo || store.isWorking)
                    if store.isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Spacer()
                    Text(store.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
                .padding(12)
                Divider()
                switch section ?? .library {
                case .library:
                    LibraryView()
                case .review:
                    ReviewView()
                case .importClips:
                    ImportView()
                case .settings:
                    SettingsView()
                }
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            handleDrop(providers)
        }
    }

    private var reviewCount: Int {
        store.data.clips.filter { $0.status == .needsReview }.count
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            handled = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier,
                              options: nil) { item, _ in
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil) {
                    Task { @MainActor in
                        await store.addURLs([url])
                    }
                }
            }
        }
        return handled
    }
}

// MARK: - Library

struct LibraryView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var searchText = ""
    @State private var categoryFilter = "All"
    @State private var selectedID: UUID?

    private var categories: [String] {
        ["All"] + Array(Set(store.data.clips.map { $0.category })).sorted()
    }

    private var filtered: [Clip] {
        store.data.clips.filter { clip in
            let categoryOK = categoryFilter == "All" || clip.category == categoryFilter
            let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
            guard categoryOK else { return false }
            if query.isEmpty { return true }
            let haystack = ([clip.currentFilename, clip.originalFilename, clip.category,
                             clip.subject ?? "", clip.place ?? "", clip.shotType ?? ""]
                            + clip.tags)
                .joined(separator: " ")
                .lowercased()
            return query.split(separator: " ").allSatisfy { haystack.contains($0) }
        }
    }

    private var selected: Clip? {
        store.data.clips.first { $0.id == selectedID }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Search clips — try overhead, table, walking", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                Picker("Category", selection: $categoryFilter) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }
                .frame(width: 190)
            }
            .padding(12)
            Divider()
            HStack(spacing: 0) {
                if filtered.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "film")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(store.data.clips.isEmpty
                             ? "No clips yet. Drag video files or a folder here, or use Import."
                             : "No clips match that search.")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)],
                                  spacing: 14) {
                            ForEach(filtered) { clip in
                                ClipCard(clip: clip, isSelected: clip.id == selectedID)
                                    .onTapGesture { selectedID = clip.id }
                                    .onDrag {
                                        NSItemProvider(object: clip.url as NSURL)
                                    }
                            }
                        }
                        .padding(14)
                    }
                }
                if let clip = selected {
                    Divider()
                    ClipDetailView(clip: clip)
                        .frame(width: 330)
                }
            }
        }
    }
}

struct ClipCard: View {
    @EnvironmentObject private var store: LibraryStore
    let clip: Clip
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.15))
                if let thumb = store.thumbnailURL(for: clip),
                   let image = NSImage(contentsOf: thumb) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "film")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 108)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Text(clip.currentFilename)
                .font(.caption)
                .lineLimit(2)
            HStack(spacing: 6) {
                Text(clip.category)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.18))
                    .clipShape(Capsule())
                Text(statusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if clip.duration > 0 {
                    Text(durationText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.25))
        )
    }

    private var statusText: String {
        if !clip.isAvailable { return "unavailable" }
        switch clip.status {
        case .discovered: return "new"
        case .needsReview: return clip.isUnsure ? "unsure — check" : "to review"
        case .renamed: return "renamed"
        case .cancelled: return "skipped"
        case .failed: return "failed"
        case .unavailable: return "unavailable"
        case .stale: return "changed"
        }
    }

    private var durationText: String {
        let total = Int(clip.duration.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct ClipDetailView: View {
    @EnvironmentObject private var store: LibraryStore
    let clip: Clip
    @State private var player: AVPlayer?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !clip.isAvailable {
                    Label("Drive or file unavailable. Library data is kept.",
                          systemImage: "externaldrive.badge.exclamationmark")
                        .foregroundStyle(.orange)
                } else {
                    VideoPlayer(player: player)
                        .frame(height: 190)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Text(clip.currentFilename)
                    .font(.headline)
                if clip.originalFilename != clip.currentFilename {
                    Text("Original: \(clip.originalFilename)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                detailRow("Category", clip.category)
                detailRow("Shot", clip.shotType ?? "unknown")
                detailRow("Movement", clip.movement ?? "unknown")
                detailRow("Subject", clip.subject ?? "unknown")
                detailRow("Confidence", String(format: "%.0f%%", clip.confidence * 100))
                if clip.width > 0 {
                    detailRow("Size", "\(clip.width) × \(clip.height)")
                }
                if clip.fps > 0 {
                    detailRow("Frame rate", String(format: "%.2f fps", clip.fps))
                }
                if !clip.tags.isEmpty {
                    Text("Tags: " + clip.tags.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let proposed = clip.proposedName {
                    Text("Suggested name: \(proposed)")
                        .font(.caption)
                }
                if let error = clip.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                HStack {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([clip.url])
                    }
                    Button("Copy Path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(clip.path, forType: .string)
                    }
                }
                Button("Re-analyze") {
                    Task { await store.reanalyze(clipID: clip.id) }
                }
                .disabled(store.isWorking || !clip.isAvailable)
                Text("Tip: drag a clip card into DaVinci Resolve.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(14)
        }
        .task(id: clip.id) {
            player = clip.isAvailable ? AVPlayer(url: clip.url) : nil
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
        .font(.caption)
    }
}

// MARK: - Review

struct ReviewView: View {
    @EnvironmentObject private var store: LibraryStore

    private var pending: [Clip] {
        store.data.clips.filter { $0.status == .needsReview }
    }

    var body: some View {
        if pending.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "checkmark.seal")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("Nothing to review. Add clips, then press Organize Now.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 12) {
                    Text("Check each suggestion. Approve renames the actual file. Cancel leaves it untouched.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(pending) { clip in
                        ReviewRow(clip: clip)
                    }
                }
                .padding(14)
            }
        }
    }
}

struct ReviewRow: View {
    @EnvironmentObject private var store: LibraryStore
    let clip: Clip
    @State private var editedName: String

    init(clip: Clip) {
        self.clip = clip
        _editedName = State(initialValue: clip.proposedName ?? clip.currentFilename)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.15))
                if let thumb = store.thumbnailURL(for: clip),
                   let image = NSImage(contentsOf: thumb) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "film").foregroundStyle(.secondary)
                }
            }
            .frame(width: 170, height: 96)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(clip.category)
                        .font(.caption)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.18))
                        .clipShape(Capsule())
                    Text(String(format: "confidence %.0f%%", clip.confidence * 100))
                        .font(.caption)
                        .foregroundStyle(clip.isUnsure ? Color.orange : Color.secondary)
                    if clip.isUnsure {
                        Text("Unsure — please check")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Text("Now: \(clip.currentFilename)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("New filename", text: $editedName)
                    .textFieldStyle(.roundedBorder)
                if !clip.tags.isEmpty {
                    Text(clip.tags.joined(separator: ", "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                HStack {
                    Button("Approve & Rename") {
                        store.approve(clipID: clip.id, editedName: editedName)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Cancel") {
                        store.cancel(clipID: clip.id)
                    }
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([clip.url])
                    }
                }
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Import

struct ImportView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Add B-roll clips")
                    .font(.title2.bold())
                Text("Drag video files or folders anywhere into FRAME, or choose them here. Supported: MP4, MOV, M4V. Files stay where they are — FRAME never moves or deletes them.")
                    .foregroundStyle(.secondary)
                HStack {
                    Button {
                        chooseFiles()
                    } label: {
                        Label("Choose Files or Folder", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        Task { await store.organizeNow() }
                    } label: {
                        Label("Organize Now", systemImage: "wand.and.stars")
                    }
                    .disabled(store.isWorking)
                }
                Divider()
                Text("Folders")
                    .font(.headline)
                if store.data.folders.isEmpty {
                    Text("No folders added yet. External hard disk folders work too.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.data.folders) { folder in
                        HStack {
                            Image(systemName: folder.isAvailable
                                  ? "folder" : "externaldrive.badge.exclamationmark")
                                .foregroundStyle(folder.isAvailable ? Color.primary : Color.orange)
                            VStack(alignment: .leading) {
                                Text(folder.name)
                                Text(folder.isAvailable ? folder.path
                                     : "Unavailable — drive may be unplugged. Nothing was deleted.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Remove") {
                                store.removeFolder(folder)
                            }
                        }
                        .padding(10)
                        .background(Color.secondary.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        panel.prompt = "Add to FRAME"
        panel.message = "Choose video clips or a folder of clips."
        if panel.runModal() == .OK {
            let urls = panel.urls
            Task { await store.addURLs(urls) }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        Form {
            Section("FRAME") {
                LabeledContent("Version", value: "FRAME v0.1.0")
                LabeledContent("Clips", value: "\(store.data.clips.count)")
            }
            Section("Auto Organize") {
                Toggle("Auto Organize", isOn: .constant(false))
                    .disabled(true)
                Text("OFF. Folder monitoring is coming in a later version. Nothing runs automatically — use Organize Now.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Naming") {
                Toggle("Keep original filename as suffix (for example __C0001)",
                       isOn: suffixBinding)
                Toggle("Always ask me to review unsure clips",
                       isOn: reviewBinding)
                Text("Name pattern: shot_subject_place_001__original.ext — unknown parts are left out, never guessed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Privacy") {
                Text("Analysis runs on this Mac. No cloud, no uploads.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Cache") {
                Button("Clear Thumbnail Cache") {
                    store.clearThumbnailCache()
                }
            }
        }
        .formStyle(.grouped)
        .padding(10)
    }

    private var suffixBinding: Binding<Bool> {
        Binding(
            get: { store.data.settings.includeOriginalSuffix },
            set: { value in
                var settings = store.data.settings
                settings.includeOriginalSuffix = value
                store.updateSettings(settings)
            }
        )
    }

    private var reviewBinding: Binding<Bool> {
        Binding(
            get: { store.data.settings.reviewLowConfidence },
            set: { value in
                var settings = store.data.settings
                settings.reviewLowConfidence = value
                store.updateSettings(settings)
            }
        )
    }
}
