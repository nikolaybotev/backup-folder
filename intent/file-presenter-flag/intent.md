# intent.md — File presenter flag

| | |
|---|---|
| Author | Maintainer |
| Captured | 2026-12-01 |
| Status | Draft |
| Stage | 1 · Plan |
| Feeds | [spec.md](spec.md). `plan.md` is a later pull request. |
| Builds on | [Watcher move out](../watcher-move-out/intent.md) |

## Problem

`drop-box-watcher` always registers as an `NSFilePresenter`. `WatchPathGate` runs only after Foundation has delivered a presenter callback. While the process is registered, macOS can resolve a moved-out destination inside `filecoordinationd` and `NSFilePresenter` delivery, before that Swift gate runs. That can produce a TCC prompt for a protected folder the watcher does not need. Observed webhook enqueues were preceded by FSEvents or by the startup scan. None of those enqueues required `NSFilePresenter` alone.

## Proposed outcome

An explicit boolean, default off, gates presenter registration. Off, the process does not call `NSFileCoordinator.addFilePresenter` or `removeFilePresenter`. FSEvents, `startupScan()`, the ubiquity status check, `startDownloadingUbiquitousItem`, and coordinated reads stay. The startup scan runs on initial start and on config reload, and it is not scheduled only because the presenter was registered. On, registration and `WatchPathGate` stay as they are. There is no re-check timer. The example config and the watcher docs name the flag and the default.

## Affected users and systems

- **Users:** the person who runs the watcher, and the routine that lists the watch folder.
- **Systems:** this repo. The watcher config, the watcher binary, its Darwin-free tests, the macOS watcher smoke, and the watcher paragraphs in the long-lived docs. Not a live backup, not an installed binary, and not a LaunchAgent load.

## Constraints and principles

- The boolean defaults to disabled. An omitted key is disabled.
- Disabled means the process is not a registered file presenter. FSEvents and `startupScan()` still detect ready files.
- Enabled keeps the current `NSFilePresenter` callbacks and `WatchPathGate`.
- Detection stays event-driven. There is no re-check timer and no polling loop.
- Hot reload applies a change to the boolean in the running process.
- Docs stay generic. Prose about this repo says "this repo".
- This pull request is the design only. It has `intent.md` and `spec.md`. It has no `plan.md`. The plan is a later pull request. The build is one phase after that plan.

## Open questions (carried into spec.md)

1. Does the boolean live in the watcher config, on the command line, or in both, given that hot reload reads the config file and the TOML subset currently rejects `true` and `false`?

## Original prompt (verbatim)

```
Intent: gate NSFilePresenter behind an explicit boolean, default off, with no re-check timer.

Why, stated generically: a lexical path gate runs only after Foundation delivers an NSFilePresenter callback. While the process is registered as an NSFilePresenter, macOS can resolve a moved-out destination inside filecoordinationd / NSFilePresenter delivery, before Swift callback code runs. That can produce a TCC prompt for a protected folder the watcher does not need. Observed webhook enqueues were preceded by FSEvents or by the startup scan; none required NSFilePresenter alone. Do not put host names, account names, or real paths in the docs.

Requirements:
1. An explicit boolean, config and/or CLI, whichever fits existing drop-box-watcher conventions. Default disabled.
2. When disabled: do not call NSFileCoordinator.addFilePresenter or removeFilePresenter. Keep FSEvents, startupScan(), ubiquitousItemDownloadingStatus / startDownloadingUbiquitousItem, and NSFileCoordinator coordinated reads. startupScan() still runs on initial start and on config reload / retarget. Today registerOnMainRunLoop() schedules startupScan() right after addFilePresenter; the spec must not leave startup scan tied to presenter registration. Hot reload toggles presenter registration if the flag changes at runtime.
3. When enabled: keep existing NSFilePresenter plus WatchPathGate behavior.
4. No re-check timer or polling loop. Detection stays event-driven (FSEvents plus startupScan()).
5. Document the flag and its default in the example config and README (and any other config doc the tool already uses).

This pull request is the design only: intent.md and spec.md under intent/<short-name>/. No plan.md. Do not change Swift behavior in this pull request. Do not merge. Do not install anything. Do not touch live backups. Prose about this repo says "this repo". Public text stays generic.
```
