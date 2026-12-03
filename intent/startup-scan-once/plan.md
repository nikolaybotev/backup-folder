# plan.md — One startup scan on retarget

| | |
|---|---|
| Implements | [spec.md](spec.md) Draft 1 |
| Status | Draft 1 |
| Stage | 3 · Build |

Spec wins. An amendment that keeps the goals is written into the spec in the same commit, and the coverage row moves in that commit. An amendment that drops a goal is a cut. A procedure fix that does not contradict the spec is recorded in the plan only.

The spec pull request is already on `main`. This pull request adds `plan.md` only. It does not change Swift, tests, or docs. Phase 0 is the later build pull request.

Merging this pull request to `main` runs job `publish` in `.github/workflows/release.yml`. With no `release:minor` or `release:major` label, `scripts/release-version.sh` chooses the next patch tag and may publish a GitHub release of the binaries already on `main`. Merging Phase 0 runs that same job again. This intent does not change the version scheme, `scripts/release-version.sh`, or `.github/workflows/release.yml`. Do not add a release label. Do not push a tag by hand.

## Stops

None. The intent's three questions are closed by D1, D2, and D3. The smoke harness is closed by D4. The trailing newline is closed by D5. The no-timer rule and the default-off presenter flag are closed by FR8 and FR9.

## This pull request (plan only)

Files: `intent/startup-scan-once/plan.md` only.

DoD: `git diff --name-only origin/main` lists only `intent/startup-scan-once/plan.md`. `bash tests/no-secrets.sh` exits 0 and prints `no-secrets: all checks passed`.

## Acceptance-criteria coverage

| AC | Check | Phase |
|---|---|---|
| AC1 | `bash tests/linux-unit.sh` (one `startupScan()` in `registerOnMainRunLoop`, `removeFilePresenter` only in `performRetarget` and `deinit`, no `retargetAndWait` or `waitUntilFinished`, `applyReloadedConfig` calls `retarget(`, `PresenterRegistration.swift` ends in `\n`, `WatchPathGate` scans, four `presenterRegistrationAction` rows) | 0 |
| AC2 | `performRetarget` has no `startupScan()`; `registerOnMainRunLoop` queues it once after the add-or-skip, outside the `addFilePresenter` block; `scheduleRegister` returns before that function when the generation is stale | 0 |
| AC3 | `bash tests/macos-watcher.sh`: second-folder enqueue polled after `fsevents stream started`, one `webhook enqueue files=second.txt`, POST before the post-stream file; omitted-flag, cold-start, and flag-toggle assertions | 0 |
| AC4 | `AGENTS.md` bullet matches FR8; `bash tests/setup-docs.sh`; `bash tests/no-secrets.sh` | 0 |
| AC5 | `git diff` empty for the files named in the phase except a final newline on `PresenterRegistration.swift`; no timer tokens, `retargetAndWait`, or `waitUntilFinished` in `Watcher.swift`; omitted `file_presenter` stays false | 0 |

## Phase 0 — One scan, one retarget, text scan, newline, smoke

One pull request. The call site, the retarget API, the Darwin-free text scan, the trailing newline, the macOS reload smoke, and the `AGENTS.md` bullet land together. Do not split them.

On the tree this phase starts from, `performRetarget` calls `self.startupScan()` and then `self.scheduleRegister()`, and `registerOnMainRunLoop` queues `self.startupScan()` again. `applyReloadedConfig` calls `retargetAndWait`, which uses `waitUntilFinished: true`. `func retarget` has no production caller. `tests/linux-unit.sh` anchors `removeFilePresenter` with `text.find("func retarget")` and a 2500-character slice, and counts `startupScan()` only inside the `registerOnMainRunLoop` slice. `drop-box-watcher/PresenterRegistration.swift` ends with `}` and no newline after that brace.

Files: `drop-box-watcher/Watcher.swift`, `drop-box-watcher/main.swift`, `tests/linux-unit.sh`, `tests/macos-watcher.sh`, `drop-box-watcher/PresenterRegistration.swift`, `AGENTS.md`.

Do not edit: `drop-box-watcher/Readiness.swift`, `drop-box-watcher/WatchPathGate.swift`, `drop-box-watcher/WatchScope.swift`, `drop-box-watcher/WebhookNotifier.swift`, `drop-box-watcher/Config.swift`, `drop-box-watcher/ConfigReload.swift`, `drop-box-watcher/ConfigWatch.swift`, `tests/drop-box-watcher-tests.swift`, `launchd/`, `Package.swift`, `scripts/build.sh`, `scripts/release-version.sh`, `scripts/install-tools.sh`, `.github/workflows/release.yml`, `.github/workflows/codeql.yml`, `.github/workflows/test.yml`, `docs/setup.md`, `docs/restore.md`, `README.md`, `drop-box-watcher.example.toml`, `Sources/backup-folder/main.swift`, other `intent/` folders, or `intent/startup-scan-once/intent.md` and `spec.md` unless an amendment that keeps the goals lands in the same commit as the coverage-row move. Do not install a binary, write a live config, load a LaunchAgent, or write under a home `Backups` directory. Do not change pins. Do not push a tag. Do not add a command-line switch. Do not add a settle timer, a readiness timer, a product polling loop, or a latency above `0`.

1. In `drop-box-watcher/Watcher.swift`, leave one `startupScan()` invocation. It stays the call `registerOnMainRunLoop` already queues on `presentedItemOperationQueue` after the add-or-skip, on both flag values, outside the brace block that contains `addFilePresenter`. Delete `self.startupScan()` from `performRetarget`. `start`, `retarget`, `deinit`, and every other function do not call it. `main.swift` does not call it.

   `performRetarget` keeps its current order except that deleted call: stop FSEvents, store `filePresenter`, remove the presenter when `presenterRegistrationAction` says `remove` (then clear `filePresenterRegistered` and write `removed file presenter`; do not write that line when the remove is skipped), update the folder, `presentedItemURL`, ignore list, notifier, and log, clear claims only when the resolved folder path changes, increment `presenterGeneration`, call `start()`, call `scheduleRegister()`. It does not scan.

   `scheduleRegister` keeps the generation guard. A stale generation returns before `registerOnMainRunLoop`, so it neither adds a presenter nor queues a scan. Two retargets before the first main-queue block runs still leave only the later generation to scan. `start()` still logs `started watch_folder=` and still starts FSEvents before `scheduleRegister`. Initial start in `main.swift` stays `start()` then `scheduleRegister()` before `dispatchMain()`. A retarget reaches that block only through `scheduleRegister()` at the end of `performRetarget`.

   The scan body is unchanged: `WatchScope` with `.skipsHiddenFiles`, then the existing recheck, on `presentedItemOperationQueue`. `enqueueClaims` keeps `DispatchQueue.main.async`. The queued scan does not use a synchronous hop back to the main queue.

   `registerOnMainRunLoop` keeps the iCloud exclude check for both flag values. When `presenterRegistrationAction` says `add`, the lines `registering file presenter` and `registered file presenter` stay around `addFilePresenter`, and the scan is queued after that block. When it says not to add, those two lines are not written, `addFilePresenter` is not called, and the scan is still queued. `addFilePresenter` still appears only in `registerOnMainRunLoop`. `removeFilePresenter` still appears only in `performRetarget` and `deinit`. `deinit` still removes only when the action says `remove`. It does not scan and it does not retarget.

   Leave the four `presentedSubitem` methods. Each still consults `WatchPathGate` before filesystem access or a presenter log line. `presentedItemURL` is still not registration. `filePresenterRegistered` still starts false. `presentedItemOperationQueue` stays serial (`maxConcurrentOperationCount` is `1`). FSEvents creation stays `kFSEventStreamCreateFlagFileEvents`, `kFSEventStreamCreateFlagUseCFTypes`, and `kFSEventStreamCreateFlagNoDefer`, with latency `0`, and `kFSEventStreamEventIdSinceNow`. `claimCoordinator` stays `NSFileCoordinator()` with no file-presenter argument.

   The detection path does not gain `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, `sleep(`, or a dispatch timer. `startupScan()` is not rescheduled on an interval. Webhook retry sleeps inside `WebhookNotifier` stay where they are.

2. `retarget` is the only retarget API. It keeps today's parameters (`folderURL`, `ignorePatterns`, `filePresenter`, `notifier`, `log`), enqueues `performRetarget` on `presentedItemOperationQueue` with `addOperation`, and returns. Replace its comment so it states that the swap is enqueued, that the startup scan is queued later from `registerOnMainRunLoop`, and that in-flight webhook posts stay on the notifier they already use.

   Delete `retargetAndWait`. `Watcher.swift` and `main.swift` do not contain `retargetAndWait` or `waitUntilFinished`. `performRetarget` stays private and is called only from `retarget`.

   A blocking wait for an operation on `presentedItemOperationQueue`, made from work that is already running on that queue, deadlocks: the waiter holds the only slot, and the waited operation cannot start. Do not add a blocking retarget. Do not call a blocking retarget from `presentedItemOperationQueue`. `performRetarget` does not wait for `registerOnMainRunLoop`, does not wait for the `startupScan` that block queues onto the same queue, and does not call `DispatchQueue.main.sync`.

   In `drop-box-watcher/main.swift`, `applyReloadedConfig` calls `retarget` with the reloaded folder, ignore list, `filePresenter`, notifier, and log, and returns. It does not wait. It still stores the reloaded config before that call. `ConfigWatch.reread` still writes `config reloaded` before `apply`. Do not move that line. `reloadNow()` still does not retarget when `decideConfigReload` returns `.unchanged`. The config-reload queue stays `drop-box-watcher.config-reload`, which is neither the main queue nor `presentedItemOperationQueue`.

3. In `tests/linux-unit.sh`, replace the `func retarget` lookup, the 2500-character window, the 800-character `addFilePresenter` lookbehind, and the `registerOnMainRunLoop` slice count. Do not leave `text.find("func retarget")` or a fixed character window as the check. Brace-match function bodies the way the `presentedSubitem` scan in the same script already walks braces. A function's name is the identifier after `func `, compared as a whole word, or `deinit`. `retarget`, `retargetAndWait`, and `performRetarget` are different names. A closure is not a function. The enclosing function of an invocation is the nearest `func` or `deinit` whose body contains it.

   Count `startupScan()` after line comments are ignored and after the declaration `func startupScan` (including its parameter list) is ignored. The declaration contains the characters `startupScan()` and must not count. The count is one. That invocation's enclosing function is `registerOnMainRunLoop`. Zero invocations fail the script. Any other enclosing function, including `performRetarget`, fails the script. Inside that body the invocation is after `addFilePresenter` when that call is present, and it is not inside the brace block that contains `addFilePresenter`.

   `removeFilePresenter` occurs twice in the file: once in the body of `performRetarget`, once in the body of `deinit`. Any other enclosing function fails the script. A missing `performRetarget` or `deinit` body fails the script. `addFilePresenter` occurs once, in the body of `registerOnMainRunLoop`.

   `retargetAndWait` and `waitUntilFinished` do not occur in `Watcher.swift` or in `drop-box-watcher/main.swift`. The body of `applyReloadedConfig` contains `retarget(` and does not contain `retargetAndWait`.

   Read `PresenterRegistration.swift` as bytes. Fail when the file is empty or the last byte is not `\n`. One newline after the closing brace satisfies this. Keep the forbidden-pattern scan of that file (`CoreServices`, `NSFileCoordinator`, `FileManager`, `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, `sleep(`). Keep the `presentedSubitem` / `WatchPathGate` scan. `Watcher.swift` and `WatchScope.swift` still fail the script on `Task.sleep`, `usleep`, `sleep(`, `Timer`, or `asyncAfter`.

   `main.swift` and `Watcher.swift` stay out of the `swiftc` line. `Watcher.swift` imports `CoreServices`. `PresenterRegistration.swift` stays on the `swiftc` line. The four-row unit test in `tests/drop-box-watcher-tests.swift` stays and is not edited.

4. `drop-box-watcher/PresenterRegistration.swift` is unchanged except that it ends with a newline. Do not rewrite `presenterRegistrationAction`. The four rows stay.

5. In `tests/macos-watcher.sh`, keep `macos-watcher: build OK`, `macos-watcher: notify OK`, and `macos-watcher: unchanged OK`. The harness may poll. The product path does not sleep and does not gain `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, or `sleep(`. The script does not stat a protected folder and does not move a file into one.

   The second-folder reload, with `file_presenter` omitted, is the case that depends on the one queued scan. Keep creating the regular file in the new folder before the config write. The new stream uses `kFSEventStreamEventIdSinceNow`, so that create is not an FSEvents delivery. Record the log size, write the config, and poll the bytes after that size until they contain `config reloaded`, `started watch_folder=` for the new folder, and `fsevents stream started`. The existing separate `wait_for_new_log_line` calls may stay for those three lines.

   Only after `fsevents stream started` is in those bytes, poll the same bytes for `webhook enqueue files=second.txt` for at least 15 seconds. `start()` logs the stream line before `scheduleRegister()` runs, and the scan runs later, after the main-queue block. Treat the enqueue as pending until that later poll sees it. Do not fail at the moment `fsevents stream started` appears. Do not fold the enqueue needle into the wait that accepts the stream line. Do not shorten that enqueue poll below 15 seconds.

   Then poll for one POST of that file. Before creating the file the new stream must see, the new log bytes from the recorded size contain `webhook enqueue files=second.txt` once. Only after that POST create the post-stream file. The reload log still has no presenter line.

   Do not put `startupScan()` back into `performRetarget`, and do not reintroduce `retargetAndWait`, to make this section pass. The poll is the synchronization.

   Keep the omitted-flag start, the invalid-config and mode-`0644` rejections, the top-level file, `.DS_Store`, grow, nested-drop, and emptied-folder cases. A cold start with `file_presenter = true` still logs `registered file presenter` and still posts a pre-existing file and a file created after that line. A reload of the running process from omitted to true logs `registered file presenter`, keeps the pid, and posts a file created after that line. A following reload to false logs `removed file presenter`, does not log a later `registered file presenter`, keeps the pid, and posts a file created after the remove line. A same-folder flag reload does not clear claims.

6. In the same pull request, replace the `AGENTS.md` bullet under Things agents get wrong that already names `addFilePresenter`, `removeFilePresenter`, and `startupScan()` with:

   > Do not call `NSFileCoordinator.addFilePresenter` or `removeFilePresenter` unless `[behavior] file_presenter` is true; the default is false when the key is omitted. Do not add a re-check timer. `startupScan()` runs once on start and once on retarget, queued from `registerOnMainRunLoop`, whether or not the presenter is registered; do not also call it from `performRetarget`. The only retarget entry point is non-blocking `retarget`; do not wait on `presentedItemOperationQueue` from that queue. When a presenter callback runs, `WatchPathGate` still runs before filesystem access.

   The bullet about not statting a presenter path outside the watch directory stays. No hostname, machine path, or personal name. Prose about this repo says "this repo".

   Do not change `README.md`, `drop-box-watcher.example.toml`, `docs/setup.md`, or `docs/restore.md`. `[behavior] file_presenter` still defaults to false when the key is omitted. The example file stays `file_presenter = false`.

DoD: Run these on the Phase 0 commit. `bash tests/linux-unit.sh` exits 0 and prints `linux-unit: OK`, including one `startupScan()` invocation inside `registerOnMainRunLoop`, `removeFilePresenter` only in `performRetarget` and `deinit`, no `retargetAndWait` and no `waitUntilFinished` in `Watcher.swift` or `main.swift`, `applyReloadedConfig` calling `retarget(`, `PresenterRegistration.swift` ending in `\n`, the `WatchPathGate` scans, and the four `presenterRegistrationAction` rows. `bash tests/setup-docs.sh` prints `setup-docs: all checks passed`. `bash tests/no-secrets.sh` prints `no-secrets: all checks passed`. The pull request's `macos` and `linux` checks are green. A cancelled check has not succeeded. `macos` is green only when `bash tests/macos-watcher.sh` printed `macos-watcher: build OK`, `macos-watcher: notify OK`, and `macos-watcher: unchanged OK`, and the second-folder poll in step 5 passed, including one `webhook enqueue files=second.txt` for the pre-reload file and a POST of that file before the post-stream file is created. `git diff` for `drop-box-watcher/Readiness.swift`, `drop-box-watcher/WatchPathGate.swift`, `drop-box-watcher/WatchScope.swift`, `docs/setup.md`, `docs/restore.md`, `README.md`, and `drop-box-watcher.example.toml` is empty. `PresenterRegistration.swift` differs only by a final newline. `performRetarget` contains no `startupScan()`. `Watcher.swift` contains no `Timer`, `asyncAfter`, `Task.sleep`, `usleep`, `sleep(`, `retargetAndWait`, or `waitUntilFinished`. FSEvents flags and latency stay. `claimCoordinator` stays `NSFileCoordinator()` with no file-presenter argument. Omitted `file_presenter` still parses as false. Do not add a product sleep to make the smoke pass. This environment cannot run `tests/macos-watcher.sh`; the `macos` check is that evidence.
