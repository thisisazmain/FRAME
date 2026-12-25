import SwiftUI
import AVKit
import AVFoundation
import AppKit
import UniformTypeIdentifiers

extension Notification.Name {
    /// Edit > Select All Clips (Cmd+A) from the menu bar.
    static let frameSelectAllClips =
        Notification.Name("frameSelectAllClips")
    /// Edit > Find Clips (Cmd+F): focus the Library search field.
    static let frameFocusSearch =
        Notification.Name("frameFocusSearch")
}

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
    panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .folder]
    panel.prompt = "Add to FRAME"
    panel.message = "Choose video clips or folders. Cmd+click to select many folders at once (for example day 2 to day 10) — clips inside subfolders are included."
    if panel.runModal() == .OK {
        let urls = panel.urls
        Task { await store.addURLs(urls) }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var section: AppSection? = .library
    /// Search-focus plumbing: the banner "Search Clips" button and
    /// Cmd+F bump the request and switch to Library; LibraryView
    /// focuses its field when it sees an unhandled request. A plain
    /// notification was lost when LibraryView did not exist yet
    /// (switching from Review/Import), so the field never focused.
    @State private var searchFocusRequest = 0
    @State private var handledSearchFocusRequest = 0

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
                    Text("FRAME v0.2.6")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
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
                NextStepBanner(section: $section,
                               searchFocusRequest: $searchFocusRequest)
                Divider()
                Group {
                    switch section ?? .library {
                    case .library:
                        LibraryView(
                            searchFocusRequest: searchFocusRequest,
                            handledSearchFocusRequest: $handledSearchFocusRequest)
                    case .review:
                        ReviewView()
                    case .importClips:
                        ImportView()
                    case .settings:
                        SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .top)
            .navigationTitle((section ?? .library).rawValue)
            .toolbar {
                // Native toolbar only: icon buttons, no fixed frames,
                // no placeholder slots, no text. macOS groups these
                // into its own pills; fighting that with frames and
                // empty slots produced the gray-square bug in v0.2.2.
                // Progress + Stop live in the banner instead, so the
                // toolbar never changes shape while analyzing.
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        presentAddPanel(store: store)
                    } label: {
                        Label("Add Clips", systemImage: "plus")
                            .labelStyle(.iconOnly)
                    }
                    .help("Add clips (Cmd+O)")
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(store.isWorking)
                    Button {
                        Task { await store.organizeNow() }
                    } label: {
                        Label("Organize Now", systemImage: "wand.and.stars")
                            .labelStyle(.iconOnly)
                    }
                    .help("Organize Now (Cmd+R)")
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
                            .labelStyle(.iconOnly)
                    }
                    .help("Re-analyze")
                    .disabled(store.isWorking || store.data.clips.isEmpty)
                    Button {
                        store.undoLastRename()
                    } label: {
                        Label("Undo Rename", systemImage: "arrow.uturn.backward")
                            .labelStyle(.iconOnly)
                    }
                    .help("Undo last rename")
                    .disabled(!store.canUndo || store.isWorking)
                }
            }
        }
        .onChange(of: section) { _, newValue in
            // Clicking empty sidebar space can clear the selection;
            // never leave the sidebar with nothing highlighted.
            if newValue == nil { section = .library }
        }
        .onAppear { store.refreshAINote() }
        .onReceive(NotificationCenter.default
            .publisher(for: .frameFocusSearch)) { _ in
            section = .library
            searchFocusRequest += 1
        }
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            handleDrop(providers)
        }
    }

    private var reviewCount: Int {
        store.data.clips.filter { $0.status == .needsReview }.count
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !fileProviders.isEmpty else { return false }
        Task { @MainActor in
            var urls: [URL] = []
            for provider in fileProviders {
                let url: URL? = await withCheckedContinuation { continuation in
                    _ = provider.loadObject(ofClass: URL.self) { object, _ in
                        continuation.resume(returning: object)
                    }
                }
                if let url { urls.append(url) }
            }
            // One add for the whole drop: per-file calls raced each
            // other on isWorking and overwrote the status message.
            if !urls.isEmpty {
                await store.addURLs(urls)
            }
        }
        return true
    }
}

// MARK: - Guided flow

/// Always tells the user the next step and gives one button to do it:
/// 1 Add clips -> 2 Organize Now -> 3 Review names -> 4 Search & use.
struct NextStepBanner: View {
    @EnvironmentObject private var store: LibraryStore
    @Binding var section: AppSection?
    @Binding var searchFocusRequest: Int

    private var reviewCount: Int {
        store.data.clips.filter { $0.status == .needsReview }.count
    }

    private var pendingCount: Int {
        // Same predicate Organize Now uses, so the banner step and
        // the actual queue can never disagree.
        store.data.clips.filter {
            $0.isPendingOrganize(aiReady: AIAnalyzer.isReady)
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
                if store.isWorking {
                    ProgressView()
                        .controlSize(.small)
                    Text(store.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Button("Stop") { store.cancelOrganize() }
                        .controlSize(.small)
                } else {
                    Text(store.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
            }
            if let aiNote = store.aiNote {
                Label(aiNote, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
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
                .lineLimit(1)
                .fixedSize()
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
                searchFocusRequest += 1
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
    var searchFocusRequest: Int = 0
    @Binding var handledSearchFocusRequest: Int
    @State private var searchText = ""
    @State private var categoryFilter = "All"
    /// Multi-selection: Cmd+click toggles, Shift+click selects a range,
    /// Cmd+A selects everything visible. Inspector shows the single
    /// clip when exactly one is selected, a summary otherwise.
    @State private var selectedIDs: Set<UUID> = []
    @State private var anchorID: UUID?
    /// Keeps Delete / Cmd+A working after a blank-space click
    /// clears the selection (see clearSelection()).
    @FocusState private var gridFocused: Bool
    @State private var inspectorShown = true
    @State private var pendingRemovalIDs: [UUID] = []
    @State private var pendingRevertIDs: [UUID] = []
    @FocusState private var searchFocused: Bool

    private var categories: [String] {
        ["All"] + Array(Set(store.data.clips.map { $0.category })).sorted()
    }

    private var filtered: [Clip] {
        // Token keyword search (ClipSearch): every typed word must
        // match somewhere across name/category/shot/action/objects/
        // tags/description, partial words match, best matches first.
        // Library order is kept for equal scores.
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let scored: [(offset: Int, clip: Clip, score: Int)] =
            store.data.clips.enumerated().compactMap { offset, clip in
                guard categoryFilter == "All" || clip.category == categoryFilter,
                      let score = ClipSearch.score(clip: clip, query: query)
                else { return nil }
                return (offset, clip, score)
            }
        return scored
            .sorted { $0.score != $1.score
                ? $0.score > $1.score : $0.offset < $1.offset }
            .map { $0.clip }
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var selectedClips: [Clip] {
        // From the whole library, not the filtered grid, so the
        // "N selected" count and bulk actions always agree even
        // after the search/filter changes.
        store.data.clips.filter { selectedIDs.contains($0.id) }
    }

    private var singleSelected: Clip? {
        guard selectedIDs.count == 1, let id = selectedIDs.first else { return nil }
        return store.data.clips.first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            libraryContent
        }
        .onAppear { focusSearchIfRequested() }
        .onChange(of: searchFocusRequest) { _, _ in
            focusSearchIfRequested()
        }
    }

    /// Banner "Search Clips" / Cmd+F: focus the field ready to type,
    /// whether Library was already showing or just switched to.
    private func focusSearchIfRequested() {
        guard searchFocusRequest != handledSearchFocusRequest else { return }
        handledSearchFocusRequest = searchFocusRequest
        DispatchQueue.main.async { searchFocused = true }
    }

    /// Always-visible search: finding clips is the point of FRAME,
    /// so the field is never hidden behind a toolbar icon.
    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search clips",
                          text: $searchText)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onSubmit { gridFocused = true }
                if isSearching {
                    Button {
                        searchText = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.secondary.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            if isSearching {
                Text(filtered.count == 1 ? "1 result" : "\(filtered.count) results")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            Picker("Category", selection: $categoryFilter) {
                ForEach(categories, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .help("Filter by category")
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var libraryContent: some View {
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                ContentUnavailableView {
                    Label("No matching clips", systemImage: "magnifyingglass")
                } description: {
                    Text(isSearching ? "No clip matches \"\(searchText)\". Try fewer or different words." : "Nothing matches the current category.")
                } actions: {
                    Button("Clear Search and Category") {
                        searchText = ""
                        categoryFilter = "All"
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // GeometryReader only to size the blank area: the
                // grid is at least as tall as the viewport, so the
                // empty space below/between cards is part of the
                // scroll content and can receive the deselect tap.
                // Taller content still grows and scrolls normally.
                GeometryReader { geometry in
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)],
                                  spacing: 14) {
                            ForEach(filtered) { clip in
                                ClipCard(clip: clip,
                                         isSelected: selectedIDs.contains(clip.id))
                                    .onTapGesture { handleTap(on: clip) }
                                    .onDrag {
                                        // Never hand Resolve/Finder a
                                        // file that is not there.
                                        clip.isAvailable
                                            ? NSItemProvider(object: clip.url as NSURL)
                                            : NSItemProvider()
                                    }
                                    .contextMenu { contextMenu(for: clip) }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity,
                               minHeight: geometry.size.height,
                               alignment: .top)
                        // Blank-space click deselects (Finder-style).
                        // This layer sits BEHIND the cards, so card
                        // clicks, Cmd/Shift multi-select, drag-out
                        // and context menus hit the card first and
                        // never reach it; only gaps and empty area
                        // do. A tap (not a drag) leaves scrolling
                        // untouched, and right-clicks don't clear.
                        .background {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { clearSelection() }
                        }
                    }
                }
            }
        }
        // Focusable for Delete / Cmd+A, but NO focus ring around the
        // whole panel (v0.2.1 drew a blue border around the grid).
        // Selection highlight lives on the individual clip cards only.
        .focusable()
        .focused($gridFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.delete, .deleteForward], phases: .down) { _ in
            guard !selectedIDs.isEmpty else { return .ignored }
            pendingRemovalIDs = selectedClips.map { $0.id }
            return .handled
        }
        .onKeyPress(keys: [.init("a")], phases: .down) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            selectedIDs = Set(filtered.map { $0.id })
            anchorID = filtered.first?.id
            return .handled
        }
        .onReceive(NotificationCenter.default
            .publisher(for: .frameSelectAllClips)) { _ in
            selectedIDs = Set(filtered.map { $0.id })
            anchorID = filtered.first?.id
        }
        .onChange(of: categories) { _, newCategories in
            // A category can disappear (clips removed/re-analyzed);
            // a picker value with no matching tag renders blank.
            if !newCategories.contains(categoryFilter) {
                categoryFilter = "All"
            }
        }
        .onChange(of: store.data.clips.map { $0.id }) { _, ids in
            selectedIDs.formIntersection(Set(ids))
            if let anchorID, !ids.contains(anchorID) {
                self.anchorID = nil
            }
        }
        .confirmationDialog(
            pendingRemovalIDs.count == 1
                ? "Remove from library?"
                : "Remove \(pendingRemovalIDs.count) clips from library?",
            isPresented: Binding(
                get: { !pendingRemovalIDs.isEmpty },
                set: { if !$0 { pendingRemovalIDs = [] } })
        ) {
            Button("Remove from Library", role: .destructive) {
                store.removeClips(clipIDs: pendingRemovalIDs)
                selectedIDs.subtract(pendingRemovalIDs)
                pendingRemovalIDs = []
            }
            Button("Cancel", role: .cancel) { pendingRemovalIDs = [] }
        } message: {
            Text(pendingRemovalIDs.count == 1
                 ? "The clip will be removed from FRAME only. The file itself stays exactly where it is and is not deleted."
                 : "\(pendingRemovalIDs.count) clips will be removed from FRAME only. The files themselves stay exactly where they are and are not deleted.")
        }
        .confirmationDialog(
            pendingRevertIDs.count == 1
                ? "Revert to original name?"
                : "Revert \(pendingRevertIDs.count) clips to original names?",
            isPresented: Binding(
                get: { !pendingRevertIDs.isEmpty },
                set: { if !$0 { pendingRevertIDs = [] } })
        ) {
            Button("Revert to Original Name") {
                store.revertToOriginal(clipIDs: pendingRevertIDs)
                pendingRevertIDs = []
            }
            Button("Cancel", role: .cancel) { pendingRevertIDs = [] }
        } message: {
            Text(pendingRevertIDs.count == 1
                 ? "The file will be renamed back to its original name. If that name is taken, a numbered suffix is used — nothing is overwritten."
                 : "\(pendingRevertIDs.count) files will be renamed back to their original names. If a name is taken, a numbered suffix is used — nothing is overwritten.")
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    inspectorShown.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                .labelStyle(.iconOnly)
                }
                .help("Show or hide clip details")
            }
        }
        // Selection bar: count + bulk actions live here, NOT in the
        // toolbar (text inside a toolbar pill was a v0.2.2 bug).
        .safeAreaInset(edge: .bottom) {
            if !selectedIDs.isEmpty {
                HStack(spacing: 12) {
                    Text("\(selectedIDs.count) selected")
                        .font(.caption.weight(.medium))
                    Button("Re-analyze Selected") {
                        let ids = selectedClips.map { $0.id }
                        Task { await store.reanalyze(clipIDs: ids) }
                    }
                    .disabled(store.isWorking)
                    Button("Revert to Original Names") {
                        pendingRevertIDs = selectedClips
                            .filter { $0.canRevertToOriginal }
                            .map { $0.id }
                    }
                    .disabled(store.isWorking
                              || !selectedClips.contains { $0.canRevertToOriginal })
                    Button("Remove from Library", role: .destructive) {
                        pendingRemovalIDs = selectedClips.map { $0.id }
                    }
                    .disabled(store.isWorking)
                    Spacer()
                    Button("Clear Selection") { clearSelection() }
                }
                .controlSize(.small)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
        .inspector(isPresented: $inspectorShown) {
            Group {
                if let clip = singleSelected {
                    ClipDetailView(clip: clip,
                                   onRemove: { selectedIDs.remove(clip.id) })
                } else if selectedIDs.count > 1 {
                    multiSelectionSummary
                } else {
                    ContentUnavailableView {
                        Label("No clip selected", systemImage: "film")
                    } description: {
                        Text("Click a clip to preview it. Cmd+click or Shift+click selects several; Cmd+A selects all; clicking empty space deselects.")
                    }
                }
            }
            .inspectorColumnWidth(min: 280, ideal: 330, max: 420)
        }
    }

    private var multiSelectionSummary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("\(selectedIDs.count) clips selected",
                  systemImage: "checkmark.circle")
                .font(.headline)
            Text("Use the bar at the bottom of the Library to re-analyze, revert, or remove the selected clips. Removing from the library never touches the files.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Clear Selection") { clearSelection() }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .topLeading)
    }

    /// Blank-space click / Clear Selection: drop single and multi
    /// selection; the inspector falls back to "No clip selected".
    /// Focus stays on the grid so Cmd+A still selects all next.
    private func clearSelection() {
        selectedIDs = []
        anchorID = nil
        gridFocused = true
    }

    private func handleTap(on clip: Clip) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selectedIDs.contains(clip.id) {
                selectedIDs.remove(clip.id)
            } else {
                selectedIDs.insert(clip.id)
            }
            anchorID = clip.id
        } else if flags.contains(.shift),
                  let anchorID,
                  let anchorIndex = filtered.firstIndex(where: { $0.id == anchorID }),
                  let clipIndex = filtered.firstIndex(where: { $0.id == clip.id }) {
            let range = min(anchorIndex, clipIndex)...max(anchorIndex, clipIndex)
            selectedIDs = Set(filtered[range].map { $0.id })
        } else {
            selectedIDs = [clip.id]
            anchorID = clip.id
        }
    }

    @ViewBuilder
    private func contextMenu(for clip: Clip) -> some View {
        // Right-clicking inside a multi-selection acts on all of it;
        // right-clicking outside acts on that clip alone.
        let targets = selectedIDs.contains(clip.id) && selectedIDs.count > 1
            ? selectedClips : [clip]
        if targets.count > 1 {
            Text("\(targets.count) clips selected")
            Button("Re-analyze Selected") {
                let ids = targets.map { $0.id }
                Task { await store.reanalyze(clipIDs: ids) }
            }
            .disabled(store.isWorking)
            let revertable = targets.filter { $0.canRevertToOriginal }
            Button("Revert \(revertable.count) to Original Names") {
                pendingRevertIDs = revertable.map { $0.id }
            }
            .disabled(store.isWorking || revertable.isEmpty)
            Divider()
            Button("Remove \(targets.count) from Library", role: .destructive) {
                pendingRemovalIDs = targets.map { $0.id }
            }
        } else {
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([clip.url])
            }
            Button("Open in QuickTime") {
                NSWorkspace.shared.open(clip.url)
            }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(clip.path, forType: .string)
            }
            Divider()
            Button("Re-analyze") {
                Task { await store.reanalyze(clipID: clip.id) }
            }
            .disabled(store.isWorking || !clip.isAvailable)
            Button("Revert to Original Name") {
                pendingRevertIDs = [clip.id]
            }
            .disabled(store.isWorking || !clip.canRevertToOriginal
                      || !clip.isAvailable)
            Divider()
            Button("Remove from Library", role: .destructive) {
                pendingRemovalIDs = [clip.id]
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
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity(clip.isAvailable ? 1 : 0.45)
                } else {
                    Image(systemName: clip.isAvailable
                          ? "film" : "externaldrive.badge.exclamationmark")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 108)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Text(clip.currentFilename)
                .font(.caption.weight(.medium))
                .lineLimit(2, reservesSpace: true)
                .truncationMode(.middle)
            HStack(spacing: 6) {
                Text(clip.category)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.18))
                    .clipShape(Capsule())
                Text(statusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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
    @State private var showRevertConfirm = false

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
                    .textSelection(.enabled)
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
                if clip.analyzedAt != nil {
                    detailRow("Confidence", String(format: "%.0f%%", clip.confidence * 100))
                }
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
                detailButton("Show in Finder", disabled: !clip.isAvailable) {
                    NSWorkspace.shared.activateFileViewerSelecting([clip.url])
                }
                detailButton("Open in QuickTime", disabled: !clip.isAvailable) {
                    NSWorkspace.shared.open(clip.url)
                }
                detailButton("Copy Path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(clip.path, forType: .string)
                }
                detailButton("Re-analyze", disabled: store.isWorking || !clip.isAvailable) {
                    Task { await store.reanalyze(clipID: clip.id) }
                }
                if clip.canRevertToOriginal {
                    Button("Revert to Original Name") {
                        showRevertConfirm = true
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(store.isWorking || !clip.isAvailable)
                    .confirmationDialog(
                        "Revert to original name?",
                        isPresented: $showRevertConfirm
                    ) {
                        Button("Revert to \(clip.originalFilename)") {
                            store.revertToOriginal(clipIDs: [clip.id])
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("The file will be renamed back to \(clip.originalFilename). If that name is taken, a numbered suffix is used — nothing is overwritten.")
                    }
                }
                Button("Remove from Library", role: .destructive) {
                    showRemoveConfirm = true
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(store.isWorking)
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
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
    }

    private func detailButton(_ title: String, disabled: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .frame(maxWidth: .infinity, alignment: .leading)
            .disabled(disabled)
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
    /// Checkbox selection for Approve Selected, plus each row's
    /// edited name lifted here so bulk approve uses what the user
    /// typed, not just the original suggestion.
    @State private var selectedIDs: Set<UUID> = []
    @State private var editedNames: [UUID: String] = [:]
    @State private var pendingBulkIDs: [UUID] = []

    private var pending: [Clip] {
        store.data.clips.filter { $0.status == .needsReview }
    }

    private var selectedPending: [Clip] {
        pending.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        if pending.isEmpty {
            ContentUnavailableView {
                Label("Nothing to review", systemImage: "checkmark.seal")
            } description: {
                Text("Press Organize Now above, then suggested names appear here for your check.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                reviewHeader
                Divider()
                ScrollView {
                    VStack(spacing: 12) {
                        Text("Step 3: check each suggestion. Approve renames the actual file. Re-analyze takes a deeper look (9 frames) and suggests a new name. Cancel leaves the file untouched.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(pending) { clip in
                            ReviewRow(
                                clip: clip,
                                isSelected: selectedIDs.contains(clip.id),
                                editedName: editedNameBinding(for: clip),
                                onToggleSelect: { toggleSelect(clip.id) })
                        }
                    }
                    .padding(14)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: pending.map { $0.id }) { _, ids in
                // Approved/cancelled clips leave Review; selection and
                // edited names must not linger for clips that are gone.
                selectedIDs.formIntersection(Set(ids))
                editedNames = editedNames.filter { ids.contains($0.key) }
            }
            .confirmationDialog(
                pendingBulkIDs.count == 1
                    ? "Approve and rename 1 clip?"
                    : "Approve and rename \(pendingBulkIDs.count) clips?",
                isPresented: Binding(
                    get: { !pendingBulkIDs.isEmpty },
                    set: { if !$0 { pendingBulkIDs = [] } })
            ) {
                Button("Approve \(pendingBulkIDs.count) Clip\(pendingBulkIDs.count == 1 ? "" : "s")") {
                    store.approveMany(clipIDs: pendingBulkIDs,
                                      editedNames: editedNames)
                    selectedIDs.subtract(pendingBulkIDs)
                    pendingBulkIDs = []
                }
                Button("Cancel", role: .cancel) { pendingBulkIDs = [] }
            } message: {
                Text("The actual files will be renamed to the names shown. If a name is taken, a numbered suffix is used — nothing is overwritten. Undo Rename in the toolbar reverses the last rename; Revert to Original Name works per clip afterwards.")
            }
        }
    }

    private var reviewHeader: some View {
        HStack(spacing: 12) {
            Toggle(isOn: Binding(
                get: { !pending.isEmpty
                    && selectedPending.count == pending.count },
                set: { selectAll in
                    selectedIDs = selectAll
                        ? Set(pending.map { $0.id }) : []
                })) {
                Text(pending.count == 1
                     ? "1 clip to review"
                     : "\(pending.count) clips to review")
                    .font(.headline)
            }
            .toggleStyle(.checkbox)
            .help("Select all clips in Review")
            if !selectedPending.isEmpty {
                Text("\(selectedPending.count) selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Approve Selected") {
                pendingBulkIDs = selectedPending.map { $0.id }
            }
            .disabled(store.isWorking || selectedPending.isEmpty)
            Button("Approve All") {
                pendingBulkIDs = pending.map { $0.id }
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.isWorking || pending.isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func toggleSelect(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func editedNameBinding(for clip: Clip) -> Binding<String> {
        Binding(
            get: { editedNames[clip.id]
                ?? clip.proposedName ?? clip.currentFilename },
            set: { editedNames[clip.id] = $0 })
    }
}

struct ReviewRow: View {
    @EnvironmentObject private var store: LibraryStore
    let clip: Clip
    let isSelected: Bool
    @Binding var editedName: String
    var onToggleSelect: () -> Void = {}

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Toggle(isOn: Binding(
                get: { isSelected },
                set: { _ in onToggleSelect() })) {
                EmptyView()
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            .help("Select for Approve Selected")
            .padding(.top, 2)
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.15))
                if let thumb = store.thumbnailURL(for: clip),
                   let image = NSImage(contentsOf: thumb) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                        .font(.caption2.weight(.semibold))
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
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                HStack {
                    Button("Approve & Rename") {
                        store.approve(clipID: clip.id, editedName: editedName)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isWorking
                              || editedName.trimmingCharacters(
                                    in: .whitespacesAndNewlines).isEmpty)
                    Button("Cancel") {
                        store.cancel(clipID: clip.id)
                    }
                    .disabled(store.isWorking)
                    if store.analyzingClipIDs.contains(clip.id) {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Analyzing 9 frames…")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Button("Re-analyze") {
                            Task { await store.reanalyze(clipID: clip.id) }
                        }
                        .help("Look at more frames (9) and suggest a new name")
                        .disabled(store.isWorking || !clip.isAvailable)
                    }
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([clip.url])
                    }
                    .disabled(!clip.isAvailable)
                }
            }
        }
        .padding(12)
        .opacity(store.analyzingClipIDs.contains(clip.id) ? 0.65 : 1)
        .background(isSelected
                    ? Color.accentColor.opacity(0.10)
                    : Color.secondary.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isSelected ? Color.accentColor
                        : Color.clear, lineWidth: 1.5)
        )
        .onChange(of: clip.proposedName) { _, newName in
            // Re-analysis replaces the suggestion while this row is
            // on screen; the field resets to the new name, never
            // showing or approving the stale one.
            if let newName { editedName = newName }
        }
    }
}

// MARK: - Import

struct ImportView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Step 1: Add B-roll clips")
                    .font(.title3.weight(.semibold))
                Text("Drag video files or folders anywhere into FRAME, or choose them here. You can select many folders at once with Cmd+click — for example all your day folders — and clips in subfolders are included. Supported: MP4, MOV, M4V. Files stay where they are — FRAME never moves or deletes them. Then press Organize Now (step 2, top).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack {
                    Button {
                        presentAddPanel(store: store)
                    } label: {
                        Label("Choose Files or Folders", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isWorking)
                }
                Divider()
                Text("Folders")
                    .font(.headline)
                if store.data.folders.isEmpty {
                    Text("No folders added yet. External hard disk folders work too.")
                        .font(.callout)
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
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button("Remove Folder") {
                                store.removeFolder(folder)
                            }
                            .disabled(store.isWorking)
                        }
                        .padding(10)
                        .background(Color.secondary.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "film.stack")
                        .font(.largeTitle)
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("FRAME").font(.title3.weight(.semibold))
                        Text("AI B-roll clip organizer for macOS")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("v0.2.6").font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.15))
                        .clipShape(Capsule())
                }
                LabeledContent("Clips in library", value: "\(store.data.clips.count)")
                LabeledContent("Waiting for review",
                               value: "\(store.data.clips.filter { $0.status == .needsReview }.count)")
                LabeledContent("Folders added", value: "\(store.data.folders.count)")
            }
            Section("AI Naming") {
                if let aiNote = store.aiNote {
                    Label(aiNote, systemImage: "info.circle")
                        .foregroundStyle(.orange)
                } else {
                    Label("Ready — Apple Intelligence names clips on this Mac from 4 frames each. Low-confidence clips are automatically re-checked with 9 frames before Review.",
                          systemImage: "sparkles")
                }
                Text("AI naming needs macOS 27 with Apple Intelligence. Without it, FRAME uses basic naming and says so. Nothing is uploaded either way.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Organizing") {
                LabeledContent("Auto Organize", value: "OFF")
                Text("Nothing runs automatically. Press Organize Now when you add clips; every suggested name waits for your review and nothing is renamed without your approval.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Keep original filename as suffix (for example __C0001)",
                       isOn: suffixBinding)
                Text("Name pattern: shot_action_objects_001__original.ext — unknown parts are left out, never guessed. Applies to names suggested from now on.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Privacy & Safety") {
                Label("Analysis runs on this Mac. No cloud, no uploads.", systemImage: "lock.shield")
                Label("Originals are never deleted, moved, or overwritten. Renames are in place, collision-safe, and reversible.", systemImage: "arrow.uturn.backward.circle")
                    .font(.callout)
            }
            Section("Storage") {
                Button("Clear Thumbnail Cache") { store.clearThumbnailCache() }
                    .disabled(store.isWorking)
                Text("Thumbnails are rebuilt automatically when needed. Your clips and library data are not touched.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { store.refreshAINote() }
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

}
