# SHELMS — Original Project Brief

> The owner's original concept brief, kept for reference. `SPEC.md` is the binding spec; where they differ, SPEC wins.

SHELMS is an **offline personal handout organizer and reader for students**.

The name **SHELMS** comes from **Shelf + ELMS**. It represents the idea of giving students a personal digital shelf where they can keep and organize handouts they have already obtained from their school's ELMS.

## What SHELMS Does

SHELMS allows a student to:

- Import PDF handouts already downloaded to their device.
- Create and manage their own **subjects**.
- Organize handouts into **modules** within each subject.
- Rename generic handout filenames into meaningful names.
- Browse handouts through a familiar **Subject → Module → Handout** structure.
- Open and read imported handouts directly within the app.
- Access imported handouts **offline**, without needing to open ELMS again.

The student controls the organization. Subjects and modules can be created, renamed, or arranged according to how the student wants to manage their materials.

## Why SHELMS Exists

Students may obtain handouts from ELMS with generic filenames such as:

> `02 Handout 01.pdf`

When multiple handouts from different subjects are downloaded, these filenames can become difficult to distinguish. A student may have to open several files to determine which handout they need or return to ELMS to locate the material again.

SHELMS addresses this by giving the student a local structure such as:

```text
Data Structures and Algorithms
└── Module 02
    ├── Arrays and Linked Lists
    └── Trees

Organization and Management
└── Module 01
    └── Management Concepts
```

This preserves the useful context of the handout after it has been downloaded.

SHELMS also reduces dependence on ELMS for **accessing handouts that the student has already obtained**. If the student does not have internet access or does not want to repeatedly log into ELMS, the imported handout remains available locally in SHELMS.

## Relationship With ELMS

SHELMS **does not replace ELMS** and does not need to connect directly to it.

The intended workflow is:

```text
ELMS
  ↓
Student downloads handout
  ↓
Handout is stored on device
  ↓
Student imports handout into SHELMS
  ↓
Student organizes it
  ↓
Student reads it offline
```

SHELMS therefore handles the **organization and local access of already-obtained handouts**, rather than obtaining them directly from the school's system.

## Core Concept

The simplest way to understand SHELMS is:

> **ELMS is where the student gets the handout. SHELMS is where the student keeps, organizes, and accesses the handout.**

The core workflow is:

**Import → Organize → Find → Open → Study Offline**

## Current Scope

SHELMS should remain focused on **handout management and offline reading**.

These are outside the current concept unless explicitly added later.

When discussing SHELMS, always keep its purpose centered on:

> **Helping students organize and access their already-downloaded digital handouts in a simple, personal, offline environment.**
