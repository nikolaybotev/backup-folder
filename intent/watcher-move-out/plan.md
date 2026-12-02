# plan.md — Watcher move out

| | |
|---|---|
| Implements | [spec.md](spec.md) Draft 1 |
| Status | Draft 1 |
| Stage | 3 · Build |

Spec wins. An amendment that keeps the goals is written into the spec in the same commit, and the coverage row moves in that commit. An amendment that drops a goal is a cut. A procedure fix that does not contradict the spec is recorded in the plan only.

The spec pull request is already on `main`. This pull request adds `plan.md` only. It does not change Swift, tests, or docs. Phase 0 is the later build pull request.

Merging this pull request to `main` runs job `publish` in `.github/workflows/release.yml`. With no `release:minor` or `release:major` label, `scripts/release-version.sh` chooses the next patch tag and may publish a GitHub release of the binaries already on `main`. Merging Phase 0 runs that same job again. This intent does not change the version scheme, `scripts/release-version.sh`, or `.github/workflows/release.yml`. Do not add a release label. Do not push a tag by hand.

## Stops

None. The audit question is closed by FR4 and FR6. Phase 0 records the method list it read and does not add a presenter method.

## This pull request (plan only)

Files: `intent/watcher-move-out/plan.md` only.

DoD: `git diff --name-only origin/main` lists only `intent/watcher-move-out/plan.md`. `bash tests/no-secrets.sh` exits 0 and prints `no-secrets: all checks passed`.

## Acceptance-criteria coverage

| AC | Check | Phase |
|---|---|---|
| AC1 | `bash tests/linux-unit.sh` | 0 |
| AC2 | The `presentedSubitem` text scan in `tests/linux-unit.sh` | 0 |
| AC3 | `bash tests/macos-watcher.sh` | 0 |
| AC4 | `bash tests/setup-docs.sh` and `bash tests/no-secrets.sh` | 0 |
| AC5 | Diff of `Readiness.swift` is empty; FSEvents flags and latency stay; `handleURLs` stays ungated | 0 |

## Phase 0 — Lexical gate before filesystem access

One pull request. The gate, the four presenter callbacks, the Darwin-free tests, the text scans, and the two doc sentences land together. Do not split them.

Files: `drop-box-watcher/WatchPathGate.swift`, `drop-box-watcher/Watcher.swift`, `tests/drop-box-watcher-tests.swift`, `tests/linux-unit.sh`, `README.md`, `AGENTS.md`.

Do not edit: `drop-box-watcher/Readiness.swift`, `drop-box-watcher/WatchScope.swift` (behavior), `drop-box-watcher/WebhookNotifier.swift`, `drop-box-watcher/Config.swift`, `drop-box-watcher.example.toml`, `launchd/`, `Sources/`, `Package.swift`, `scripts/build.sh`, `scripts/release-version.sh`, `scripts/install-tools.sh`, `.github/workflows/release.yml`, `.github/workflows/codeql.yml`, `docs/setup.md`, `docs/restore.md`, `tests/macos-watcher.sh`, other `intent/` folders, or `intent/watcher-move-out/intent.md` and `spec.md` unless an amendment that keeps the goals lands in the same commit as the coverage-row move. Do not install a binary, write a live config, load a LaunchAgent, or write under a home `Backups` directory.

1. Add `drop-box-watcher/WatchPathGate.swift`. Foundation only. The `drop-box-watcher` executable target compiles that directory, so `Package.swift` stays unchanged. The file has no `FileManager`, no `resolvingSymlinksInPath`, no `standardizedFileURL`, no `resourceValues`, no `attributesOfItem`, no `destinationOfSymbolicLink`, and no sleep. The forbidden scan is a literal grep, so those substrings must not appear in comments either. `URL.path` is not used inside the file; callers pass strings.

   The comparison is a pure function of path strings, run before any filesystem access:

   - A relative path is outside. Do not absolutize it through the filesystem or by prepending a watch spelling.
   - Drop a trailing slash. The path `/` stays `/`.
   - Drop empty components and `.`.
   - Apply `..` by popping one component. Do not climb above `/`. A relative path that still contains `..` stays relative and is outside.
   - Strip one leading `/private` from the collapsed candidate and from each collapsed watch spelling, the same single-prefix drop `WatchScope.stripPrivatePrefix` uses (if the string has that prefix, drop those characters). The strip is string handling. It is not a stat and not symlink resolution. Copy the drop into this file. Do not call `WatchScope`: its helpers resolve symlinks.
   - A candidate is inside when, after those steps, it is absolute and it equals a spelling, or it has that spelling plus `/` as a prefix, or a spelling is `/`. A sibling whose name only shares a prefix is outside (`/data/watch` does not contain `/data/watch-extra/...`). When a spelling standardizes to `/`, every absolute candidate is inside.
   - The watcher passes two spellings already stored on the presenter: `watchFolderConfigured.path` and `watchFolderURL.path`, set in `init` and `retarget`. Read those properties at callback time. Do not call `resolvingSymlinksInPath` or `standardizedFileURL` on them again. The gate does not resolve either spelling.

   `WatchPathGate.isLexicallyInside(_:watchSpellings:)` is that predicate. `WatchPathGate.subitemMoveEffect(oldPath:newPath:watchSpellings:)` returns one of two values, and neither value stores the destination path:

   - Destination lexically inside: `.recheck`. This covers a move into or within the watch directory, including the other watch spelling, `.`, `..` that stays inside, and extra slashes.
   - Destination lexically outside: `.leave(dropOldClaim:)`. `dropOldClaim` is true only when the old path is lexically inside.

2. Change only the `NSFilePresenter` subitem methods in `drop-box-watcher/Watcher.swift`. The first use of each callback URL is the gate, using `url.path` (or `oldURL.path` and `newURL.path`). That property is not filesystem access. Do not move the gate into `handleURLs`. Leave the FSEvents callback on `handleURLs` with no lexical gate. Leave `presentedItemURL`, `presentedItemOperationQueue`, readiness, the claim triple, the webhook body, and nested candidate selection as they are.

   - `presentedSubitemDidAppear(at:)` and `presentedSubitemDidChange(at:)`: a URL that is lexically inside keeps today's log line and `handleURLs` call. Today's lines stay `presenter callback subitemDidAppear path=` and `presenter callback subitemDidChange path=` plus that URL's path. A URL that is lexically outside returns before `writeLine` and before `handleURLs`.
   - `presentedSubitemDidDisappear(at:)`: a URL that is lexically outside returns immediately. A URL that is lexically inside keeps today's claim-drop: `dropClaims(forStandardizedPath:)` on `url.resolvingSymlinksInPath().standardizedFileURL.path`. That resolution stays after `WatchPathGate` in this method.
   - `presentedSubitem(at:didMoveTo:)` calls `subitemMoveEffect` before it logs and before any filesystem access. Write `WatchPathGate` before every `newURL.path` in this method, including the path passed into the effect. Recheck keeps today's body for the new URL only: log `presenter callback subitemDidMove path=` plus `newURL.path`, then `handleURLs` of that new URL only. Do not read the old URL in the recheck branch. Leave with `dropOldClaim` true does not log the new URL and does not pass it to `handleURLs` or to any filesystem API. It drops the old path's claim by calling `presentedSubitemDidDisappear(at:)` with the old URL only, after the effect has already accepted that old URL. That drop may resolve the old URL. It must not receive the new URL. Leave with `dropOldClaim` false returns. Do not log either path. Do not touch the filesystem. A file and a subfolder use the same rule. Do not stat the destination to tell them apart.

3. Audit, in the build, the `NSFilePresenter` interface the macOS compile of `Watcher.swift` sees, and read `Watcher.swift`. Cover `presentedSubitem(at:didMoveTo:)` and every protocol method whose name contains `Subitem`, plus every `NSFilePresenter` callback the type already implements. The pull request body names each of those methods and says one of two outcomes: the lexical gate runs before filesystem access, or the method is unimplemented and stays unimplemented. This plan already sees four implementations: `presentedSubitemDidChange(at:)`, `presentedSubitemDidAppear(at:)`, `presentedSubitem(at:didMoveTo:)`, and `presentedSubitemDidDisappear(at:)`. Do not add a method this audit does not find already implemented.

4. Extend `tests/drop-box-watcher-tests.swift` with `testWatchPathGate` and call it from `main`. The test calls `isLexicallyInside` and `subitemMoveEffect` with path strings. It does not create the external destination, does not call `FileManager`, and does not instantiate `DropBoxFolderWatcher`. A missing path is not the signal: the strings are never created, a lexically inside path is still `.recheck`, and a lexically outside path is still `.leave`. Assert at least these rows. Watch spellings are `/data/watch` and `/data/watch` unless a row says otherwise.

   - Old `/data/watch/a.md`, new `/other/place/a.md` → leave, drop the old claim.
   - Old `/data/watch/sub/dir/file.md`, new `/other/place/dir` → leave, drop the old claim.
   - Old `/data/watch/a.md`, new `/data/watch/../other/a.md` → leave, drop the old claim.
   - Old `/data/watch/a.md`, new `/data/watch-extra/a.md` → leave, drop the old claim.
   - Old `/data/watch/a.md`, new `/data/watch/sub/b.md` → recheck.
   - Old `/data/watch/a.md`, new `/data/watch/./sub//b.md` → recheck.
   - Old `/other/a.md`, new `/data/watch/b.md` → recheck.
   - Old `/outside/a.md`, new `/also/outside/b.md` → leave, do not drop the old claim.
   - Configured spelling `/tmp/watch`, resolved spelling `/private/tmp/watch`, new `/private/tmp/watch/b.md` → recheck.
   - Those same spellings, old `/tmp/watch/a.md`, new `/private/var/elsewhere/b.md` → leave, drop the old claim.
   - Old `/data/watch/a.md`, new `other/a.md` (relative) → leave, drop the old claim.
   - Watch spelling `/`, old `/outside/a.md`, new `/other/a.md` → recheck.

5. In `tests/linux-unit.sh`, add `drop-box-watcher/WatchPathGate.swift` to the `swiftc` line. Do not add `Watcher.swift` to that line; it imports `CoreServices`. Keep the existing forbidden-pattern scans of `Readiness.swift`, `Watcher.swift`, and `WatchScope.swift`. Fail the script when `WatchPathGate.swift` contains `FileManager`, `resolvingSymlinksInPath`, `resourceValues`, `attributesOfItem`, `destinationOfSymbolicLink`, `Task.sleep`, `usleep`, `sleep(`, `Timer`, or `asyncAfter`.

   Add a text scan of `Watcher.swift` in the same script. For each `func presentedSubitem` method, fail unless the method contains `WatchPathGate`, and fail if any of `handleURLs`, `resolvingSymlinksInPath`, `fileExists`, `resourceValues`, or `writeLine` appears earlier in that method than the first `WatchPathGate`. In the `didMoveTo` method, fail if any `newURL.path` appears earlier than the first `WatchPathGate`.

6. In the same pull request, add one sentence to the watcher paragraph in `README.md`: a path that leaves the watch folder is not read and is not named in the log. Add one bullet under "Things agents get wrong" in `AGENTS.md`: do not stat, resolve, or log a file-presenter path that is outside the configured watch directory; a move out is only a leave. Do not change `docs/setup.md` or `docs/restore.md`. Do not add a hostname, a machine path, or a personal name. Prose about this repo says "this repo".

7. Leave `tests/macos-watcher.sh` unchanged. Do not add a case that stats a protected folder or moves a file into one. The move-out coverage is the Darwin-free test in step 4. Do not add a sleep, a `Timer`, or `asyncAfter` on the readiness path. Do not change FSEvents flags, latency, queue names, or how `NSFileCoordinator` is constructed. The create call keeps `kFSEventStreamCreateFlagFileEvents`, `kFSEventStreamCreateFlagUseCFTypes`, `kFSEventStreamCreateFlagNoDefer`, and latency `0`.

DoD: Run these on the Phase 0 commit. `bash tests/linux-unit.sh` exits 0 and prints `linux-unit: OK`, including every row in step 4, the `WatchPathGate.swift` forbidden-pattern scan, and the `presentedSubitem` text scan. `bash tests/setup-docs.sh` prints `setup-docs: all checks passed`. `bash tests/no-secrets.sh` prints `no-secrets: all checks passed`. The pull request's `macos` and `linux` checks are green. A cancelled check has not succeeded. `macos` is green only when `bash tests/macos-watcher.sh` printed `macos-watcher: build OK`, `macos-watcher: notify OK`, and `macos-watcher: unchanged OK`, and the smoke does not mention a protected-folder destination. `git diff` for `drop-box-watcher/Readiness.swift`, `docs/setup.md`, and `docs/restore.md` is empty. `handleURLs` has no `WatchPathGate` call. Do not add a product sleep to make the smoke pass.

### Procedure notes (Phase 0)

- The gate's `/private` strip copies `WatchScope.stripPrivatePrefix` and does not rewrite an empty strip result. Prefix testing then matches `WatchScope.isWithinWatchFolder`: an empty stripped spelling fails the `/` check, and `hasPrefix("/")` still treats every absolute candidate as inside.
- `.recheck` and `.leave(dropOldClaim:)` carry no path. The recheck branch uses the new URL the callback already holds. The leave branch never passes the new URL into `presentedSubitemDidDisappear(at:)`.
