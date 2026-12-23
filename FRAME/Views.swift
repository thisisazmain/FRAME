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

/// Shared file/folder picker used by toolbar, banner, and Import.
@MainActor
func presentAddPanel(store: LibraryStore) {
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

struct ContentView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var section: AppSection? = .library

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 0) {
                List(AppSection.allCases, selection: $section) { item in
                    HStack {
                        Label(item.rawValue, systemImage: item.symbol)
                        Spacer()
                        if item == .review, reviewCount > 0 {
                            Text("\(reviewCount)")
                                .font(.caption.bold())
                                .padding(.horizontal, 7)
                                .padding(.vertical, 1)
                                .background(Color.accentColor)
                                .foregroundStyle(Color.white)
                                .clipShape(Capsule())
                        }
                    }
                    .tag(item)
                }
                .listStyle(.sidebar)
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("FRAME v0.2.1")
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
                NextStepBanner(section: $section)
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
            .navigationTitle((section ?? .library).rawValue)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if store.isWorking {
                        ProgressView()
                            .controlSize(.small)
                        Button("Stop") { store.cancelOrganize() }
                    }
                    Button {
                        presentAddPanel(store: store)
                    } label: {
                        Label("Add Clips", systemImage: "plus")
                    }
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(store.isWorking)
                    Button {
                        Task { await store.organizeNow() }
                    } label: {
                        Label("Organize Now", systemImage: "wand.and.stars")
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(store.isWorking)
                    Menu {
                        Button("Re-analyze Clips Without AI Naming") {
                            Task { await store.reanalyzeAll() }
                        }
                        Button("Re-analyze All Clips") {
                            Task { await store.reanalyzeAll(includeAlreadyAI: true) }
                        }
                    } label: {
                        Label("Re-analyze", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(store.isWorking || store.data.clips.isEmpty)
                    Button {
                        store.undoLastRename()
                    } label: {
                        Label("Undo Rename", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(!store.canUndo || store.isWorking)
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

// MARK: - Guided flow

/// Always tells the user the next step and gives one button to do it:
/// 1 Add clips -> 2 Organize Now -> 3 Review names -> 4 Search & use.
struct NextStepBanner: View {
    @EnvironmentObject private var store: LibraryStore
    @Binding var section: AppSection?

    private var reviewCount: Int {
        store.data.clips.filter { $0.status == .needsReview }.count
    }

    private var pendingCount: Int {
        store.data.clips.filter {
            [.discovered, .stale, .failed].contains($0.status)
                || ($0.needsAIAnalysis && $0.status != .renamed)
        }.count
    }

    /// 1...4, the step the user is on now.
    private var currentStep: Int {
        if store.data.clips.isEmpty { return 1 }
        if reviewCount > 0 { return 3 }
        if pendingCount > 0 { return 2 }
        return 4
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                stepLabel(1, "Add clips")
                stepLabel(2, "Organize Now")
                stepLabel(3, "Review names")
                stepLabel(4, "Search & use")
                Spacer()
                nextButton
            }
            HStack(spacing: 8) {
                Text(store.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if !store.clipsNeedingAI.isEmpty {
                    Button {
                        Task { await store.reanalyzeAll() }
                    } label: {
                        Label("Re-analyze \(store.clipsNeedingAI.count) clip\(store.clipsNeedingAI.count == 1 ? "" : "s") without AI naming",
                              systemImage: "sparkles")
                    }
                    .controlSize(.small)
                    .disabled(store.isWorking)
                }
                Spacer()
                if let aiNote = store.aiNote {
                    Label(aiNote, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func stepLabel(_ number: Int, _ title: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: number < currentStep
                  ? "checkmark.circle.fill"
                  : (number == currentStep ? "\(number).circle.fill" : "\(number).circle"))
                .foregroundStyle(number <= currentStep
                                 ? Color.accentColor : Color.secondary)
            Text(title)
                .font(.caption)
                .fontWeight(number == currentStep ? .semibold : .regular)
                .foregroundStyle(number == currentStep
                                 ? Color.primary : Color.secondary)
        }
    }

    @ViewBuilder
    private var nextButton: some View {
        switch currentStep {
        case 1:
            Button {
                presentAddPanel(store: store)
            } label: {
                Label("Add Clips", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.isWorking)
        case 2:
            Button {
                Task { await store.organizeNow() }
            } label: {
                Label("Organize Now", systemImage: "wand.and.stars")
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.isWorking)
        case 3:
            Button {
                section = .review
            } label: {
                Label("Review \(reviewCount) clip\(reviewCount == 1 ? "" : "s")",
                      systemImage: "checkmark.seal")
            }
            .buttonStyle(.borderedProminent)
        default:
            Button {
                section = .library
            } label: {
                Label("Search Clips", systemImage: "magnifyingglass")
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

// MARK: - Library

struct LibraryView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var searchText = ""
    @State private var categoryFilter = "All"
    @State private var selectedID: UUID?
    @State private var inspectorShown = true
    @State private var pendingRemoval: Clip?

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
                             clip.subject ?? "", clip.place ?? "", clip.shotType ?? "",
                             clip.action ?? "", clip.clipDescription ?? ""]
                            + clip.tags + clip.objects)
                .joined(separator: " ")
                .lowercased()
                .replacingOccurrences(of: "_", with: " ")
            return query.split(separator: " ").allSatisfy { haystack.contains($0) }
        }
    }

    private var selected: Clip? {
        store.data.clips.first { $0.id == selectedID }
    }

    var body: some View {
        Group {
            if store.data.clips.isEmpty {
                ContentUnavailableView {
                    Label("No clips yet", systemImage: "film.stack")
                } description: {
                    Text("Step 1: add B-roll clips or a folder. Drag them anywhere into FRAME, or choose them here.")
                } actions: {
                    Button("Add Clips") { presentAddPanel(store: store) }
                        .buttonStyle(.borderedProminent)
                }
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)],
                              spacing: 14) {
                        ForEach(filtered) { clip in
                            ClipCard(clip: clip, isSelected: clip.id == selectedID)
                                .onTapGesture {
                                    selectedID = clip.id
                                    inspectorShown = true
                                }
                                .onDrag {
                                    NSItemProvider(object: clip.url as NSURL)
                                }
                                .contextMenu {
                                    Button("Show in Finder") {
                                        NSWorkspace.shared
                                            .activateFileViewerSelecting([clip.url])
                                    }
                                    Button("Open in QuickTime") {
                                        NSWorkspace.shared.open(clip.url)
                                    }
                                    Button("Copy Path") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(clip.path,
                                                                       forType: .string)
                                    }
                                    Divider()
                                    Button("Re-analyze") {
                                        Task { await store.reanalyze(clipID: clip.id) }
                                    }
                                    .disabled(store.isWorking || !clip.isAvailable)
                                    Divider()
                                    Button("Remove from Library", role: .destructive) {
                                        pendingRemoval = clip
                                    }
                                }
                        }
                    }
                    .padding(14)
                }
            }
        }
        .focusable()
        .onKeyPress(.delete) {
            if let selected {
                pendingRemoval = selected
                return .handled
            }
            return .ignored
        }
        .confirmationDialog(
            "Remove from library?",
            isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }),
            presenting: pendingRemoval
        ) { clip in
            Button("Remove from Library", role: .destructive) {
                if selectedID == clip.id { selectedID = nil }
                store.removeClip(clipID: clip.id)
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        } message: { clip in
            Text("\(clip.currentFilename) will be removed from FRAME only. The file itself stays exactly where it is and is not deleted.")
        }
        .searchable(text: $searchText,
                    placement: .toolbar,
                    prompt: "Search clips — try mug, overhead, walking")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Picker("Category", selection: $categoryFilter) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }
                .frame(width: 160)
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    inspectorShown.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
            }
        }
        .inspector(isPresented: $inspectorShown) {
            if let clip = selected {
                ClipDetailView(clip: clip, onRemove: { selectedID = nil })
                    .inspectorColumnWidth(min: 280, ideal: 330, max: 420)
            } else {
                ContentUnavailableView {
                    Label("No clip selected", systemImage: "film")
                } description: {
                    Text("Click a clip to preview it and see its details.")
                }
                .inspectorColumnWidth(min: 280, ideal: 330, max: 420)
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
        .contentShape(Rectangle())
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

/// Embedded preview using AppKit's AVPlayerView. The SwiftUI VideoPlayer
/// used in v0.1.0 crashed on click (SIGABRT, macOS 27.3); this representable
/// creates the player once per clip (via .id) and tears it down cleanly.
struct ClipPlayerView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = true
        view.player = AVPlayer(url: url)
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        // Player is created once in makeNSView; .id(clip.id) on the SwiftUI
        // side recreates this view when the selected clip changes.
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}

struct ClipDetailView: View {
    @EnvironmentObject private var store: LibraryStore
    let clip: Clip
    var onRemove: () -> Void = {}
    @State private var showRemoveConfirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !clip.isAvailable {
                    Label("Drive or file unavailable. Library data is kept.",
                          systemImage: "externaldrive.badge.exclamationmark")
                        .foregroundStyle(.orange)
                } else {
                    ClipPlayerView(url: clip.url)
                        .id(clip.id)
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
                if let description = clip.clipDescription {
                    Text(description)
                        .font(.callout)
                }
                detailRow("Category", clip.category)
                detailRow("Shot", clip.shotType ?? "unknown")
                detailRow("Action", clip.action ?? "unknown")
                detailRow("Subject", clip.subject ?? "unknown")
                detailRow("Place", clip.place ?? "unknown")
                if !clip.objects.isEmpty {
                    detailRow("Objects", clip.objects.joined(separator: ", "))
                }
                detailRow("Named by", clip.aiAnalyzed ? "AI (on this Mac)" : "Basic")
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
                    Button("Open in QuickTime") {
                        NSWorkspace.shared.open(clip.url)
                    }
                    .disabled(!clip.isAvailable)
                }
                Button("Copy Path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(clip.path, forType: .string)
                }
                Button("Re-analyze") {
                    Task { await store.reanalyze(clipID: clip.id) }
                }
                .disabled(store.isWorking || !clip.isAvailable)
                Button("Remove from Library", role: .destructive) {
                    showRemoveConfirm = true
                }
                .confirmationDialog(
                    "Remove from library?",
                    isPresented: $showRemoveConfirm
                ) {
                    Button("Remove from Library", role: .destructive) {
                        store.removeClip(clipID: clip.id)
                        onRemove()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("\(clip.currentFilename) will be removed from FRAME only. The file itself stays exactly where it is and is not deleted.")
                }
                Text("Tip: drag a clip card into DaVinci Resolve.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(14)
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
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
            ContentUnavailableView {
                Label("Nothing to review", systemImage: "checkmark.seal")
            } description: {
                Text("Step 2: press Organize Now, then suggested names appear here for your check.")
            } actions: {
                Button("Organize Now") {
                    Task { await store.organizeNow() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isWorking || store.data.clips.isEmpty)
            }
        } else {
            ScrollView {
                VStack(spacing: 12) {
                    Text("Step 3: check each suggestion. Approve renames the actual file. Cancel leaves it untouched.")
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
                    if clip.aiAnalyzed {
                        Label("AI", systemImage: "sparkles")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(String(format: "confidence %.0f%%", clip.confidence * 100))
                        .font(.caption)
                        .foregroundStyle(clip.isUnsure ? Color.orange : Color.secondary)
                    if clip.isUnsure {
                        Text("Unsure — please check")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                if let description = clip.clipDescription {
                    Text(description)
                        .font(.callout)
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
                Text("Step 1: Add B-roll clips")
                    .font(.title2.bold())
                Text("Drag video files or folders anywhere into FRAME, or choose them here. Supported: MP4, MOV, M4V. Files stay where they are — FRAME never moves or deletes them. Then press Organize Now (step 2).")
                    .foregroundStyle(.secondary)
                HStack {
                    Button {
                        presentAddPanel(store: store)
                    } label: {
                        Label("Choose Files or Folder", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        Task { await store.organizeNow() }
                    } label: {
                        Label("Organize Now", systemImage: "wand.and.stars")
                    }
                    .disabled(store.isWorking || store.data.clips.isEmpty)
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
                            Button("Remove Folder") {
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
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        Form {
            Section("FRAME") {
                LabeledContent("Version", value: "FRAME v0.2.1")
                LabeledContent("Clips", value: "\(store.data.clips.count)")
            }
            Section("AI Naming") {
                if let aiNote = store.aiNote {
                    Label(aiNote, systemImage: "info.circle")
                        .foregroundStyle(.orange)
                } else {
                    Label("Ready. Apple Intelligence names clips on this Mac — action, objects, shot angle, category and tags from 4 frames per clip.",
                          systemImage: "sparkles")
                }
                Text("AI naming needs macOS 27 with Apple Intelligence. Without it, FRAME uses basic naming and says so. Nothing is uploaded either way.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                Text("Name pattern: shot_action_objects_001__original.ext — unknown parts are left out, never guessed.")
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
