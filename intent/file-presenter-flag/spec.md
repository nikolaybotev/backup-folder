# spec.md — File presenter flag

| | |
|---|---|
| Derived from | [intent.md](intent.md) (2026-12-01) |
| Status | Draft 1 |
| Stage | 2 · Design |

## 1. Summary

`drop-box-watcher` registers itself with `NSFileCoordinator.addFilePresenter` on every start and removes that registration on every retarget and in `deinit`. `startupScan()` is queued at the end of that same registration function. `WatchPathGate` runs as the first work in each presenter callback, which is after Foundation has delivered the callback.

This change adds `[behavior] file_presenter`, a TOML boolean that defaults to false when the key is absent. False does not call `addFilePresenter` or `removeFilePresenter`. FSEvents, the startup scan, the ubiquity status check, `startDownloadingUbiquitousItem`, and the existing coordinated read stay, and the scan runs on start and on retarget whether or not a presenter is registered. True keeps today's registration and today's `WatchPathGate` callbacks. A config reload that changes the boolean registers or removes the presenter in the same process. Nothing on the detection path waits on a timer.

## 2. Goals and non-goals

**Goals**

- G1. An explicit boolean in the watcher config, default false, chooses whether this process registers as an `NSFilePresenter`.
- G2. With the boolean false, the process does not call `NSFileCoordinator.addFilePresenter` or `removeFilePresenter`, and a ready file is still detected by FSEvents or by `startupScan()`.
- G3. `startupScan()` runs on initial start and on config reload / retarget, including when the presenter is not registered.
- G4. With the boolean true, presenter registration and `WatchPathGate` stay as they are on this repo today.
- G5. Hot reload toggles registration when the boolean changes, without restarting the process.
- G6. Detection stays event-driven. There is no re-check timer.
- G7. The example config, `README.md`, and `AGENTS.md` name the flag and the default.

**Non-goals**

- Do not add a command-line switch for the boolean. `drop-box-watcher` stays one config-path argument, plus the existing `--version` and `--verbose`.
- Do not add a sleep, a debounce, a polling loop, or a latency above `0` on the detection path.
- Do not change `readinessDecision`, the claim triple, `WebhookNotifier`, the ignore list, or `WatchScope` candidate selection.
- Do not change `WatchPathGate`: its comparisons, the four presenter callbacks, or the Linux text scan that requires the gate before filesystem access and before a presenter log line.
- Do not put `WatchPathGate` on the FSEvents path or on `startupScan()`. Those paths stay on `handleURLs` and `WatchScope`.
- Do not change the FSEvents flags or latency.
- Do not pass the watcher as `filePresenter:` into the claim coordinator. The claim read stays `NSFileCoordinator()`.
- Do not add a presenter method. Do not drop `NSFilePresenter` conformance. The type still implements the four callbacks for the enabled path.
- Do not edit other `intent/` folders. Those folders stay the historical record.
- Do not install the binary, write a live config, load a LaunchAgent, or write under a home `Backups` directory.
- Do not add a release label or push a tag by hand. Do not change `scripts/release-version.sh` or `.github/workflows/release.yml`.
- Do not change `docs/setup.md` or `docs/restore.md`, and do not change their Manual/Script bullet counts.
- This design pull request does not add `plan.md` and does not change Swift. The plan is a later pull request.

**Release phasing.** Parser support, watcher behavior, Darwin-free tests, the macOS smoke, and the doc sentences are one build phase after the plan. Nothing in this change is cut to a later intent. A new idea after this ships starts a new `intent/<slug>/`.

## 3. Principles

- P1. The process is a registered file presenter only when `[behavior] file_presenter` is true.
- P2. Registration is not the detection path. FSEvents and `startupScan()` are.
- P3. `WatchPathGate` still stands in front of every presenter callback when a callback runs. The flag does not weaken that gate.
- P4. The settled no-timer rule stays closed.
- P5. Docs and tests stay generic. Prose about this repo says "this repo".

## 4. Users and scenarios

- S1. **Default config.** The key is absent, or it is `false`. The process logs the FSEvents stream and does not log presenter registration. A file that is already in the watch folder is nudged by the startup scan. A file created after the stream starts is nudged by FSEvents. No TCC prompt is invited by presenter delivery, because this process did not register.
- S2. **Explicitly on.** `file_presenter = true`. The process registers on the main run loop, logs that it registered, and still runs the startup scan. Presenter callbacks still pass `WatchPathGate` before any filesystem access or presenter log line.
- S3. **Hot reload turns it on.** A running process whose flag was false re-reads a config that sets it true. The same process registers. It does not exit.
- S4. **Hot reload turns it off.** A running process whose flag was true re-reads a config that sets it false or omits the key. The same process removes the registration once and does not register again. Later files are still nudged through FSEvents.
- S5. **Reload that does not change the flag.** An invalid edit keeps the last good config. A valid edit that keeps the flag false retargets the folder without a presenter log line. A valid edit that keeps the flag true removes and re-adds the presenter, which is today's retarget while registered.

## 5. Functional requirements

FR1. **Config boolean.** The key is `file_presenter` in the `[behavior]` table. It is a TOML boolean. Absent means false. `true` and `false` are the only accepted values. A basic string, including `"true"` and `"false"`, is a parse error `expected a boolean for file_presenter`. An integer is still the existing watcher error `integer value is not allowed`, because that check walks the document before key types are read. Any other key in `[behavior]` is still `unknown key <name> in [behavior]`. A boolean on any other key is a type error from that key's existing string or array check, or an unknown-key error. The rest of the watcher schema is unchanged, including the integer blanket and the rejection of arrays of tables.

`DropBoxWatcherConfig` gains `filePresenter: Bool` and stays `Equatable`, so a reload that changes only this field is a real change. `parseConfigTOML` fills it. Existing documents that omit the key still parse, with `filePresenter == false`.

The shared TOML subset learns a boolean. `TomlValue.Content` gains a boolean case. Bare `true` and `false` parse as that case. Floats, dates, inline tables, literal strings, dotted keys, and the other forms the subset already rejects stay rejected. `disallowedWatcherValue` allows a boolean through so FR1 can read this one key. Backup config does not gain a boolean key. A boolean where backup config expects an integer, a string, or an array still fails the existing type guard (`concurrency = true` remains `expected an integer for concurrency`).

Checked 2026-12-01: `TomlSubset.classifyBare` returns a failure whose message is `boolean` for the tokens `true` and `false`, and `tests/drop-box-watcher-tests.swift` lists `flag = true` and `flag = false` among the rejected subset forms. This requirement moves those two tokens from rejection to acceptance and leaves the other rejected forms in place.

FR2. **No CLI flag.** `drop-box-watcher/main.swift` keeps the current arguments: `--version` (and `--verbose` with it), otherwise exactly one config path. Usage failure stays exit 2. The boolean is not read from the environment.

FR3. **Registration actions.** A Foundation-only function, with no `CoreServices` import and no `NSFileCoordinator` call, maps the flag and whether this process is currently registered:

| Flag | Currently registered | `removeFilePresenter` | `addFilePresenter` |
|---|---|---|---|
| false | no | no | no |
| false | yes | yes, once | no |
| true | no | no | yes, once |
| true | yes | yes, once | yes, once |

`addFilePresenter` runs only on the main queue, from the block `scheduleRegister()` already enqueues with `DispatchQueue.main.async`, and only after `dispatchMain()` is driving that queue. It does not run inside `start()` before `dispatchMain()`. That ordering is the one already in `scheduleRegister` and `registerOnMainRunLoop`. Checked 2026-12-01 in `drop-box-watcher/Watcher.swift`.

`removeFilePresenter` runs only when the process is currently registered. The call sites are `retarget` and `deinit`. A retarget that finds the process unregistered does not call it. `deinit` does not call it when the process never registered, or when a previous retarget already removed it. After a successful remove, the process is not registered. The log line `removed file presenter` is written immediately after that call and is not written when the call is skipped.

When the flag is true and the process is not registered, the main-queue block writes `registering file presenter` immediately before `addFilePresenter` and `registered file presenter` immediately after it, then marks the process registered. When the flag is false, that block writes neither line and does not call `addFilePresenter`. A stale generation, the guard `scheduleRegister` already has, returns before either call and before the scan.

The combined retarget transition matches the table: a retarget while registered removes synchronously on the presenter queue before `scheduleRegister`, and the later main-queue block adds only when the flag is still true and the process is no longer registered. A retarget while unregistered skips the remove. Initial start is the unregistered row.

The type keeps `NSFilePresenter`. `presentedItemURL` stays the configured watch folder. Setting that property is not registration.

FR4. **Startup scan is not tied to registration.** `startupScan()` is queued from the main-queue block on every start and every retarget whose generation is still current, after the add-or-skip decision, on both flag values. It is not placed in a branch that runs only after `addFilePresenter`. The scan still runs on `presentedItemOperationQueue`. It still uses `WatchScope` with `.skipsHiddenFiles`, then the existing recheck.

The iCloud exclude check that `registerOnMainRunLoop` performs today (`ubiquitousItemIsExcludedFromSync` on the watch folder, and the `ERROR: watch folder is excluded from iCloud sync` line) stays on that same main-queue block for both flag values. It is not a reason to register.

`start()` still logs `started watch_folder=` and still starts FSEvents synchronously, before the main-queue block. FSEvents creation stays `kFSEventStreamCreateFlagFileEvents`, `kFSEventStreamCreateFlagUseCFTypes`, and `kFSEventStreamCreateFlagNoDefer`, with latency `0`.

FR5. **Disabled path.** With `filePresenter == false` the process does not call `addFilePresenter` or `removeFilePresenter` at start, and a retarget that was already unregistered does not call them either. FSEvents, `startupScan()`, `ubiquitousItemDownloadingStatus` via the existing `ubiquitousState` read, `startDownloadingUbiquitousItem` on a request-download decision, and the coordinated read in `claimIfReady` all stay. The claim coordinator stays `NSFileCoordinator()` with `coordinate(readingItemAt:options:error:)` and `[.withoutChanges]`. Checked 2026-12-01: that coordinator is the property `claimCoordinator`, constructed with no file-presenter argument.

FR6. **Enabled path.** With `filePresenter == true` the process registers as FR3 says. The four callbacks stay as they are after [watcher move out](../watcher-move-out/spec.md):

- `presentedSubitemDidChange(at:)`
- `presentedSubitemDidAppear(at:)`
- `presentedSubitem(at:didMoveTo:)`
- `presentedSubitemDidDisappear(at:)`

Each still consults `WatchPathGate` before `handleURLs`, `resolvingSymlinksInPath`, `fileExists`, `resourceValues`, or `writeLine`. The move callback still classifies with `subitemMoveEffect` before it uses `newURL.path`. A path that is lexically outside is still not read and is still not logged. A path that is lexically inside still uses today's recheck. `WatchPathGate.swift` stays Foundation-only and stays free of `FileManager` and of sleep.

FR7. **Hot reload.** `decideConfigReload` and `ConfigWatch` stay the reload path. No second watcher and no timer. `applyReloadedConfig` passes `filePresenter` into `retarget`. A change of only that field is `applyAndLog` and calls `retarget`. The folder path is compared as it is today: claims are cleared only when the resolved watch folder path changes. A flag-only reload keeps the claim set. The registration effect of that retarget is FR3. An invalid document or a mode that is too open stays `keepAndLog` and does not change registration.

FR8. **No re-check timer.** The detection path does not gain `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, `sleep(`, or a dispatch timer. `startupScan()` runs only from the start and retarget block in FR4. It is not rescheduled on an interval. FSEvents latency stays `0`. Webhook retry sleeps inside `WebhookNotifier` stay where they are.

FR9. **Tests.** Darwin-free tests cover FR1 and the FR3 table.

- Omitted `file_presenter` parses as false. `true` parses as true. `false` parses as false. A string value fails with `expected a boolean for file_presenter`. An integer anywhere in the watcher document still fails. An unknown key still fails. The documents the current parser tests accept still succeed.
- `parseTomlSubset` accepts `flag = true` and `flag = false` as booleans. It still rejects a float, a date, an inline table, a literal string, and a dotted key.
- `parseBackupConfig` of `concurrency = true` fails the integer type guard.
- `tests/drop-box-watcher-tests.swift` calls the FR3 function for all four rows.
- `tests/linux-unit.sh` compiles that function's file. `drop-box-watcher.example.toml` parses, and its `filePresenter` value is false.
- The existing `WatchPathGate` forbidden-token scan and the `presentedSubitem` text scan stay. `Watcher.swift` and `WatchScope.swift` still fail that script on `Task.sleep`, `usleep`, `sleep(`, `Timer`, or `asyncAfter`.

On macOS, `tests/macos-watcher.sh` keeps the lines `macos-watcher: build OK`, `macos-watcher: notify OK`, and `macos-watcher: unchanged OK`. The default config in that script omits `file_presenter`. It must not treat a missing `registered file presenter` line as failure. For that default start the log contains `fsevents stream started` and does not contain `registering file presenter`, `registered file presenter`, or `removed file presenter`. A regular file created in the watch folder before the process starts produces one POST, which is the startup scan, because the stream is created with `kFSEventStreamEventIdSinceNow` and the presenter is not registered. A regular file created after `fsevents stream started` produces one POST. The existing top-level file, `.DS_Store`, grow, nested-drop, emptied-folder delete, and invalid-config cases stay. The second-folder reload, still with the key omitted, logs `config reloaded` and `fsevents stream started`, does not log a presenter line, and a file placed in that folder before the reload is posted.

The same script also covers the enabled flag. A process started with `file_presenter = true` logs `registered file presenter` and still posts for a new file; a file that exists before that start is posted as well, so the scan ran with registration. A reload from false to true on the already-running default process logs `registered file presenter`, keeps the same pid, and posts for a file created after that line. A following reload to false logs `removed file presenter`, does not log a later `registered file presenter`, keeps the same pid, and posts for a file created after the remove line. The harness may poll. The product path does not sleep. The script does not stat a protected folder and does not move a file into one.

FR10. **Docs.** In the same build phase as the behavior:

- `drop-box-watcher.example.toml` sets `file_presenter = false` under `[behavior]`. A comment in that file says the default is false when the key is omitted. The ignore list stays the current list. Placeholders stay `/ABS/PATH/TO/HOME/...`. The routine key stays the placeholder already in that file.
- `README.md`, in the `drop-box-watcher` section, says `[behavior] file_presenter` is a boolean, the default is false, and an omitted key is false. False does not register an `NSFilePresenter`. FSEvents and the startup scan still report ready files. There is no re-check timer. True keeps the file presenter. The sentence that a path leaving the watch folder is not read and is not named in the log stays.
- `AGENTS.md`, under Things agents get wrong, gains one bullet: do not call `NSFileCoordinator.addFilePresenter` or `removeFilePresenter` unless `[behavior] file_presenter` is true; the default is false when the key is omitted; do not add a re-check timer; `startupScan()` runs on start and on retarget whether or not the presenter is registered; when a presenter callback runs, `WatchPathGate` still runs before filesystem access. The existing bullet about not statting a presenter path outside the watch directory stays.
- `docs/setup.md` already points at the watcher schema and does not list keys. Leave it, and leave `docs/restore.md`. Setup stays 33 Manual/Script bullets. Restore stays 7.

No hostname, machine path, or personal name.

## 6. Acceptance criteria

AC1. `bash tests/linux-unit.sh` exits 0 and prints `linux-unit: OK`. The tests cover FR1, the four FR3 rows, the example file's `filePresenter == false`, and `concurrency = true` failing the backup integer guard. The `WatchPathGate` scans in FR9 still fail the script when a listed token is present.

AC2. The `presentedSubitem` text scan still passes. `startupScan()` is invoked from the main-queue registration function on the path that does not call `addFilePresenter` and on the path that does.

AC3. On macOS, `bash tests/macos-watcher.sh` prints `macos-watcher: build OK`, `macos-watcher: notify OK`, and `macos-watcher: unchanged OK`. The default start matches the FR9 log and POST assertions for an omitted flag, including the pre-existing file and the file created after the stream starts. The second-folder reload with the flag still omitted posts the file that was already in that folder and does not log a presenter line.

AC4. In that same smoke, a cold start with `file_presenter = true` logs `registered file presenter` and posts both a pre-existing file and a file created after registration. A reload of the default process from omitted/false to true logs `registered file presenter` under the same pid and posts a new file. A reload from true to false logs `removed file presenter`, does not log a later `registered file presenter`, keeps that pid, and posts a new file.

AC5. `README.md`, `drop-box-watcher.example.toml`, and `AGENTS.md` match FR10. `bash tests/setup-docs.sh` prints `setup-docs: all checks passed`. `bash tests/no-secrets.sh` prints `no-secrets: all checks passed`.

AC6. `Readiness.swift` is unchanged in behavior. `WatchPathGate.swift` is unchanged. FSEvents flags and latency are unchanged. `Watcher.swift` contains no `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, or `sleep(`.

## 7. Design decisions

**D1 — The boolean is a config key, not a CLI flag.** Checked 2026-12-01 in `drop-box-watcher/main.swift` and `drop-box-watcher/ConfigWatch.swift`. The process takes one config path. `--version` and `--verbose` exit before that. Behavior keys live in `[behavior]`. Hot reload is an FSEvents stream on the config file's parent, then `decideConfigReload`, then `retarget`. A command-line switch is not read again. The intent asks for a runtime toggle, so the boolean has to be in the file that reload already parses. What was rejected: a CLI flag, and a CLI flag plus a config key. Two sources can disagree, and the CLI one cannot follow FR7.

**D2 — The subset grows one boolean, and the watcher accepts it on one key.** The subset rejects `true` and `false` today, and the unit test locks that rejection. A quoted string would parse already and would not be the boolean the intent asked for. This change accepts the two bare tokens and keeps every other rejection. Backup config has no boolean field; its current `guard case` checks still fail a boolean in an integer or string slot. The watcher integer blanket stays in front of key typing, so `file_presenter = 1` is the existing integer error. What was rejected: a string `"true"` / `"false"`, and teaching the subset floats, dates, or inline tables.

**D3 — `file_presenter` under `[behavior]`, default false.** The table already holds watcher behavior (`ignore`). The name is the registration being gated. Absent and `false` are the same value, so a config written before this key exists stays off. The example sets `false` so the default is visible in the file operators copy. What was rejected: a root key, and defaulting to true. True would keep the TCC exposure this intent exists to stop.

**D4 — The scan leaves the registration branch.** Checked 2026-12-01 in `registerOnMainRunLoop`. The function logs `registering file presenter`, optionally logs the iCloud exclude error, calls `addFilePresenter`, logs `registered file presenter`, and only then queues `startupScan()`. `retarget` always calls `removeFilePresenter` before `scheduleRegister`. `deinit` always calls `removeFilePresenter`. FR3 and FR4 split those. The exclude log moves with the scan, onto the block that runs for both flag values, so disabling registration does not drop that diagnostic. What was rejected: leaving the scan call after `addFilePresenter`, which would skip it whenever the flag is false.

**D5 — Remove only a registration this process added.** Calling `removeFilePresenter` for a process that never registered is a call the intent forbids. The registered bit makes the four rows exact: start with false does neither call; start with true only adds; a later false removes once; a retarget that stays true removes and adds, which is today's retarget while the process is registered. The add stays on the main queue because an earlier watcher build aborted or hung when `addFilePresenter` ran off `dispatchMain()`. What was rejected: always calling remove to be safe, and adding from `start()` before `dispatchMain()`.

**D6 — Enabled means the current presenter, including `WatchPathGate`.** Checked 2026-12-01. Each `presentedSubitem` method calls `WatchPathGate` before it logs or touches the filesystem. The gate cannot run until the callback has been entered, so it does not stop work `filecoordinationd` does while delivering that callback. That is why the flag defaults to false. When the flag is true, those methods stay, and the Linux text scan stays. This draft did not re-measure webhook enqueues and did not reproduce a TCC prompt. The intent records the observation that enqueues were preceded by FSEvents or by the startup scan. What was rejected: deleting the presenter type, and moving `WatchPathGate` onto `handleURLs`. The move-out spec left the stream path ungated, and this change does not reopen that.

**D7 — Coordinated reads stay on the separate coordinator.** Checked 2026-12-01. `claimCoordinator` is `NSFileCoordinator()` with no file-presenter argument, and `claimIfReady` coordinates with `[.withoutChanges]`. Ubiquity status is read in `ubiquitousState` before that call. `startDownloadingUbiquitousItem` runs on the request-download decision. Those stay for FSEvents and for the scan, and they stay for a presenter callback that `WatchPathGate` has already accepted. What was rejected: constructing the coordinator with `filePresenter: self`, which would tie the claim read to presenter identity.

**D8 — Docs name the flag where the tool already documents watcher config.** The example file and the README watcher section are those places. `docs/setup.md` says the schema belongs to the watcher intent and does not list keys, so it stays, and the bullet counts stay. `AGENTS.md` already tells agents what not to do on this watcher, so the build adds the registration bullet there. What was rejected: a new setup section, and a README paragraph about TCC. The reason belongs in this spec.

**D9 — Publish behavior is unchanged.** `.github/workflows/release.yml` runs job `publish` on every push to `main`. `scripts/release-version.sh` reads `(#N)` from the squash-merge subject and, with no `release:minor` or `release:major` label, prints the next patch tag. A merge of this design, and a later merge of the build, can each publish that patch for the binaries already built. This intent does not change that job. Agents do not push a tag by hand.

## 8. Open questions

None. The intent's question is closed by D1, D2, and D3.
