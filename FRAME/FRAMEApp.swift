import SwiftUI

@main
struct FRAMEApp: App {
    @StateObject private var store = LibraryStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 980, minHeight: 620)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Clips...") {
                    presentAddPanel(store: store)
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(after: .textEditing) {
                Button("Find Clips") {
                    NotificationCenter.default
                        .post(name: .frameFocusSearch, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)
            }
            CommandGroup(after: .pasteboard) {
                Button("Select All Clips") {
                    NotificationCenter.default
                        .post(name: .frameSelectAllClips, object: nil)
                }
                // No Cmd+A shortcut here: it would hijack Select All
                // in the search field and Review name fields. Cmd+A
                // selects clips when the Library grid is focused.
            }
            CommandMenu("Organize") {
                Button("Organize Now") {
                    Task { await store.organizeNow() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(store.isWorking)
                Button("Undo Rename") {
                    store.undoLastRename()
                }
                .disabled(!store.canUndo || store.isWorking)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(store)
                .frame(width: 520, height: 560)
        }
    }
}
