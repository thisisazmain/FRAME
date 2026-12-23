# FRAME — Final Spec (for approval, not built yet)
Version: spec v1 · 2026-12-23 · Status: APPROVED by user 2026-12-23, waiting for their go to build · No code written
Sources: user's brief (8 docs) + user's corrections/decisions 2026-12-23 + analysis

## 1. What FRAME is
A clip organizer for editing. A filmmaker shoots lots of B-roll; while editing they
currently hunt through clips one by one. FRAME understands each clip, names and
categorizes it, and lets them search ("overhead") and see matching clips instantly,
then drag the clip into DaVinci Resolve. It is a mini Finder/file manager for
videos. Folders are only how clips get in — not the point of the app.
For a general person: any camera, any phone, variety filmmaking, no fixed niche.
**Video clips only. No photos/images in the prototype.**

## 2. Key features (in priority order)
1. **AI naming + categorizing (main feature).** User does not rename one by one.
   AI analyzes multiple frames + motion, proposes a descriptive name and category;
   user just checks. If AI cannot tell what a clip is about, it shows a
   recommendation marked unsure — user approves, edits, or cancels. Never invents.
2. **Search + preview while editing.** Search by words ("overhead", "table",
   "walking"), filter by category / shot type / camera movement / duration /
   orientation / status. Results as thumbnail grid, hover/click preview playback.
3. **Use the found clip:** drag straight into DaVinci Resolve (and other editors),
   Show in Finder, copy path. Preview inside FRAME.
4. **Rename the actual files** on Mac/external drive, in place, safely, with undo.
5. **Add clips both ways:** drag-and-drop files/folders, and file/folder selector.
6. **Incremental:** already-processed unchanged clips are skipped, never
   re-analyzed; only new/changed clips are processed (or explicit Re-analyze).
7. **Optional Auto Organize** (later milestone): monitor chosen folders for new
   clips. **OFF by default**, strictly opt-in. Manual Organize Now always works.

## 3. Naming
Pattern (configurable template, this is default):
`{shot}_{movement}_{subject}_{action_or_place}_{sequence}__{original}.{ext}`
Examples:
- `overhead_pushin_table_coffee_001__C0001.mp4`
- `closeup_static_eye_looking_sideways_001__C0042.mp4`
- `wide_pan_mountain_landscape_001__DJI_0031.mov`
Rules: lowercase, ASCII-safe, underscores, empty/unknown fields removed (never
filled with guesses), original filename kept as suffix for traceability and
Resolve relinking, extension preserved exactly, deterministic `_001` sequence,
case-insensitive collision check, **never overwrite**, 255-byte limit respected.

## 4. Categories & tags
Flexible, general, variety-filmmaking friendly. AI suggests; user can rename,
merge, create own categories; user edits are never overwritten by rescans.
Dimensions kept separate (a clip has one value per dimension + free tags):
- Category/niche: e.g. lifestyle, workspace, travel, nature, street, food,
  product, people, home, city… (AI-created from clips, user-editable, not fixed)
- Shot type: extreme wide / wide / medium / close-up / extreme close-up / macro / overhead-top-down
- Camera movement: static, push-in, pull-out, pan, tilt, orbit, tracking,
  handheld, gimbal, drone/aerial, unknown
- Subject + action, place/environment, lighting/mood (only if visible)
- Technical: duration, resolution, fps, orientation, codec, date, source device if in metadata

## 5. Analysis (honest AI)
- Sample multiple frames across the clip (not first frame only) + motion between
  frames for camera-vs-subject movement. Shot size from subject size in frame.
- Flat/log or HDR frames are tone-converted for analysis only (originals untouched);
  conversion is automatic/generic with an optional selector — **never fixed to
  Sony or any one camera/profile**.
- Providers behind one protocol, best available on that Mac, detected at runtime:
  Vision/Core ML signals (always, offline) → optional downloadable local VLM for
  rich descriptions → Apple Foundation Models where OS/hardware allow → cloud only
  with explicit consent, **OFF by default**. Mock provider for tests only, labelled.
- Confidence per field from agreement across frames; low confidence = "needs your
  check" recommendation, not silent rename. Unknown beats invented.
- Naming quality is measured on copies of the user's real clips before promises.

## 6. Safety (non-negotiable)
- Auto Organize OFF by default: no monitoring, no scan-on-launch, no auto-queue.
- Organize Now always available. Cloud AI OFF by default, explicit consent only.
- Never delete, move, or overwrite originals. Rename in place only.
- Rename is planned then executed, recorded, undoable (undo only if original name
  is free); partial failures reported per file; recovery after quit/crash.
- Warn: renaming clips already used in an edit can break timeline links —
  recommend organizing at ingest; original-name suffix helps relink.
- Wait for files still copying (stable size/time) before processing.
- Local-first privacy: no footage/paths in logs or analytics; API keys in Keychain.

## 7. Library, external drive, future Windows
- Clips may live on Mac or **external hard disk** (Mac storage is short).
  Disk unplugged = clips shown unavailable, never removed; reconnect reconciles.
- Data is portable by design: relative paths from library root, content
  fingerprint identity (not Mac-only IDs alone), categories/tags/descriptions in
  a portable library store that can live on the drive / be exported (JSON/CSV).
- **Windows version later, not now** — same drive, same names/categories readable.
  No Windows code in the prototype; no design choice may block it.
- Database: SQLite + migrations + FTS5 search; thumbnails cached separately and
  regenerable; queue persists across relaunch; bounded concurrency (start: 1).

## 8. Screens
Library/Search (main screen: grid, search, filters, preview) · Review
(recommendations to approve/edit/cancel, batch approve high-confidence only) ·
Clip Details (preview, name, category, tags, confidence, history, undo) ·
Import (drag-drop + selector, folders, drive status) · Queue (progress,
pause/resume/retry, plain failure reasons) · Settings (Auto Organize OFF,
rename behaviour, naming template, AI provider/download, cache).
Professional, restrained, native macOS, keyboard accessible, real progress only.

## 9. Platform & build route
Native macOS Swift + SwiftUI, Apple Silicon; deployment target macOS 14+ for
general users, newer AI features gated by runtime availability checks.
User's Mac: M1, latest macOS update. Exact RAM/version not required from user —
app detects capability and stays conservative.
Build/test: GitHub Actions macOS runner (Muse's computer is Linux, no Xcode),
unsigned DMG, user tests on real Mac. Repo public/private: to decide at build time
(public = free macOS build minutes, like the user's other tools).
Formats v1: MP4/MOV/M4V that AVFoundation decodes; unsupported reported clearly
(no MKV/AVI promise). Any camera/phone footage welcome; tested with real copies.

## 10. Milestones (build only when user says go; test + show each)
- M0 Decisions/repo/build pipeline proof (empty app builds on runner + user's Mac)
- M1 App shell: Library/Search + Review + Settings, Auto Organize visibly OFF
- M2 Import: drag-drop + selector, folder/drive scan, stable-file check
- M3 Metadata + thumbnails + preview; originals untouched (hash-verified in tests)
- M4 Database + incremental identity (scan twice = no duplicate work)
- M5 Analysis provider (Vision first; VLM download when proven needed)
- M6 Naming + safe rename + approve/cancel review + undo
- M7 Queue + Organize Now end-to-end
- M8 Search/filters/drag-to-Resolve polish — **v0.1 usable prototype**
- Later: Auto Organize monitoring, VLM descriptions, quality/duplicate checks,
  multi-shot segments, semantic search, Windows version

## 11. Acceptance highlights
Fresh install: Auto Organize OFF, nothing runs. Add clips: still OFF.
Organize Now while OFF: works. Second run unchanged: all skipped, no AI rerun.
Unsure clip: recommendation shown, nothing renamed until approved.
Name collision: suffix, never overwrite. Undo restores original name.
Search "overhead": overhead clips shown, previewable, draggable to Resolve.
Drive unplugged: library intact, clips unavailable. Relaunch: state preserved.

## 12. Out of scope (prototype)
Photos/images · Windows app · cloud sync/upload · moving clips into category
folders · video editing/timeline · face identity · duplicate deletion ·
background helper after quit · mobile app.
