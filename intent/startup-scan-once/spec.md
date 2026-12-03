# spec.md — One startup scan on retarget

| | |
|---|---|
| Derived from | [intent.md](intent.md) (2026-12-02) |
| Status | Draft 1 |
| Stage | 2 · Design |

## 1. Summary

[File presenter flag](../file-presenter-flag/spec.md) queues `startupScan()` once from `registerOnMainRunLoop`, after the add-or-skip, on both values of `[behavior] file_presenter`. The tree on 2026-12-02 also calls `startupScan()` directly inside `performRetarget`, and config reload calls `retargetAndWait`, which blocks until that function returns. `func retarget` only enqueues `performRetarget` and has no caller. Every retarget therefore walks the folder twice, and a stale generation can still have been scanned before `scheduleRegister`'s guard runs.

This change leaves one call: `registerOnMainRunLoop` queues `startupScan()` onto `presentedItemOperationQueue`. `retarget` is the only retarget API. It enqueues `performRetarget` and returns. The macOS reload smoke waits for the enqueue that this queued scan writes. The Linux text scan reads function bodies by name, so a second `startupScan()` call fails it, and `removeFilePresenter` is required in `performRetarget` and `deinit`. `PresenterRegistration.swift` ends with a newline.

## 2. Goals and non-goals

**Goals**

- G1. Initial start and each retarget that is still the current generation run `startupScan()` once.
- G2. That call is the one queued from `registerOnMainRunLoop` after the add-or-skip, on both flag values.
- G3. Config reload calls one non-blocking `retarget`. The process does not wait on `presentedItemOperationQueue` from that queue.
- G4. `tests/linux-unit.sh` fails when `startupScan()` is invoked from any function other than `registerOnMainRunLoop`, and it anchors `removeFilePresenter` on `performRetarget` and `deinit`.
- G5. `PresenterRegistration.swift` ends with a newline, and the Linux script fails when it does not.
- G6. `tests/macos-watcher.sh` still proves the pre-reload file in a new folder is nudged by that one queued scan.
- G7. `AGENTS.md` states the single call path and the non-blocking retarget.

**Non-goals**

- Do not add a settle timer, a readiness timer, a product polling loop, or a latency above `0` on the detection path.
- Do not change the default of `[behavior] file_presenter`. Absent and `false` stay false. The example file stays `file_presenter = false`.
- Do not change the four-row `presenterRegistrationAction` table, `WatchPathGate`, the four `presentedSubitem` methods, `WatchScope`, `readinessDecision`, the claim triple, `WebhookNotifier`, or `claimCoordinator`.
- Do not change FSEvents flags or latency. The stream still uses `kFSEventStreamEventIdSinceNow`.
- Do not install a binary, write a live config, load a LaunchAgent, write under a home `Backups` directory, change pins, or push a tag.
- Do not edit `intent/file-presenter-flag/` or any other intent folder. Those folders stay the historical record.
- Do not change `docs/setup.md`, `docs/restore.md`, `README.md`, or `drop-box-watcher.example.toml`. User-visible flag behavior is unchanged.
- Do not change `scripts/release-version.sh` or `.github/workflows/release.yml`.
- This design pull request does not add `plan.md` and does not change Swift, tests, or `AGENTS.md`. The plan is a later pull request. The build is one phase after that plan.

**Release phasing.** The call path, the retarget API, the text scans, the trailing newline, the reload-smoke synchronization, and the `AGENTS.md` sentence are one build phase after the plan. Nothing in this change is cut to a later intent. A new idea after this ships starts a new `intent/<slug>/`.

## 3. Principles

- P1. A start or a current retarget scans the folder once.
- P2. The scan shares the generation guard that already wraps registration. A superseded retarget does not scan.
- P3. `retarget` returns after enqueueing the swap. Blocking on the serial presenter queue from work that already holds that queue deadlocks.
- P4. A text scan that cannot see a second call site does not enforce P1.
- P5. The no-timer rule and the default-off presenter flag stay closed. Docs and tests stay generic. Prose about this repo says "this repo".

## 4. Users and scenarios

- S1. **Initial start, flag omitted or false.** `main.swift` calls `start()` and then `scheduleRegister()`. The main-queue block queues one `startupScan()`. A file that is already in the watch folder is nudged once. The log has `fsevents stream started` and has no presenter registration line.
- S2. **Reload to a new folder, flag omitted.** The process swaps the folder, restarts FSEvents, and queues one scan after the generation check. A regular file placed in the new folder before the config write is nudged once. The log for that reload has no presenter line.
- S3. **Reload that only changes the flag.** Registration follows the existing four-row table. The same main-queue block still queues one scan. A same-folder reload does not clear the claim set, so files already claimed are not posted again.
- S4. **Two retargets before the first main-queue block runs.** Each `performRetarget` increments `presenterGeneration`. The earlier block returns on the generation guard before `addFilePresenter` and before `startupScan()`. Only the later generation scans.

## 5. Functional requirements

FR1. **One `startupScan()` call.** In `drop-box-watcher/Watcher.swift` the invocation `startupScan()` appears once. The enclosing function is `registerOnMainRunLoop`. The private function declaration stays. `performRetarget`, `start`, `retarget`, `deinit`, and every other function do not call it. `main.swift` does not call it.

`registerOnMainRunLoop` queues that call on `presentedItemOperationQueue` after the add-or-skip decision, on both flag values. The call is outside the brace block that contains `addFilePresenter`. When `presenterRegistrationAction` says `add`, the lines `registering file presenter` and `registered file presenter` are still written around `addFilePresenter`, and the scan is queued after that. When it says not to add, those two lines are not written, `addFilePresenter` is not called, and the scan is still queued.

`scheduleRegister` keeps its generation guard. A stale generation returns before `registerOnMainRunLoop`, so it neither adds a presenter nor queues a scan. `start()` still logs `started watch_folder=` and still starts FSEvents before `scheduleRegister`. Initial start remains `start()` then `scheduleRegister()` in `main.swift`. A retarget reaches the same block only through `scheduleRegister()` at the end of `performRetarget`.

The scan body is unchanged: `WatchScope` with `.skipsHiddenFiles`, then the existing recheck, on `presentedItemOperationQueue`.

Checked 2026-12-02 in `drop-box-watcher/Watcher.swift`: `performRetarget` calls `self.startupScan()` and then `self.scheduleRegister()`, and `registerOnMainRunLoop` queues `self.startupScan()` again. `drop-box-watcher/main.swift` calls `start()` and `scheduleRegister()` before `dispatchMain()`, and `reloadNow()` does not retarget when `decideConfigReload` returns `.unchanged`.

FR2. **One retarget API.** `retarget` is the only retarget entry point. It takes the same parameters it takes today (`folderURL`, `ignorePatterns`, `filePresenter`, `notifier`, `log`), enqueues `performRetarget` on `presentedItemOperationQueue` with `addOperation`, and returns. Its comment states that the swap is enqueued, that the startup scan is queued later from `registerOnMainRunLoop`, and that in-flight webhook posts stay on the notifier they already use.

`retargetAndWait` is deleted. `Watcher.swift` and `main.swift` do not contain `retargetAndWait` or `waitUntilFinished`. `applyReloadedConfig` in `main.swift` calls `retarget` with the reloaded folder, ignore list, `filePresenter`, notifier, and log. It does not wait for that call.

`performRetarget` stays private and is called only from `retarget`. Its body keeps the current order except the deleted scan: stop FSEvents, store `filePresenter`, remove the presenter when `presenterRegistrationAction` says `remove`, then update the folder, `presentedItemURL`, ignore list, notifier, and log, clear claims only when the resolved folder path changes, increment `presenterGeneration`, call `start()`, call `scheduleRegister()`. After a remove it still clears `filePresenterRegistered` and writes `removed file presenter`. It does not write that line when the remove is skipped.

`deinit` still removes the presenter only when `presenterRegistrationAction` says `remove`. It does not scan and it does not retarget.

FR3. **Queue and deadlock.** `presentedItemOperationQueue` stays a serial queue (`maxConcurrentOperationCount` is `1`). Presenter callbacks, `handleURLs`, and `startupScan` run on it. `performRetarget` runs on it because `retarget` enqueued it there.

A blocking wait for an operation on that queue, made from work that is already running on that queue, deadlocks: the waiter holds the only slot, and the waited operation cannot start. `retarget` does not block. Do not add a blocking retarget. Do not call a blocking retarget from `presentedItemOperationQueue`. `performRetarget` does not wait for `registerOnMainRunLoop` and does not wait for the `startupScan` that block queues onto the same queue. It does not call `DispatchQueue.main.sync`.

`registerOnMainRunLoop` runs on the main queue from the `DispatchQueue.main.async` block in `scheduleRegister`, after `dispatchMain()` is driving that queue. `addFilePresenter` stays in that function. The scan operation it enqueues does not use a synchronous hop back to the main queue. `enqueueClaims` keeps `DispatchQueue.main.async`.

Config reload runs on the `drop-box-watcher.config-reload` queue inside `ConfigWatch.reread`, which calls `apply`. That queue is neither the main queue nor `presentedItemOperationQueue`. `applyReloadedConfig` calls `retarget` and returns. `writeReloadLine("config reloaded")` still runs before `apply`, which is why the smoke must wait for later log lines (FR6).

Checked 2026-12-02: `retargetAndWait` is the only production caller and it uses `addOperations([op], waitUntilFinished: true)`. A repo search finds no caller of `func retarget`. The blocking wait is safe today only because the caller is the config-reload queue and `performRetarget` does not wait for the main queue. This spec removes that wait with the extra scan it was covering.

FR4. **Registration behavior stays.** The four rows of `presenterRegistrationAction` stay. `addFilePresenter` still appears only in `registerOnMainRunLoop`. `removeFilePresenter` still appears only in `performRetarget` and `deinit`. The iCloud exclude check in `registerOnMainRunLoop` stays on that function for both flag values. `filePresenterRegistered` still starts false. Setting `presentedItemURL` is still not registration. The type keeps `NSFilePresenter` and the four callbacks. Each callback still consults `WatchPathGate` before filesystem access or a presenter log line.

FR5. **Linux text scan.** `tests/linux-unit.sh` parses `drop-box-watcher/Watcher.swift` by brace-matching function bodies. A function's name is the identifier after `func `, or `deinit`. The identifier is the whole word: `retarget` and `retargetAndWait` are different names. The scan does not use `find("func retarget")` and does not use a fixed character window.

- Invocations of `startupScan()` are counted after line comments are ignored and after the declaration `func startupScan` is ignored. The count is one. That invocation's enclosing function is `registerOnMainRunLoop`. Any other enclosing function fails the script. Zero invocations fail the script. Inside that body the invocation is after `addFilePresenter` when that call is present, and it is not inside the brace block that contains `addFilePresenter`.
- `removeFilePresenter` occurs twice in the file: once in the body of `performRetarget`, once in the body of `deinit`. Any other enclosing function fails the script. A missing body fails the script.
- `addFilePresenter` occurs once, in the body of `registerOnMainRunLoop`.
- `retargetAndWait` and `waitUntilFinished` do not occur in `Watcher.swift` or in `drop-box-watcher/main.swift`.
- The body of `applyReloadedConfig` contains `retarget(` and does not contain `retargetAndWait`.
- `PresenterRegistration.swift` is read as bytes. The script fails when the file is empty or the last byte is not a newline (`\n`). One newline after the closing brace satisfies this. The script still fails when that file contains `CoreServices`, `NSFileCoordinator`, `FileManager`, `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, or `sleep(`.
- The existing `presentedSubitem` / `WatchPathGate` scan stays. `Watcher.swift` and `WatchScope.swift` still fail the script on `Task.sleep`, `usleep`, `sleep(`, `Timer`, or `asyncAfter`.

`main.swift` and `Watcher.swift` stay out of the `swiftc` line. `Watcher.swift` imports `CoreServices`. The script text-scans them. `PresenterRegistration.swift` stays on the `swiftc` line. The four-row unit test in `tests/drop-box-watcher-tests.swift` stays.

Checked 2026-12-02 in `tests/linux-unit.sh`: the remove check is `text.find("func retarget")` and a 2500-character slice. That finds `func retarget` first. The name is a prefix of `func retargetAndWait`. The slice is long enough to include `removeFilePresenter` inside `performRetarget`, so the check passes against the unused function. The `startupScan()` count uses only the slice of `func registerOnMainRunLoop`, so the call in `performRetarget` is outside it.

FR6. **Reload smoke synchronization.** `tests/macos-watcher.sh` keeps the lines `macos-watcher: build OK`, `macos-watcher: notify OK`, and `macos-watcher: unchanged OK`. The harness may poll. The product path does not sleep and does not gain `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, or `sleep(`.

The second-folder reload, with `file_presenter` omitted, is the case that depends on the scan:

- A regular file is created in the new folder before the config write. The new stream uses `kFSEventStreamEventIdSinceNow`, so that create is not an FSEvents delivery. The queued `startupScan()` is what logs `webhook enqueue files=second.txt` and posts the file.
- The script records the log size, writes the config, and polls the bytes after that size until they contain `config reloaded`, `started watch_folder=` for the new folder, and `fsevents stream started`.
- It then polls those same bytes for `webhook enqueue files=second.txt` for at least 15 seconds. `start()` logs the stream line before `scheduleRegister()` runs, and the scan runs later, after the main-queue block. The script treats the enqueue as pending until the poll sees it. It does not fail at the moment `fsevents stream started` appears.
- It then polls for one POST of that file. Only after that POST does it create the file that the new stream must see.
- From the recorded log size until that post-stream file is created, the new log bytes contain `webhook enqueue files=second.txt` once.

The omitted-flag start, the invalid-config and mode-`0644` rejections, the top-level file, `.DS_Store`, grow, nested-drop, and emptied-folder cases stay. A cold start with `file_presenter = true` still logs `registered file presenter` and still posts a pre-existing file and a file created after that line. A reload of the running process from omitted to true logs `registered file presenter`, keeps the pid, and posts a file created after that line. A following reload to false logs `removed file presenter`, does not log a later `registered file presenter`, keeps the pid, and posts a file created after the remove line. A same-folder flag reload does not clear claims. The script does not stat a protected folder and does not move a file into one.

The build does not put `startupScan()` back into `performRetarget`, and does not reintroduce `retargetAndWait`, to make this section pass. The poll is the synchronization.

FR7. **Trailing newline.** `drop-box-watcher/PresenterRegistration.swift` is unchanged except that it ends with a newline. The function `presenterRegistrationAction` and the four rows stay. Checked 2026-12-02: the file's last byte is `}` and there is no newline after it.

FR8. **Agent note.** In the same build phase, the `AGENTS.md` bullet under Things agents get wrong that already names `addFilePresenter`, `removeFilePresenter`, and `startupScan()` is replaced with:

> Do not call `NSFileCoordinator.addFilePresenter` or `removeFilePresenter` unless `[behavior] file_presenter` is true; the default is false when the key is omitted. Do not add a re-check timer. `startupScan()` runs once on start and once on retarget, queued from `registerOnMainRunLoop`, whether or not the presenter is registered; do not also call it from `performRetarget`. The only retarget entry point is non-blocking `retarget`; do not wait on `presentedItemOperationQueue` from that queue. When a presenter callback runs, `WatchPathGate` still runs before filesystem access.

The bullet about not statting a presenter path outside the watch directory stays. No hostname, machine path, or personal name.

FR9. **No new detection wait.** The detection path does not gain `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, `sleep(`, or a dispatch timer. FSEvents latency stays `0`. Webhook retry sleeps inside `WebhookNotifier` stay where they are. `startupScan()` is not rescheduled on an interval. This is the same closure as file-presenter-flag FR8, with the single call site now FR1.

## 6. Acceptance criteria

AC1. `bash tests/linux-unit.sh` exits 0 and prints `linux-unit: OK`. The script covers FR5, including one `startupScan()` invocation inside `registerOnMainRunLoop`, `removeFilePresenter` only in `performRetarget` and `deinit`, no `retargetAndWait` and no `waitUntilFinished` in `Watcher.swift` or `main.swift`, `applyReloadedConfig` calling `retarget(`, and `PresenterRegistration.swift` ending in `\n`. The `WatchPathGate` scans still fail the script when a listed token is present. The four `presenterRegistrationAction` rows still pass.

AC2. In `Watcher.swift`, `performRetarget` contains no `startupScan()` call. `registerOnMainRunLoop` queues it once, after the add-or-skip, outside the `addFilePresenter` block. `scheduleRegister` still returns before that function when the generation is stale.

AC3. On macOS, `bash tests/macos-watcher.sh` prints `macos-watcher: build OK`, `macos-watcher: notify OK`, and `macos-watcher: unchanged OK`. The second-folder reload meets FR6, including one `webhook enqueue files=second.txt` for the pre-reload file and a POST of that file before the post-stream file is created. The omitted-flag, cold-start, and flag-toggle assertions in FR6 pass. This environment cannot run that script; the pull request's `macos` check is that evidence.

AC4. The `AGENTS.md` bullet matches FR8. `bash tests/setup-docs.sh` prints `setup-docs: all checks passed`. `bash tests/no-secrets.sh` prints `no-secrets: all checks passed`.

AC5. `git diff` for `drop-box-watcher/Readiness.swift`, `drop-box-watcher/WatchPathGate.swift`, `drop-box-watcher/WatchScope.swift`, `drop-box-watcher/PresenterRegistration.swift` aside from a final newline, `docs/setup.md`, `docs/restore.md`, `README.md`, and `drop-box-watcher.example.toml` shows no behavior change. `Watcher.swift` contains no `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, `sleep(`, `retargetAndWait`, or `waitUntilFinished`. `[behavior] file_presenter` still defaults to false when the key is omitted.

## 7. Design decisions

**D1 — `startupScan()` is queued once from `registerOnMainRunLoop`.** Checked 2026-12-02. Initial start never enters `performRetarget`; it calls `scheduleRegister()` from `main.swift`. Retarget calls `scheduleRegister()` at the end of `performRetarget`. Both already meet in `registerOnMainRunLoop`, after the generation guard and after the add-or-skip. That is file-presenter-flag FR4 and FR8 and plan step 3. The direct call in `performRetarget` runs before that guard, so a retarget that a later generation supersedes can already have scanned, which breaks the "stale generation returns before the scan" rule in file-presenter-flag FR3. Claims then hide the second walk of the surviving generation: the later scan finds the claim and does not enqueue again, which is why a smoke that only requires one POST still passes. What was rejected: leaving both calls; moving the only call into `performRetarget` (initial start would not scan); adding a second call in `start()` (two call sites, and the scan would sit ahead of the generation guard).

**D2 — The retarget API is non-blocking `retarget`.** Checked 2026-12-02. `main.swift` calls `retargetAndWait`. Nothing calls `retarget`. The blocking function's comment says it waits until the folder swap and the startup scan finish. That wait includes the scan only because D1's rejected call sits inside `performRetarget`. After D1, the scan runs from a later main-queue block, and waiting for it from `performRetarget` deadlocks the serial presenter queue (FR3). The config-reload queue does not need the wait: a later `reread` on that same serial queue sees the config `applyReloadedConfig` stores before `retarget`, and two `performRetarget` operations already serialize on `presentedItemOperationQueue`, with the generation guard dropping the stale block (S4). What was rejected: keeping `retargetAndWait` and deleting `retarget`; keeping both; making `retargetAndWait` wait for the queued scan.

**D3 — The text scan names `performRetarget`.** The production remove runs in `performRetarget`, which is the body `retarget` enqueues, and in `deinit`. Anchoring on the string `func retarget` selects the thin wrapper and is also a prefix of `retargetAndWait`. A 2500-character window from that hit reaches the real call by accident. Brace-matched bodies and a whole-file invocation count make a second `startupScan()` fail even when it sits outside `registerOnMainRunLoop`. What was rejected: a longer window, and counting calls only inside `registerOnMainRunLoop`.

**D4 — The smoke waits on the queued scan.** The second-folder file is created before the config write, so `kFSEventStreamEventIdSinceNow` will not deliver it. The script already polls for `webhook enqueue files=second.txt` for 15 seconds after it has seen `fsevents stream started`. That order matches D1: `start()` logs the stream line, and the scan is queued afterward. The harness keeps that poll and requires the enqueue line once. It does not need `retarget` to return after the scan, and `retarget` does not. What was rejected: a product sleep, a settle timer, and restoring the synchronous scan so the enqueue exists before `performRetarget` returns.

**D5 — `PresenterRegistration.swift` is a text file.** The missing newline is hygiene on the file the Linux script already compiles and pattern-scans. The behavior of `presenterRegistrationAction` stays. The script checks the last byte so the newline cannot disappear without a failure. What was rejected: rewriting the function to force a newline, and leaving the byte unchecked.

**D6 — Publish behavior is unchanged.** `.github/workflows/release.yml` runs job `publish` on every push to `main`. With no `release:minor` or `release:major` label, `scripts/release-version.sh` chooses the next patch tag. A merge of this design, and a later merge of the build, can each publish that patch for the binaries already built. This intent does not change that job. Agents do not push a tag by hand. Do not add a release label.

## 8. Open questions

None. The intent's three questions are closed by D1, D2, and D3. D4 and D5 close the smoke harness and the trailing newline.
