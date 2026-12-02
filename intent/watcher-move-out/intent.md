# intent.md — Watcher move out

| | |
|---|---|
| Author | Maintainer |
| Captured | 2026-12-01 |
| Status | Draft |
| Stage | 1 · Plan |
| Feeds | [spec.md](spec.md). `plan.md` is a later pull request. |
| Builds on | [Drop Box watcher](../drop-box-watcher/intent.md), [Nested drop](../nested-drop/intent.md) |

## Problem

When a file or subfolder moves out of the watched directory, `NSFilePresenter` calls `presentedSubitem(at:didMoveTo:)` with a destination outside the watch folder. Touching that destination — a stat, symlink resolution, `FileManager`, or URL resource values — can make macOS show a privacy prompt for a protected folder such as iCloud Drive. The watcher only needs its configured watch directory.

## Proposed outcome

A path outside the configured watch directory is rejected by a standardized lexical path comparison before any filesystem access. A move out is only leaving the watch directory: the watcher does not read the external destination and does not log that path. Adds, changes, and moves into or within the watch directory stay as they are. Automated tests cover a move out to an external path.

## Affected users and systems

- **Users:** the person who moves a file or subfolder out of the watch folder, and the routine that lists that folder.
- **Systems:** this repo. The watcher binary and its Darwin-free tests. Not a live backup, not an installed binary, and not a LaunchAgent load.

## Constraints and principles

- The watcher reads only its configured watch directory. An outside path is rejected before any filesystem access.
- A move out does not read the external destination and does not log a destination path outside the watch directory.
- Adds, changes, and moves into or within the watch directory stay as they are.
- Readiness stays the iCloud and file-coordination signal already shipped. There is no settle delay and no readiness timer.
- The watcher still does not move, rename, edit, or delete files.
- Tests cover a move out to an external path. Docs stay generic. Prose about this repo says "this repo".
- This pull request is the design only. It has `intent.md` and `spec.md`. It has no `plan.md`. The plan is a later pull request. The build is one phase after that plan.

## Open questions (carried into spec.md)

1. Which `NSFilePresenter` subitem methods, besides `presentedSubitem(at:didMoveTo:)`, receive a URL the watcher must gate before any filesystem access?

## Original prompt (verbatim)

```
Problem: when a file or subfolder moves out of the watched directory, NSFilePresenter calls presentedSubitem(at:didMoveTo:) with a destination outside the watch folder. Touching that destination (stat, symlink resolution, FileManager, URL resource values) can make macOS show a privacy prompt for a protected folder such as iCloud Drive. The watcher only needs its configured watch directory.

Spec must require:
- Audit NSFilePresenter callbacks, especially presentedSubitem(at:didMoveTo:) and sibling subitem callbacks.
- A path outside the configured watched directory is rejected by standardized lexical path comparison before any filesystem access.
- A move out is treated only as leaving the watch directory. Do not access the external destination URL. Do not log a destination path outside the watch directory.
- Adds, changes, and moves into or within the watch directory stay as they are.
- Automated tests cover a move out to an external path.

This pull request is the design only: intent.md and spec.md under intent/<short-name>/. No plan.md. Do not change Swift behavior in this pull request. Do not merge. Do not install anything. Do not touch live backups. Prose about this repo says "this repo". Public text stays generic.
```
