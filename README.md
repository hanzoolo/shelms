# SHELMS

**Shelf + ELMS**: an offline handout organizer and PDF reader for students.

> ELMS is where you get the handout. SHELMS is where you keep, organize, and study it.

Handouts downloaded from a school LMS often have generic names like `02 Handout 01.pdf`. SHELMS lets you import them, sort them into **Subject → Module → Handout**, give them real names, and read them any time, with no internet, no account and no ads.

SHELMS does not connect to ELMS. You still download handouts from ELMS yourself, then import them.

*Part of [uyanArch](https://github.com/hanzoolo/uyanArch)'s projects. Status: in development, Android only. A school case study project.*

## Screenshots

<p align="center">
  <img src="docs/screenshots/subjects.png" width="19%" alt="Subjects">
  <img src="docs/screenshots/modules.png" width="19%" alt="Modules">
  <img src="docs/screenshots/handouts.png" width="19%" alt="Handouts">
  <img src="docs/screenshots/reader.png" width="19%" alt="Reader">
  <img src="docs/screenshots/subjects-dark.png" width="19%" alt="Dark mode">
</p>

*The app running on an Android emulator with sample subjects and handouts.*

## Why I made it

Handouts downloaded from our ELMS often have the same kind of generic names, so I could not tell them apart without opening them one by one or logging back in to ELMS, which needs internet and can be slow. SHELMS is the shelf where I keep them organized and can read them offline.

## Features (MVP)

- **Subjects and modules**: create, rename, reorder by dragging, move a module to another subject.
- **Import PDFs** (several at once), with a review screen where each handout gets a proper name. The subject part of the name stays locked and follows the handout.
- **Duplicate detection** on import (content hash).
- **Search** every handout by name or original filename, showing `Subject › Module`.
- **Built-in reader** (pdfrx): zoom, scroll, page indicator, reopen at the last page.
- **Offline first**: a local SQLite database (drift) plus app-private copies of the files. Your originals are never touched.

## Build

```bash
flutter pub get
dart run build_runner build   # regenerates lib/data/database.g.dart
flutter run
```

Built with Flutter (Dart ≥ 3.12), Riverpod, drift, pdfrx, file_picker.

## Docs

- [`docs/SPEC.md`](docs/SPEC.md): features, data model, import pipeline, build order
- [`docs/DECISIONS.md`](docs/DECISIONS.md): design decisions and why
- [`docs/SETUP.md`](docs/SETUP.md): Android Studio + device setup
- [`docs/BRIEF.md`](docs/BRIEF.md): the original concept brief

## License

MIT, see [LICENSE](LICENSE).
