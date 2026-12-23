# Changelog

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
