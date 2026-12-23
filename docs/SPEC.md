# SHELMS — MVP Specification

## 1. Problem

- ELMS downloads often have generic, similar filenames (e.g. `02 Handout 01.pdf`) across subjects, so a collection of downloads quickly becomes hard to search.
- Reopening a handout through ELMS needs internet, login, and multi-factor authentication. In the owner's experience it can be slow or error out at busy times, and not every student has stable internet. (To be backed by classmate survey data in the case study.)
- Existing organizer apps need accounts, payment, or show ads, and aren't built around Subject → Module → Handout.

## 2. Product boundary

Workflow: **download from ELMS (outside SHELMS) → import → organize → find → read offline.**

SHELMS does not log in to, scrape, download from, or sync with ELMS. Students still need ELMS to get new handouts.

## 3. MVP features

Priority: **M** = must, **S** = should (cheap, include unless it blocks a must).

### Subjects
- **M** Create, rename, delete a subject.
- **M** Reorder subjects (drag).

### Modules
- **M** Create, rename, delete a module inside a subject.
- **M** Reorder modules within a subject.
- **M** Move a module to another subject (its handouts go with it).

### Handouts
- **M** Import one or more PDFs into a module (multi-select picker).
- **M** On import, review screen: each file gets a name. A handout's name always starts with its subject, locked: the field shows "Math – " and the student types only the rest ("Math – Limits"), or leaves it blank ("Math") — D30. The original filename is shown under it. Name field is the focus — renaming is the point of the app.
- **M** Rename a handout: only the part after the locked subject part. The subject part always follows the handout's current subject (after a move or a subject rename) — D30. The original filename is kept and shown in handout details.
- **M** Reorder handouts within a module.
- **M** Move a handout to another module (any subject).
- **M** Delete a handout (removes record + app copy; the student's original file is untouched).
- **M** Duplicate detection on import (see §5).
- **S** Search all handouts by name (own part or subject name) or original filename; each result shows `Subject › Module`.

### Reader
- **M** Open a handout in the built-in reader (pdfrx) — zoom, scroll, page indicator.
- **S** Reopen at the last page read.

### Offline / privacy
Three separate requirements:
- **M** No internet needed for any feature: everything works in airplane mode.
- **M** No INTERNET permission in the release APK. Verify this on the merged manifest, not just the source. This enforces the rule above, and no account, analytics, or ads can work without it anyway.
- **M** No cloud backup: Android Auto Backup is disabled (D10).

## 4. Data model (drift)

```
subjects
  id            INTEGER PK
  name          TEXT NOT NULL
  sort_order    INTEGER NOT NULL
  created_at    DATETIME NOT NULL

modules
  id            INTEGER PK
  subject_id    INTEGER NOT NULL → subjects.id ON DELETE CASCADE
  name          TEXT NOT NULL
  sort_order    INTEGER NOT NULL
  created_at    DATETIME NOT NULL

handouts
  id                 INTEGER PK
  module_id          INTEGER NOT NULL → modules.id ON DELETE CASCADE
  own_name           TEXT NOT NULL   -- student's part only, may be '' (D30; was display_name before v3)
  original_filename  TEXT NOT NULL      -- e.g. "02 Handout 01.pdf"
  stored_filename    TEXT NOT NULL UNIQUE  -- e.g. "3f2a…c1.pdf" (uuid)
  sha256             TEXT NOT NULL      -- for duplicate detection
  size_bytes         INTEGER NOT NULL
  page_count         INTEGER            -- filled on first open if not known at import
  sort_order         INTEGER NOT NULL
  imported_at        DATETIME NOT NULL
  last_opened_at     DATETIME
  last_page          INTEGER            -- S: resume reading
```

- Enable foreign keys (`PRAGMA foreign_keys = ON`) in drift's `beforeOpen`.
- Name rules: trimmed, 1–100 chars. Exception, handouts (D30): only the student's own part is stored, trimmed, 0–100 chars; the shown name is `‹Subject› – ‹own part›`, or just `‹Subject›` if empty. Duplicate names are allowed (the student may want them) but sibling subjects/modules with identical names get a soft warning.
- New items get `sort_order = max + 1` (appear at the bottom).
- Set up drift schema versioning and migrations from day one — phase 2 adds tables.

## 5. Import pipeline

For each picked file:

1. **Pick** with `file_picker` (PDF filter, multi-select). The picker gives a temporary cached copy; treat it as temporary.
2. **Validate**: first bytes must be `%PDF-` (a quick check only), then open it with pdfrx and read the page count. If either step fails, reject the file: "‹name› isn't a readable PDF." The page count is saved to `page_count`.
3. **Hash**: stream SHA-256 (don't load the whole file into memory).
4. **Duplicate check**: if `sha256` already exists → "Already in SHELMS as ‹display name› (‹Subject › Module›)." Options: **Skip** (default) / **Import anyway**.
5. **Copy** to `handouts/<uuid>.pdf.tmp`, then rename to `<uuid>.pdf`.
6. **Insert** the DB row. If the insert fails, delete the copied file.
7. Clear the picker's temporary files.

Multi-file import: one failure doesn't stop the others. Finish with a summary: "Imported 4, skipped 1 duplicate, 1 failed (not a PDF)."

No size limit, but copy and hash must stream. If storage is full, fail that file with a clear message.

**Startup cleanup** (run on every launch):
- Delete leftover `*.tmp` files only. These are never referenced by the DB.
- Do **not** auto-delete `.pdf` files that have no DB row. If the database is ever lost, reset, or fails to load, a "delete orphans" pass would wipe every handout. A rare stray file from a crash is a cheaper failure than that.
- Never delete DB rows here. Rows whose file is missing are shown as "File missing" in the UI.

## 6. Delete & error behavior

| Action | Confirmation text must say | Effect |
|---|---|---|
| Delete handout | "Removes ‹name› from SHELMS. Your original download is not affected." | Delete row, then delete file. |
| Delete module | "Deletes ‹module› and its N handouts." | Cascade rows, delete their files. |
| Delete subject | "Deletes ‹subject›, its M modules and N handouts." | Cascade rows, delete their files. |

No trash/undo in MVP. Delete files only after the DB transaction commits. If a file delete fails, the file is left in place and nothing else breaks. Test each failure point: copy fails, insert fails, file delete fails.

| Situation | Behavior |
|---|---|
| File missing / unreadable | Handout row shows "File missing". Tapping offers **Replace file** (pick a PDF, keep name + location) or **Remove**. |
| PDF fails to render (corrupt, password-protected) | Reader shows an error screen with **Back**. Password-protected PDFs are a known limitation. |
| Empty subject / module / no subjects | Empty state with the obvious next action ("Add your first subject", "Import handouts"). |

## 7. Screens

1. **Subjects** (home) — list, add, rename, reorder, delete; search icon.
2. **Modules** of a subject — same actions + move to subject.
3. **Handouts** of a module — list (display name, page count/size), import button, rename, move, reorder, delete, details (shows original filename, import date, size).
4. **Import review** — editable names for picked files, confirm.
5. **Reader** — pdfrx viewer, title = display name.
6. **Search** — results across all handouts.

Navigation is a simple push stack with the current Subject/Module in the app bar. No bottom nav, no settings screen in MVP (nothing to configure yet).

## 8. Deferred — phase 2 (context only: do NOT build, do NOT design for)

The MVP decisions are justified on their own (e.g. never modifying PDFs, schema migrations). None of them exist to serve these features.

Only after the MVP is done and used:
- Highlights and page-anchored notes stored in the DB (keyed by `handout_id` + page), never written into the PDF; per-handout recap of highlights in page order.
- Pomodoro timer tied to a handout/subject (foreground service + ongoing notification).
- Study session log: one row per session (subject, start, end, completed/abandoned).
- To-do items linked to a subject or handout.

Out of scope entirely: document editor/export, media player, cloud sync, accounts, iOS, any ELMS integration, AI features.

## 9. Build order

Each milestone ends with `flutter analyze` clean, tests passing, and a manual check on a real phone.

- **M0 Scaffold** — project, dependencies, folder layout, release APK builds, INTERNET permission check passes.
- **M1 Data layer** — drift tables, repositories (CRUD, reorder, move, cascade), unit tests.
- **M2 Subjects & modules UI** — screens, dialogs, reorder, move, empty states.
- **M3 Import** — pipeline from §5, review screen, duplicate handling, .tmp cleanup, failure-path tests with temp dirs.
- **M4 Reader** — open handout, error screen, page count, resume last page.
- **M5 Handout management** — rename, move, reorder, delete, details, missing-file handling.
- **M6 Search & polish** — search, consistent feedback messages, airplane-mode test pass.

## 10. Definition of done (MVP)

On a real Android phone in airplane mode, a student can:
1. Create a subject and module, import 5 ELMS PDFs in one go, and name them during import.
2. Close and reopen the app; everything is still there.
3. Delete the originals from Downloads; all handouts still open.
4. Find a handout by name via search in under 10 seconds.
5. Move, rename, reorder, and delete items with clear confirmations.
6. Import the same PDF again and get warned.

And: the release APK declares no INTERNET permission.
