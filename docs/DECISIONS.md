# Decision Log

Each decision: what was chosen, and why. Add new ones at the bottom once the owner approves.

**D1 — Flutter, Android only.** The owner has no Mac, so iOS can't be built or tested. Flutter keeps iOS possible later without a rewrite.

**D2 — Import copies the PDF into app-private storage.** Students clear Downloads; a reference to the original would break. Android file-picker URIs are also not guaranteed to stay readable. Cost: each handout uses storage twice until the student deletes the original.

**D3 — Display name stored in the DB; file stored under a UUID name.** Renaming never touches the file, so it can't break or corrupt anything. The original filename is kept so the student can match a handout to what ELMS showed.

**D4 — drift (SQLite) for persistence.** Data is relational (Subject → Module → Handout). drift gives type-safe queries, foreign keys with cascade, reactive `watch` queries for the UI, and proper schema migrations for any future change. Cost: a build_runner code-gen step.

**D5 — pdfrx for reading.** Actively maintained, PDFium-based, renders local files fully offline. Includes zoom, scrolling, and page navigation.

**D6 — Duplicate detection by SHA-256 hash.** ELMS filenames repeat across subjects, so filename comparison would give false positives. A content hash catches the real case: "did I already import this?" Default action is Skip.

**D7 — Deleting a subject/module cascades, with a count in the confirmation.** Blocking deletion of non-empty items would force the student to empty them one by one. No trash/undo in MVP; the confirmation dialog is the safety net.

**D8 — Deleting a handout removes its app copy.** Keeping the file after the record is gone would just waste storage with no way to reach it. The student's original download is never touched.

**D9 — No INTERNET permission in the release build.** This makes "fully offline, nothing leaves the device" a verifiable fact, not a promise — useful for the case study.

**D10 — Android Auto Backup disabled (`allowBackup="false"`). Approved 2026-11-18.** Auto Backup would upload app data to the student's Google Drive (contradicting "nothing leaves the device"), and it has a 25 MB per-app cap that a handout library will exceed anyway. Known limitation: data does not survive a phone reset. A manual export/import backup is a candidate post-MVP feature.
*Device-to-device transfer is kept on purpose:* on Android 12+, `allowBackup="false"` stops cloud backup but not D2D transfer (copying to a new phone by cable or locally). No `dataExtractionRules` were added. D2D never touches the cloud, and it lets the library survive a phone switch.

**D16 — pdfrx stays on 2.4.x for now.** pdfrx 2.5+ needs Flutter ≥ 3.47; the workstation has Flutter 3.44.5 and the owner chose not to upgrade the toolchain mid-project. 2.4.x renders local PDFs offline, which is all M4 needs. Its widgets still use Flutter's Material (the `material_ui` change starts at 2.5). Revisit if 2.4.x lacks something we need, or once Flutter is upgraded.

**D11 — Search included in MVP.** The core problem is that handouts become unsearchable. Search over display name + original filename is one query and one screen.

**D12 — Resume last page included in MVP.** One column and one callback; directly supports studying a handout across sessions.

**D13 — Riverpod for state, no code-gen.** Mainstream, well documented, works cleanly with drift streams. Skipping riverpod_generator avoids a second code-gen system.

**D14 — No automatic deletion of orphaned PDFs.** Only `.tmp` files are cleaned at startup. Deleting "files with no DB row" is catastrophic if the DB is ever lost or fails to load. Stray files from rare crashes are an acceptable cost.

**D15 — Import validation opens the PDF, not just the header.** The `%PDF-` check is fast but proves little. Opening it with pdfrx confirms it renders and gives the page count.

**D17 — Import: duplicates inside one batch are caught too.** If the same PDF is picked twice in one import, the second copy is flagged ("Same file as ‹name› above") and skipped by default, like a duplicate already in SHELMS (D6). Without this, both would import because neither is in the DB yet.

**D18 — Import: password-protected PDFs get their own message.** "‹name› is password-protected. SHELMS can’t open those yet" instead of "isn’t a readable PDF", so the student knows the file isn’t broken. Matches the known limitation below.

**D19 — Backing out of the import review screen still clears the picker’s temporary copies** (SPEC §5 step 7), not only after a finished import.

**D20 — Replace file keeps what the student set up.** For a handout whose file is missing (SPEC §6), the new PDF goes through the same checks and copy as an import. Display name, module, position, last page read and import date are kept; original filename, size, page count and hash are updated to describe the new file. The new copy is complete before the row changes, and the old file is deleted only after the row is saved, so a failure leaves the handout as it was.

**D21 — Replace file has no duplicate warning.** The student is fixing one specific handout, so a "skip/import anyway" choice would only get in the way. If the new PDF’s content differs from the one first imported, the confirmation message says so.

**D22 — No duplicate-name warning for handouts.** SPEC §4 asks for the soft warning only among sibling subjects/modules; ELMS handouts often share names, so a warning would fire constantly.

**D23 — Search: every word must match, in name or original filename.** "handout 02 limits" finds a handout whose words are spread over both fields. Case is ignored (SQLite `LIKE`, A–Z only). `%` and `_` are searched literally. Results follow the student’s own order (subject → module → handout) rather than a relevance score — predictable, and no ranking code to maintain. Results are a live query, so renames/deletes show up immediately.

**D24 — Failed saves always say so.** Every add/rename/move/delete runs through one helper that shows "Couldn’t ‹action› “‹name›”." if the database write fails, instead of failing silently.

D17–D24 were chosen by Claude under the owner’s standing instruction (2026-11-23) to finish the build without stopping for approval; the owner can revisit any of them.

**D25 — Visual style: iOS-inspired "liquid glass", built from plain Flutter (owner request, 2026-11-23).** Translucent panels over a soft colour background, large titles that shrink into a frosted bar, rounded cards, iOS page transitions and bounce scrolling, no ripples; light and dark follow the phone. No new packages: blur is Flutter's `BackdropFilter`. Apple's SF font and SF Symbols are not bundled (licensed for Apple platforms only) — Roboto with tighter spacing and rounded Material icons are used instead. Blur is used only where content moves behind glass (navigation bar, floating buttons, dialogs, sheets) because blur is expensive on Android; list cards are translucent without blur. Each subject gets a fixed accent colour (by id) shared by its modules and handouts. Code: `lib/theme.dart`, `lib/widgets/glass.dart`.

**D26 — Settings screen (owner request, 2026-11-23).** Gear icon on the home screen. Three settings, saved in the database (`app_settings`, one row) and applied live: Appearance (System / Light / Dark), Theme color (7 accent presets; also tints the background glow), Text size (Small 0.9× / Default / Large 1.15× / Extra large 1.3×, multiplied with the phone's own font size). Settings are loaded in `main` before the first frame so the app never flashes the default theme. Not added: other settings, fonts, or custom colour pickers — nothing else needs configuring yet. Owner's wording was "sizing, themes, light/dark"; interpreted as text size and accent colour.

**D27 — Subject display image (owner request, 2026-11-23).** "Rename" for subjects became **Edit**: a full-screen editor (also used for new subjects) with name, colour (12 presets) and icon (24 built-in icons), or a photo from the phone. A photo is decoded and shrunk (short side 256 px, PNG) with Flutter's own image decoder and copied to `subject_images/<uuid>.png` in app storage, so the original is only read, never changed (same principle as rule 5), and storage stays small. The subject's colour is shared by its modules and handouts. File safety: a photo picked but not saved is deleted when the editor closes; a replaced/removed photo is deleted only after the DB change commits; deleting a subject deletes its photo after the DB delete; startup cleanup also removes `.tmp` files there; a photo file that is missing shows the icon instead (never an error). Subjects created before this keep their old look (colour chosen by id, book icon). Not added: photos for modules or handouts.

**Schema v2 (D26, D27).** Adds `subjects.icon`, `subjects.color`, `subjects.image_filename` (all nullable) and the `app_settings` table. The upgrade only adds; existing rows are untouched. Covered by `test/data/migration_test.dart`, which builds a real v1 database and upgrades it; also verified by installing over the v1 app on the owner's phone.

**D28 — Readable colours (review, 2026-11-23).** Text and labels drawn in a colour must stay readable: label colour on an accent button is picked automatically (white, or near-black on bright accents such as dark-mode green/orange/teal/graphite) to reach ≥ 3:1; light-mode orange, green and teal accents are slightly darker than iOS's so accent text reaches ≥ 3:1 on the background; small coloured text (subject name above a title) is darkened/lightened to ≥ 4.5:1. Badge icons and colour swatches keep their white glyphs — they sit next to a text label and are decorative. Checked by `test/theme_test.dart` for every accent in both modes.

**D29 — Level signifiers: you can tell Subjects from Modules at a glance (owner request, 2026-11-23).** Before this the two lists looked identical apart from their names. Four cues now work together: (1) the back button names where it leads ("‹ Subjects", "‹ Databases"), as on iOS; (2) rows say what they hold — subjects "2 modules · 5 handouts", modules "3 handouts", "Empty" when there is nothing; (3) inside a subject, the background glow takes the subject's colour (home keeps the neutral accent glow); (4) shapes differ per level — subjects are big cards with a 46 px rounded-square badge, modules slimmer rows with a round badge, handouts document rows. Counts are live queries (`watchContentCounts`, `watchHandoutCounts`), not stored columns, so there is no schema change and nothing can go out of sync. A "card grid" home and a breadcrumb path were considered; the owner chose this option.

**D30 — A handout's name always starts with its subject, which can't be edited (owner request, 2026-12-14).** A handout in Math is called "Math – ‹the student's part›", e.g. "Math – Limits", or just "Math" when the student adds nothing. On the import review screen and in the rename dialog, "Math – " is shown as a locked prefix (`InputDecoration.prefixText`) and the student types only the rest. ELMS filenames like `02 Handout 01` say nothing about the subject, so this keeps every name clear.
- **Only the student's part is stored** (`handouts.own_name`, may be empty, max 100 characters). The subject part is added every time a name is shown, by `handoutName()` in `name_rules.dart`. So the name follows the subject on its own when the handout moves, when its module moves to another subject, and when the subject is renamed, and it can never be out of date. Storing the full name and rewriting it on each of those actions was rejected: one forgotten path would leave a wrong name.
- **Separator**: " – " (spaced en dash), the owner's choice over "_" and a space.
- **Search** matches the student's part, the subject name, or the original filename, so "math limits" finds "Math – Limits".
- **Upgrade (schema v3)**: `display_name` was renamed to `own_name`. A leading copy of the subject's name is removed from old names, but only as a whole word followed by a space, `_`, `-`, `–` or `:` ("Math Limits" → "Limits", "Math" → ""), so nothing shows twice. Other names are kept word for word and now show with the subject in front ("Math – 02 Handout 01"). No name text is lost.
- The original filename is still stored, shown under the name field and in Details, and searchable (D11). Same-named handouts are still allowed (D22).
- Before this, an uncommitted first version pre-filled the field with "Math " but let the student delete it; it was replaced by this before release.

## Known limitations (MVP)

- Password-protected PDFs can't be opened.
- No backup: uninstalling or resetting the phone loses the library.
- PDFs only — no images, Word, or PowerPoint files.
- Search ignores upper/lower case only for A–Z (SQLite `LIKE`): "ñ" does not match "Ñ".
