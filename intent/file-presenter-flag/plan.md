# plan.md — File presenter flag

| | |
|---|---|
| Implements | [spec.md](spec.md) Draft 1 |
| Status | Draft 1 |
| Stage | 3 · Build |

Spec wins. An amendment that keeps the goals is written into the spec in the same commit, and the coverage row moves in that commit. An amendment that drops a goal is a cut. A procedure fix that does not contradict the spec is recorded in the plan only.

The spec pull request is already on `main`. This pull request adds `plan.md` only. It does not change Swift, tests, or docs. Phase 0 is the later build pull request.

Merging this pull request to `main` runs job `publish` in `.github/workflows/release.yml`. With no `release:minor` or `release:major` label, `scripts/release-version.sh` chooses the next patch tag and may publish a GitHub release of the binaries already on `main`. Merging Phase 0 runs that same job again. This intent does not change the version scheme, `scripts/release-version.sh`, or `.github/workflows/release.yml`. Do not add a release label. Do not push a tag by hand.

## Stops

None. The intent's question (config, command line, or both) is closed by D1, D2, and D3. The no-timer rule is closed by FR8.

## This pull request (plan only)

Files: `intent/file-presenter-flag/plan.md` only.

DoD: `git diff --name-only origin/main` lists only `intent/file-presenter-flag/plan.md`. `bash tests/no-secrets.sh` exits 0 and prints `no-secrets: all checks passed`.

## Acceptance-criteria coverage

| AC | Check | Phase |
|---|---|---|
| AC1 | `bash tests/linux-unit.sh` (FR1, the four FR3 rows, example `filePresenter == false`, `concurrency = true`) | 0 |
| AC2 | `presentedSubitem` text scan, and `startupScan()` after the add-or-skip in `registerOnMainRunLoop` | 0 |
| AC3 | `bash tests/macos-watcher.sh` with the flag omitted | 0 |
| AC4 | That same smoke: cold start `file_presenter = true`, then false to true to false on the default process | 0 |
| AC5 | `README.md`, `drop-box-watcher.example.toml`, `AGENTS.md`; `bash tests/setup-docs.sh`; `bash tests/no-secrets.sh` | 0 |
| AC6 | `Readiness.swift` and `WatchPathGate.swift` unchanged; FSEvents flags and latency unchanged; `Watcher.swift` has no timer or sleep | 0 |

## Phase 0 — Boolean, registration, smoke, and docs

One pull request. Parser support, watcher behavior, Darwin-free tests, the macOS smoke, and the doc sentences land together. Do not split them.

Files: `Sources/ToolConfig/TomlSubset.swift`, `drop-box-watcher/Config.swift`, `drop-box-watcher/PresenterRegistration.swift`, `drop-box-watcher/Watcher.swift`, `drop-box-watcher/main.swift`, `tests/drop-box-watcher-tests.swift`, `tests/linux-unit.sh`, `tests/macos-watcher.sh`, `drop-box-watcher.example.toml`, `README.md`, `AGENTS.md`.

Do not edit: `drop-box-watcher/Readiness.swift`, `drop-box-watcher/WatchPathGate.swift`, `drop-box-watcher/WatchScope.swift` (candidate selection), `drop-box-watcher/WebhookNotifier.swift`, `drop-box-watcher/ConfigReload.swift` (the equality check already treats a new `Equatable` field as a change), `launchd/`, `Package.swift`, `scripts/build.sh`, `scripts/release-version.sh`, `scripts/install-tools.sh`, `.github/workflows/release.yml`, `.github/workflows/codeql.yml`, `.github/workflows/test.yml`, `docs/setup.md`, `docs/restore.md`, `Sources/backup-folder/main.swift`, other `intent/` folders, or `intent/file-presenter-flag/intent.md` and `spec.md` unless an amendment that keeps the goals lands in the same commit as the coverage-row move. Do not install a binary, write a live config, load a LaunchAgent, or write under a home `Backups` directory. Do not add a command-line switch. Do not read the boolean from the environment.

1. Teach the TOML subset one boolean, per FR1 and D2. `TomlValue.Content` gains a boolean case. `BuildValue` gains the same case. `classifyBare` accepts the bare tokens `true` and `false` as that case. `freeze` maps it. Floats, dates, inline tables, literal strings, dotted keys, and the other forms the subset already rejects stay rejected. Make every switch on `TomlValue.Content` and `BuildValue` exhaustive. A boolean is not a string, an integer, an array of strings, a table, or an array of tables.

   In `drop-box-watcher/Config.swift`, `disallowedWatcherValue` allows a boolean through and still rejects an integer (`integer value is not allowed`) and an array of tables. That walk still runs before key types are read, so `file_presenter = 1` stays the integer error. `DropBoxWatcherConfig` gains `filePresenter: Bool` and stays `Equatable`. `parseConfigTOML` fills it. `parseBehaviorTable` accepts `file_presenter` in `[behavior]`. Absent means false. `true` and `false` are the only accepted values. A basic string, including `"true"` and `"false"`, fails with `expected a boolean for file_presenter`. Any other key in `[behavior]` is still `unknown key <name> in [behavior]`. A boolean on any other key is that key's existing string or array error, or an unknown-key error. The rest of the watcher schema stays, including the integer blanket and the rejection of arrays of tables. Documents that omit the key still parse, with `filePresenter == false`.

   Backup config does not gain a boolean key. `guard case .integer` on `concurrency` still fails a boolean with `expected an integer for concurrency`. Do not add `Sources/backup-folder/main.swift` to any Linux compile.

2. Add `drop-box-watcher/PresenterRegistration.swift`. Foundation only. No `CoreServices` import and no `NSFileCoordinator` call. `Package.swift` stays unchanged because the `drop-box-watcher` target already compiles that directory.

   `presenterRegistrationAction(filePresenter:currentlyRegistered:)` returns `(remove: Bool, add: Bool)` for the FR3 table:

   | `filePresenter` | `currentlyRegistered` | `remove` | `add` |
   |---|---|---|---|
   | false | false | false | false |
   | false | true | true | false |
   | true | false | false | true |
   | true | true | true | true |

3. In `drop-box-watcher/Watcher.swift`, store `filePresenter` and a `filePresenterRegistered` bit that starts false. `init` takes `filePresenter`. `retarget` takes `filePresenter` and stores it before `scheduleRegister`. `NSFilePresenter` conformance stays. `presentedItemURL` stays the configured watch folder. Setting that property is not registration. Do not add a presenter method. Do not edit the four `presentedSubitem` methods. Each still consults `WatchPathGate` before `handleURLs`, `resolvingSymlinksInPath`, `fileExists`, `resourceValues`, or `writeLine`. The move callback still classifies with `subitemMoveEffect` before it uses `newURL.path`. Do not put `WatchPathGate` on `handleURLs` or on `startupScan()`.

   `removeFilePresenter` runs only when `presenterRegistrationAction` says `remove`. The call sites are `retarget` and `deinit`. Both honor `remove` and do not honor `add`. `retarget` does that on the presenter queue, before `scheduleRegister`. After a successful remove, clear the bit. Write `removed file presenter` immediately after that call. Do not write that line when the call is skipped. A retarget that finds the process unregistered does not call `removeFilePresenter`. `deinit` does not call it when the process never registered, or when a previous retarget already removed it.

   `addFilePresenter` runs only when `presenterRegistrationAction` says `add`, only on the main queue, from the block `scheduleRegister()` already enqueues with `DispatchQueue.main.async`, and only after `dispatchMain()` is driving that queue. It does not run inside `start()` and it does not run on the `retarget` presenter queue. The generation guard `scheduleRegister` already has returns before `registerOnMainRunLoop`, so a stale generation does not call `addFilePresenter` and does not queue the scan. The remove already ran on the presenter queue.

   `registerOnMainRunLoop` keeps the iCloud exclude check (`ubiquitousItemIsExcludedFromSync` and `ERROR: watch folder is excluded from iCloud sync`) for both flag values. That check is not a reason to register. When `add` is true and the process is not registered, write `registering file presenter` immediately before `addFilePresenter`, write `registered file presenter` immediately after it, and set the bit. When `add` is false, write neither line and do not call `addFilePresenter`. A retarget while registered removes first, so the later main-queue block adds only when the flag is still true and the bit is already false.

   Queue `startupScan()` once from that same main-queue function, after the add-or-skip, on both flag values. Do not place it in a branch that runs only after `addFilePresenter`. The scan still runs on `presentedItemOperationQueue`. It still uses `WatchScope` with `.skipsHiddenFiles`, then the existing recheck. It is not rescheduled on an interval.

   `start()` still logs `started watch_folder=` and still starts FSEvents synchronously, before the main-queue block. FSEvents creation stays `kFSEventStreamCreateFlagFileEvents`, `kFSEventStreamCreateFlagUseCFTypes`, and `kFSEventStreamCreateFlagNoDefer`, with latency `0`, and `kFSEventStreamEventIdSinceNow`.

   Leave `ubiquitousState`, `startDownloadingUbiquitousItem` on the request-download decision, and `claimIfReady` as they are. `claimCoordinator` stays `NSFileCoordinator()` with no file-presenter argument. `coordinate(readingItemAt:options:error:)` stays `[.withoutChanges]`. Those paths stay for FSEvents, for the scan, and for a presenter callback that `WatchPathGate` has already accepted.

   The detection path does not gain `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, `sleep(`, or a dispatch timer. Webhook retry sleeps inside `WebhookNotifier` stay where they are.

4. In `drop-box-watcher/main.swift`, pass `config.filePresenter` into `DropBoxFolderWatcher`. `applyReloadedConfig` passes `updated.filePresenter` into `retarget`. Arguments stay `--version` (and `--verbose` with it), otherwise exactly one config path. Usage failure stays exit 2. `decideConfigReload` and `ConfigWatch` stay the reload path. No second watcher and no timer. A change of only `filePresenter` is `applyAndLog` because the struct stays `Equatable`, and that calls `retarget`. Claims are cleared only when the resolved watch folder path changes. A flag-only reload keeps the claim set. An invalid document or a mode that is too open stays `keepAndLog` and does not change registration.

5. Extend `tests/drop-box-watcher-tests.swift` and keep the calls from `main`.

   - Omitted `file_presenter` parses as false. `true` parses as true. `false` parses as false. A string value fails with `expected a boolean for file_presenter`. An integer anywhere in the watcher document still fails. An unknown key still fails. The documents the current parser tests accept still succeed.
   - `parseTomlSubset` accepts `flag = true` and `flag = false` as booleans. Remove those two samples from the rejected-form list. It still rejects a float, a date, an inline table, a literal string, and a dotted key.
   - `parseBackupConfig` of `concurrency = true`, with one `[[folder]]` of absolute placeholder paths, fails and the message contains `expected an integer for concurrency`.
   - Call `presenterRegistrationAction` for all four FR3 rows and assert the table in step 2.
   - `decideConfigReload` of two documents that differ only by `file_presenter` returns `applyAndLog`. Two documents that omit the key stay `unchanged` when the rest matches.
   - `drop-box-watcher.example.toml` parses and `filePresenter` is false. The ignore list assertion stays.

6. In `tests/linux-unit.sh`, add `drop-box-watcher/PresenterRegistration.swift` to the `swiftc` line. Also add `Sources/backup-folder/Retention.swift`, `Sources/backup-folder/PathCheck.swift`, `Sources/backup-folder/FolderJob.swift`, and `Sources/backup-folder/BackupConfig.swift` so step 5 can call `parseBackupConfig`. Do not add `Sources/backup-folder/main.swift` or `drop-box-watcher/main.swift`. Do not add `Watcher.swift`; it imports `CoreServices`.

   Fail the script when `PresenterRegistration.swift` contains `CoreServices`, `NSFileCoordinator`, `FileManager`, `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, or `sleep(`. Keep the existing `WatchPathGate` forbidden-token scan and the `presentedSubitem` text scan. `Watcher.swift` and `WatchScope.swift` still fail that script on `Task.sleep`, `usleep`, `sleep(`, `Timer`, or `asyncAfter`.

   Add a text scan of `Watcher.swift`. `addFilePresenter` appears only in `registerOnMainRunLoop`. `removeFilePresenter` appears only in `retarget` and `deinit`. In `registerOnMainRunLoop`, `startupScan()` appears once, after the add-or-skip, and not inside the brace block that contains `addFilePresenter`. The `presentedSubitem` scan still requires `WatchPathGate` before `handleURLs`, `resolvingSymlinksInPath`, `fileExists`, `resourceValues`, or `writeLine`, and `newURL.path` in `didMoveTo` still appears after the first `WatchPathGate`.

7. Extend `tests/macos-watcher.sh`. The harness may poll. The product path does not sleep. The script does not stat a protected folder and does not move a file into one. Keep `macos-watcher: build OK`, `macos-watcher: notify OK`, and `macos-watcher: unchanged OK`. Keep the top-level file, `.DS_Store`, grow, nested-drop, emptied-folder delete, and invalid-config cases.

   The default config omits `file_presenter`. Do not treat a missing `registered file presenter` line as failure. For that default start the log contains `fsevents stream started` and does not contain `registering file presenter`, `registered file presenter`, or `removed file presenter`. Create a regular file in the watch folder before the process starts and assert one POST (the startup scan; the stream uses `kFSEventStreamEventIdSinceNow` and the presenter is not registered). Create a regular file after `fsevents stream started` and assert one POST. The second-folder reload still omits the key, logs `config reloaded` and `fsevents stream started`, does not log a presenter line, and posts a file placed in that folder before the reload. Keep the existing file created in that folder after the stream starts.

   Cover the enabled flag in the same script. A separate process, with its own watch folder, config, and log, starts with `file_presenter = true`, logs `registered file presenter`, posts a file that existed before that start, and posts a file created after that line. Then stop that process. On the already-running default process, reload from omitted to `file_presenter = true` for the folder it is already watching. The log gains `registered file presenter`, the pid stays the same, and a file created after that line is posted. A following reload to `file_presenter = false` logs `removed file presenter`, does not log a later `registered file presenter`, keeps that pid, and posts a file created after the remove line.

8. Docs, in the same pull request. No hostname, machine path, or personal name. Prose about this repo says "this repo".

   - `drop-box-watcher.example.toml` sets `file_presenter = false` under `[behavior]`. A comment in that file says the default is false when the key is omitted. The ignore list stays the current list. Placeholders stay `/ABS/PATH/TO/HOME/...`. The routine key stays the placeholder already in that file.
   - `README.md`, in the `drop-box-watcher` section, says `[behavior] file_presenter` is a boolean, the default is false, and an omitted key is false. False does not register an `NSFilePresenter`. FSEvents and the startup scan still report ready files. There is no re-check timer. True keeps the file presenter. The sentence that a path leaving the watch folder is not read and is not named in the log stays. Do not add a paragraph about TCC. That reason stays in the spec.
   - `AGENTS.md`, under Things agents get wrong, gains one bullet: do not call `NSFileCoordinator.addFilePresenter` or `removeFilePresenter` unless `[behavior] file_presenter` is true; the default is false when the key is omitted; do not add a re-check timer; `startupScan()` runs on start and on retarget whether or not the presenter is registered; when a presenter callback runs, `WatchPathGate` still runs before filesystem access. The existing bullet about not statting a presenter path outside the watch directory stays.
   - Leave `docs/setup.md` and `docs/restore.md`. Setup stays 33 Manual/Script bullets. Restore stays 7.

DoD: Run these on the Phase 0 commit. `bash tests/linux-unit.sh` exits 0 and prints `linux-unit: OK`, including FR1, the four FR3 rows, the example file's `filePresenter == false`, `concurrency = true` failing the backup integer guard, the `PresenterRegistration.swift` forbidden-pattern scan, the `startupScan()` text scan, and the `WatchPathGate` scans. `bash tests/setup-docs.sh` prints `setup-docs: all checks passed`. `bash tests/no-secrets.sh` prints `no-secrets: all checks passed`. The pull request's `macos` and `linux` checks are green. A cancelled check has not succeeded. `macos` is green only when `bash tests/macos-watcher.sh` printed `macos-watcher: build OK`, `macos-watcher: notify OK`, and `macos-watcher: unchanged OK`, and the omitted-flag, cold-start, and reload assertions in step 7 passed. `git diff` for `drop-box-watcher/Readiness.swift`, `drop-box-watcher/WatchPathGate.swift`, `docs/setup.md`, and `docs/restore.md` is empty. `Watcher.swift` contains no `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, or `sleep(`. FSEvents flags and latency stay. `claimCoordinator` stays `NSFileCoordinator()` with no file-presenter argument. Do not add a product sleep to make the smoke pass. This environment cannot run `tests/macos-watcher.sh`; the `macos` check is that evidence.
