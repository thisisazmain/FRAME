# Changelog

## v0.2.6 — 2026-12-26
- AI no longer guesses objects: prompt de-primed (knife examples removed), only clearly visible objects are named, and self-contradicting fields cap confidence.
- Low-confidence clips are automatically re-checked with 9 frames across the whole clip before Review.
- Re-analyze stays in place in Review with a spinner — no flicker or disappearing row.
- Import: select many folders at once (Cmd+click), subfolders included.
- Settings page rebuilt as a proper grouped macOS settings page.

## v0.2.5 — 2026-12-23

From the v0.2.4 real-Mac test (all working):

- **Approve All / Approve Selected:** Review header now has a
  select-all checkbox, per-row checkboxes, and Approve Selected /
  Approve All buttons with a confirmation showing the count. Bulk
  approve uses each row's edited name, is collision-safe, reuses the
  folder-permission grant (asked once per folder), and reports
  approved/skipped/failed. Disabled while analyzing.
- **Re-analyze in Review, deeper:** each Review row has a Re-analyze
  button beside Cancel. Every re-analyze (Review, clip menu,
  selection bar, toolbar menu) now samples 9 frames spread across
  the clip as one 3x3 contact sheet instead of 4, so the AI sees
  more of the action before naming again; the name field resets to
  the new suggestion. First-pass Organize Now stays at 4 frames.
- **Search Clips button focuses search:** the banner button (and
  Cmd+F from any section) switches to Library and puts the cursor
  in the search field, ready to type. Placeholder is now just
  "Search clips".
- **Polish:** duplicate buttons removed (banner Re-analyze button,
  Import Organize Now, Review empty-state Organize Now, inspector
  bulk buttons that duplicated the selection bar); detail-panel
  buttons share one alignment; Import typography matched to the
  rest of the app.
- Visible version label: FRAME v0.2.5. Auto Organize still OFF.

## v0.2.4 — 2026-12-23

From the v0.2.3 real-Mac test (naming now good: holding_knife,
cutting_potato_knife, side_profile):

- **Revert to Original Name:** right-click a renamed clip, use its
  detail panel, or select several (Cmd+A / Shift / Cmd+click) and
  right-click / use the selection bar to rename files back to their
  original names, with a confirmation showing the count. Collision-
  safe (numbered suffix if the original name is taken, never
  overwrites), folder-permission grant reused, Undo still works.
- **Search always visible:** the Library now has a permanent search
  field at the top (magnifier, clear button, result count, category
  filter beside it, Cmd+F focuses it) instead of a hidden toolbar
  search icon. The empty-results state keeps the field visible and
  offers Clear Search.
- **Keyword search:** every typed word must match somewhere across
  filename, original/suggested name, category, shot, action,
  subject, place, objects, tags and description; underscores count
  as spaces, partial words match ("knif" finds "knife"), best
  matches rank first. "holding knife", "cutting knife" and
  "potato knife" all find the cutting-potato clip.
- **Blank-space deselect:** clicking empty space in the Library grid
  clears the selection (implemented after v0.2.3 was pushed, ships
  here).
- Visible version label: FRAME v0.2.4. Auto Organize still OFF.

## v0.2.3 — 2026-12-23

Full UI audit after the v0.2.2 screenshot: the toolbar had a gray
square placeholder, uneven pill groups, and "1 selected" text inside
the undo pill. Root cause: fixed frames, an always-present empty
spinner slot, a disabled Stop button, and text in the toolbar fighting
macOS toolbar grouping. Fixed by simplifying, not adding:

- **Toolbar rebuilt native:** only icon buttons (Add, Organize Now,
  Re-analyze menu, Undo) plus category filter and inspector toggle.
  No fixed frames, no placeholder slots, no text in the toolbar.
  Progress spinner and Stop moved to the top banner, shown only while
  working, so the toolbar never changes shape.
- **Selection bar:** "N selected" and bulk Re-analyze / Remove /
  Clear Selection now appear in a bar at the bottom of the Library,
  not inside a toolbar pill.
- **Audit fixes:** Cmd+A no longer hijacks Select All in text fields
  (it selects clips when the grid is focused); cancelled clips no
  longer loop back into Organize Now or the banner step; a category
  filter that disappears resets to All instead of rendering blank;
  empty search/category state offers a clear button; clip cards keep
  equal height (reserved filename lines), thumbnails fill their frame,
  unavailable clips are dimmed with a drive icon; Review rows never
  approve a stale name after re-analysis, Approve is disabled for an
  empty name or while analyzing; the dead "review unsure" Settings
  toggle and disabled Auto Organize switch were replaced with honest
  text; dropping several files is one add, not racing adds; an
  unreadable library file is kept aside instead of overwritten;
  sidebar selection can no longer end up empty; AI status refreshes
  when Settings opens.
- Visible version label: FRAME v0.2.3. Auto Organize still OFF.

## v0.2.2 — 2026-12-23

Fixes from the v0.2.1 real-Mac test.

- **No more blue panel border:** the Library grid no longer draws a
  focus ring around the whole panel; selection highlight is on the
  individual clip cards only. Delete and Cmd+A still work.
- **Multi-select:** Cmd+click toggles, Shift+click selects a range,
  Cmd+A selects all visible clips. Selected count in the toolbar,
  bulk Remove from Library (files untouched) and Re-analyze Selected
  in the context menu and inspector.
- **Toolbar stability:** fixed-size icon buttons; the progress
  spinner and Stop button keep their slots while idle, so the
  toolbar no longer shifts or looks asymmetrical while analyzing.
- **Re-analyze button timing:** the banner "Re-analyze clips without
  AI naming" button only appears when idle, never during analysis.
- **Specific naming + search keywords:** the AI is instructed to name
  specific objects (knife, potato, mug) and never generic words
  (object, item, thing, person); generic words and confidence words
  are also filtered out in code, tags are de-duplicated (no more
  "front, front, front, front, object, glasses, high"), and tags now
  include searchable phrases like "holding knife" and
  "cutting potato". Search covers filename, suggested name, category,
  shot, action, objects, tags and description.
- **Review layout:** empty Review no longer leaves a blank area above
  the step banner; the banner stays at the top and the empty state
  centers in the remaining space.
- **Polish:** sidebar version is smaller and secondary; typography,
  spacing and chip styles made consistent across Library, Review,
  Import and Settings.
- Visible version label: FRAME v0.2.2. Auto Organize still OFF.

## v0.2.1 — 2026-12-23

Fixes from the v0.2.0 real-Mac test (AI naming itself worked).

- **Remove from Library:** right-click a clip, use its detail panel, or
  select it and press Delete. Confirmation explains the file itself
  stays untouched — only FRAME's library entry is removed.
- **Re-analyze All:** clips processed by v0.1.0 basic naming are no
  longer skipped forever. Organize Now re-analyzes clips without AI
  naming when AI is ready; the banner and toolbar Re-analyze menu offer
  "Re-analyze clips without AI naming" and "Re-analyze All Clips".
  Already AI-analyzed unchanged clips are still skipped.
- **Approve rename permission fix:** when a clip was added as a single
  file, renaming needs access to its folder (macOS sandbox). FRAME now
  asks once to grant access to that folder, remembers it, and retries
  the rename. Same for Undo Rename. Cancelling renames nothing and says
  so plainly.
- **Shot angle tuning:** prompt now defines side_profile (face in
  profile, looking to frame edge) vs front (facing camera) and the
  other angles, after a side-profile clip was named "front".
- Visible version label: FRAME v0.2.1. Auto Organize still OFF.

## v0.2.0 — 2026-12-23

Real AI naming plus fixes from the v0.1.0 real-Mac test.

- **AI naming (Apple Foundation Models, macOS 27):** 4 frames per clip,
  dark/log frames lifted, one contact sheet, structured result — shot
  angle, action, subject, objects, place, category, tags, confidence,
  one-sentence description. Names like
  `side_profile_working_laptop_drinking_mug_001__C0781.mp4`.
  On-device only; without macOS 27/Apple Intelligence it falls back to
  basic Vision naming with a plain note. Low confidence = unsure.
- **Crash fix:** clip preview no longer uses SwiftUI VideoPlayer
  (crashed on click); embedded AVPlayerView with clean teardown,
  plus Open in QuickTime.
- **Guided flow:** step banner 1 Add clips -> 2 Organize Now ->
  3 Review names -> 4 Search & use, one next-step button
  ("Review N clips" goes straight to Review), Review count badge
  in the sidebar, clear empty states, Stop button while analyzing.
- **Official macOS UI:** native toolbar (Add Clips Cmd+O, Organize Now
  Cmd+R, Undo), toolbar search, inspector clip details, context menus,
  grouped Settings with AI status, Settings scene (Cmd+,).
- **New app icon:** deep navy, orange frame marks, white play triangle
  (generated by `tools/make_icon.py`).
- v0.1.0 library data still loads (backward-compatible decoding).
- Build workflow now uses the xcode-27 runner; artifact FRAME-v0.2.0.
- Visible version label: FRAME v0.2.0. Auto Organize still OFF.

## v0.1.0 — 2026-12-23

First prototype.

- Library with thumbnail grid, search, category filter, preview playback,
  drag clip out to other apps, Show in Finder, Copy Path.
- Import by drag-and-drop and file/folder selector; recursive scan of
  MP4/MOV/M4V; external-drive folders; missing folders shown unavailable.
- On-device analysis: sampled frames + Apple Vision labels, category and
  tags, confidence, unsure clips marked for review.
- Review screen: approve/edit/cancel suggested names; safe in-place rename
  of the actual file, collision suffixes, never overwrite, undo last rename.
- Incremental processing with sampled content fingerprint; unchanged
  processed clips are skipped; renamed-outside clips reconciled.
- Organize Now always works. Auto Organize OFF by default and shown disabled
  in v0.1.0 (monitoring comes in a later version). No cloud.
- Settings: original-name suffix toggle, review toggle, thumbnail cache clear.
- Visible version label: FRAME v0.1.0.
