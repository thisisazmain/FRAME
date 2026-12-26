# FRAME — AI B-roll Clip Organizer for macOS

I kept wasting time opening B-roll clips one by one while editing, just to find one shot. So I made FRAME. It looks at your clips, suggests a clear name and category for each one, and then you can search something like “holding knife” and drag the right shot straight into DaVinci Resolve.

It's free and open source. Video clips only. macOS 14+ on Apple Silicon, and the AI naming needs macOS 27 with Apple Intelligence.

<p align="center"><img src="docs/screenshots/frame-cover.png" alt="FRAME — AI B-roll clip organizer for macOS, find the right shot without opening clips one by one" width="900"></p>

## Download

[Download FRAME for Mac](https://github.com/thisisazmain/FRAME/releases/latest) — get `FRAME-v0.2.6.dmg`, drag FRAME into Applications, then right-click FRAME and choose Open the first time (not notarized yet). Apple Silicon, macOS 14+. AI naming needs macOS 27 with Apple Intelligence.

## How it works

1. Add clips by drag-and-drop, or choose files/a folder (external hard disk OK).
2. Press **Organize Now**. Nothing runs automatically. The banner at the
   top always shows the next step: 1 Add clips, 2 Organize Now,
   3 Review names, 4 Search & use.
3. FRAME samples 4 frames from each new clip, lifts dark/log frames so
   they are readable, combines them into one contact sheet, and asks
   Apple Intelligence (Foundation Models, on this Mac) what the subject
   is doing, which objects are involved, the shot angle, place, category
   and tags. Already AI-analyzed unchanged clips are skipped; clips that
   only got basic naming from an older version are analyzed again, and
   **Re-analyze** (toolbar menu, clip menu, or in Review) re-runs AI
   naming with a deeper look: 9 frames instead of 4.
4. In **Review**, check each suggestion. Approve renames the actual file in
   place; Cancel leaves it untouched; **Re-analyze** beside Cancel looks
   at more frames (9) and suggests a new name. When everything looks
   right, **Approve All** renames every pending clip at once, or tick
   checkboxes and **Approve Selected** (both ask first, with the count).
   Unsure clips are marked for your check.
5. In **Library**, search and filter clips, preview them, drag them into
   DaVinci Resolve, or Show in Finder. Undo Rename restores the last name.
   The search field is always visible at the top of the Library
   (Cmd+F focuses it); every word you type must match somewhere in a
   clip's name, objects, tags or description, so "holding knife",
   "cutting knife" and "potato knife" all find the right clip.
   Made a mistake renaming? Right-click a renamed clip — or select
   several (Cmd+A) and right-click — and choose **Revert to Original
   Name** to rename files back, collision-safe. Clicking empty space
   in the Library deselects.
   Right-click a clip (or use its detail panel, or select it and press
   Delete) to **Remove from Library** — the file itself is never touched.
   Cmd+click / Shift+click / Cmd+A (with the Library grid focused)
   select several clips at once; the selection bar at the bottom offers
   bulk Remove or Re-analyze. While analyzing, progress and Stop are in
   the top banner.
   If a clip was added as a single file and renaming needs folder
   permission, FRAME asks you to grant access to its folder once, then
   renames. Nothing is renamed without that grant.

Names look like `side_profile_working_laptop_drinking_mug_001__C0781.mp4`
(shot, action, objects) — unknown parts are left out, never guessed, and
the original filename stays as a suffix. Objects are named specifically
(knife, potato, mug — never just "object"), and search understands
actions, objects and keyword phrases: try "knife", "holding knife",
"cutting potato", "overhead".

## AI naming

- Needs **macOS 27 with Apple Intelligence**. The model runs on-device;
  frames never leave the Mac. No cloud, no uploads, no API key, no model
  download inside FRAME.
- If AI naming is unavailable (older macOS, Apple Intelligence off or
  unable to look at images), FRAME falls back to basic Apple Vision
  naming and shows a plain note in the banner and Settings.
- Low-confidence AI results are marked "unsure — check" in Review.
  You always approve or cancel before any file is renamed.

## Safety

- **Auto Organize is OFF.** Folder monitoring is not in v0.2.6; it is
  shown as OFF with a plain explanation. Organize Now always works.
- No cloud, no uploads. Analysis is on-device.
- Originals are never deleted, moved, or overwritten. Rename is in place,
  collision-safe, recorded, and undoable.
- Unplug the drive and clips show as unavailable — library data is kept.

## Honest limits of v0.2.6

- AI naming quality depends on Apple's on-device model. It was proven on
  one real clip before building (correctly read "working on a laptop
  while drinking from a mug; side view" from a 4-frame contact sheet),
  but dark, fast, or multi-shot clips can still be wrong — that is why
  Review and "unsure" marking exist. Test with copied clips first.
- Camera movement (push-in, pan, orbit) is still not proven from frames,
  so it stays out of names until a later version.
- Supported formats: MP4, MOV, M4V that macOS can decode. No MKV/AVI promise.
- Library data is a portable JSON file in Application Support
  (a deviation from the spec's SQLite, chosen for prototype simplicity and
  portability toward a future Windows version; the store is isolated in
  `Store.swift` so SQLite can replace it). Thumbnails are cached in Caches.
- The GitHub build is ad-hoc signed (not notarized), so first launch may need right-click → Open.
  App Sandbox entitlements are included; sandbox/bookmark behaviour must be verified on a real Mac.

## Build route

No hand-edited Xcode project. `project.yml` (XcodeGen) generates it.

- GitHub Actions (`.github/workflows/build.yml`): xcode-27 runner
  (macOS 27 SDK, needed for Foundation Models image prompts) installs
  XcodeGen, generates the project, runs unit tests, builds Release ad-hoc
  signed, uploads `FRAME-v0.2.6.zip` as an artifact. Building needs
  Xcode 27; the app itself still runs on macOS 14+ with basic naming.
- Locally on a Mac with Xcode: `brew install xcodegen && xcodegen generate`,
  then open `FRAME.xcodeproj`.

Full approved spec: `docs/SPEC.md`. Changes: `CHANGELOG.md`.


## FAQ

**Is FRAME free?**
Yes — free and open source.

**Does my footage get uploaded anywhere?**
No. AI naming runs on your Mac with Apple Intelligence. Cloud AI is off by default, and your clips stay where they are — FRAME never moves or deletes them.

**Will it rename my files without asking?**
No. Nothing runs automatically. You press Organize Now, review every suggested name, and only approved clips are renamed in place. You can revert to the original name anytime.

**What do I need?**
macOS 14+ on Apple Silicon. AI naming needs macOS 27 with Apple Intelligence.

**Which editors does it work with?**
Search your clips in FRAME and drag the right shot into DaVinci Resolve, or Show in Finder to use it anywhere.

Made by [thisisazmain](https://github.com/thisisazmain).
<p align="center"><img src="docs/screenshots/frame-cover.png" alt="FRAME — AI B-roll clip organizer for macOS, find the right shot without opening clips one 
