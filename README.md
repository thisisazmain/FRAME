# FRAME v0.1.0

A clip organizer for editing. FRAME looks at your B-roll clips, suggests a
descriptive name and category for each one, and lets you search your clips
(for example "overhead") and drag the right shot into DaVinci Resolve —
instead of opening clips one by one while editing.

Private prototype. Video clips only. macOS 14+, Apple Silicon.

## How it works

1. Add clips by drag-and-drop, or choose files/a folder (external hard disk OK).
2. Press **Organize Now**. Nothing runs automatically.
3. FRAME samples frames from each new clip and analyzes them on this Mac
   (Apple Vision). Already-processed unchanged clips are skipped.
4. In **Review**, check each suggestion. Approve renames the actual file in
   place; Cancel leaves it untouched. Unsure clips are marked for your check.
5. In **Library**, search and filter clips, preview them, drag them into
   DaVinci Resolve, or Show in Finder. Undo Rename restores the last name.

Names look like `overhead_table_coffee_001__C0001.mp4` — unknown parts are
left out, never guessed, and the original filename stays as a suffix.

## Safety

- **Auto Organize is OFF.** Folder monitoring is not in v0.1.0; the switch is
  shown disabled with a plain explanation. Organize Now always works.
- No cloud, no uploads. Analysis is on-device.
- Originals are never deleted, moved, or overwritten. Rename is in place,
  collision-safe, recorded, and undoable.
- Unplug the drive and clips show as unavailable — library data is kept.

## Honest limits of v0.1.0

- Analysis is Apple Vision frame labels. It can suggest subject, category and
  tags, but it cannot reliably prove camera movement (push-in, pan, orbit),
  so movement stays "unknown" and out of the name until a later version.
  Naming quality on real footage still needs testing with copied clips.
- Supported formats: MP4, MOV, M4V that macOS can decode. No MKV/AVI promise.
- Library data is a portable JSON file in Application Support in v0.1.0
  (a deviation from the spec's SQLite, chosen for prototype simplicity and
  portability toward a future Windows version; the store is isolated in
  `Store.swift` so SQLite can replace it). Thumbnails are cached in Caches.
- The GitHub build is ad-hoc signed (not notarized), so first launch may need right-click → Open.
  App Sandbox entitlements are included; sandbox/bookmark behaviour must be verified on a real Mac.

## Build route

No hand-edited Xcode project. `project.yml` (XcodeGen) generates it.

- GitHub Actions (`.github/workflows/build.yml`): macos-latest runner installs
  XcodeGen, generates the project, runs unit tests, builds Release ad-hoc signed,
  uploads `FRAME-v0.1.0.zip` as an artifact.
- Locally on a Mac with Xcode: `brew install xcodegen && xcodegen generate`,
  then open `FRAME.xcodeproj`.

Full approved spec: `docs/SPEC.md`. Changes: `CHANGELOG.md`.
