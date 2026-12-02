# spec.md — Watcher move out

| | |
|---|---|
| Derived from | [intent.md](intent.md) (2026-12-01) |
| Status | Draft 1 |
| Stage | 2 · Design |

## 1. Summary

`presentedSubitem(at:didMoveTo:)` logs the destination path and passes that URL to `handleURLs`. `handleURLs` reaches `WatchScope.candidateRegularFiles`, which calls `FileManager.fileExists` and `resolvingSymlinksInPath` before it decides the path is out of scope. Apple's document for this callback says the new URL may or may not lie inside the presented directory. A destination in a protected folder can therefore be stated, resolved, or asked for resource values, and macOS can show a privacy prompt. The watcher only needs its configured watch directory.

This change rejects a path outside that directory by a standardized lexical comparison before any filesystem access and before any log line that would contain the path. A move whose destination is outside is only a leave of the old path, and only when that old path is itself inside. Adds, changes, and moves into or within the watch directory keep today's log line and recheck.

## 2. Goals and non-goals

**Goals**

- G1. Audit every `NSFilePresenter` callback the watcher implements, and every protocol method whose name contains `Subitem`. `presentedSubitem(at:didMoveTo:)` and the sibling subitem callbacks are in that audit.
- G2. Reject a path outside the configured watch directory by standardized lexical path comparison before any filesystem access.
- G3. Treat a move out only as leaving the watch directory. Do not read the external destination URL. Do not log a destination path outside the watch directory.
- G4. Keep adds, changes, and moves into or within the watch directory as they are.
- G5. Cover a move out to an external path with an automated test that does not create or read that path.

**Non-goals**

- Do not add a sleep, a debounce, or a latency above `0` on the readiness path.
- Do not change `readinessDecision`, the claim triple, `WebhookNotifier`, the ignore list, or nested candidate selection for a path that is already inside the watch directory.
- Do not change the FSEvents stream, its flags, or the `handleURLs` path those events already use. The lexical gate sits on the presenter callbacks, in front of that path.
- Do not follow a destination that is lexically outside to see whether a symlink points back in.
- Do not add a presenter method the audit finds unimplemented.
- Do not change the config schema, the example TOML, or the LaunchAgent template.
- Do not edit other `intent/` folders. Those folders stay the historical record.
- Do not install the binary, write a live config, load a LaunchAgent, or write under a home `Backups` directory.
- Do not add a release label or push a tag by hand. Do not change `scripts/release-version.sh` or `.github/workflows/release.yml`.
- This design pull request does not add `plan.md` and does not change Swift. The plan is a later pull request.

**Release phasing.** Behavior, the Darwin-free tests, and the two doc sentences are one build phase after the plan. Nothing in this change is cut to a later intent.

## 3. Principles

- P1. The configured watch directory is the only tree a presenter callback may read. Lexical rejection comes first.
- P2. A move out is a leave. The external destination is not an input to logging, candidate selection, readiness, or claim.
- P3. A path that is lexically inside keeps the current callback body.
- P4. The settled no-timer rule stays closed.
- P5. Docs and tests stay generic. Prose about this repo says "this repo".

## 4. Users and scenarios

- S1. **File moved out.** A file that was inside the watch directory is moved to a path outside it. The presenter calls `presentedSubitem(at:didMoveTo:)`. The watcher does not read the destination, does not log that path, and does not nudge. The old path's claim is dropped the same way a disappear drops it.
- S2. **Subfolder moved out.** A subfolder that was inside the watch directory is moved outside. The callback's URLs are that subfolder's old and new locations. The same leave applies. The destination is not read and is not logged.
- S3. **Move within.** A file or subfolder moves to another path inside the watch directory. The watcher logs the new path and rechecks the new URL only, as it does today.
- S4. **Move in.** A file or subfolder moves from outside into the watch directory. The watcher rechecks the new URL only. It does not read the old URL.
- S5. **Add or change inside.** `presentedSubitemDidAppear(at:)` and `presentedSubitemDidChange(at:)` for a path inside the watch directory keep today's log line and recheck.
- S6. **Outside URL on a sibling callback.** An appear, change, or disappear URL that is lexically outside is returned before any filesystem access and before a log line that would contain that path.

## 5. Functional requirements

FR1. **Lexical gate.** Add `drop-box-watcher/WatchPathGate.swift`, Foundation only. It has no `FileManager`, no `resolvingSymlinksInPath`, no `resourceValues`, no `attributesOfItem`, no `destinationOfSymbolicLink`, and no sleep. The macOS target compiles the `drop-box-watcher` directory, so the new file is in the binary without a package-list edit. `tests/linux-unit.sh` adds the file to its `swiftc` line.

The gate's standardized lexical path comparison is a pure function of path strings:

- A relative path is outside. Do not absolutize it through the filesystem.
- Drop a trailing slash. The path `/` stays `/`.
- Drop empty components and `.`.
- Apply `..` by popping one component, and do not climb above `/`.
- Strip one leading `/private` from the candidate and from each watch spelling, the same single-prefix strip `WatchScope` already uses, so `/tmp/...` and `/private/tmp/...` compare equal. The strip is string handling. It is not a stat and not symlink resolution.
- The watcher passes two watch spellings: the configured watch directory, and the watch directory path it already resolved when it started or retargeted that folder. The gate does not resolve either spelling again.
- A candidate is inside when, after those steps, it equals a spelling or has that spelling plus `/` as a prefix. A sibling whose name only shares a prefix is outside (`/data/watch` does not contain `/data/watch-extra/...`). When a spelling standardizes to `/`, every absolute candidate is inside.

`URL.path` may be read to obtain the string. That property is not filesystem access. The comparison result is known before `fileExists`, symlink resolution, resource values, directory listing, or `attributesOfItem`.

FR2. **Move effect.** `WatchPathGate.subitemMoveEffect` takes the old path, the new path, and the two watch spellings. It returns one of two values, and the outside destination is not one of the values:

- Destination lexically inside: recheck the destination. This is a move into or within the watch directory, including a destination spelled with the other watch spelling or with `.`, `..` that stays inside, or extra slashes.
- Destination lexically outside: leave. The value also says whether the old path is lexically inside. It does not carry the destination path.

FR3. **Move callback.** `presentedSubitem(at:didMoveTo:)` calls FR2 before it logs and before any filesystem access. The first use of the new URL is that call.

- Recheck: keep today's body for an inside destination. Log `presenter callback subitemDidMove path=` plus the new URL's path, then `handleURLs` of that new URL only. Do not read the old URL in this branch.
- Leave, old path inside: do not log the new URL and do not pass it to `handleURLs` or to any filesystem API. Drop the old path's claim by calling the same claim-drop `presentedSubitemDidDisappear(at:)` uses, on the old URL only, after the lexical check has already accepted that old URL. That drop may resolve the old URL, because the old URL is inside the watch directory. It must not receive the new URL.
- Leave, old path outside: return. Do not log either path. Do not touch the filesystem.

A file and a subfolder use the same rule. The callback does not stat the destination to tell them apart.

FR4. **Sibling subitem callbacks.** The audit in FR6 lists them. Each one the type implements runs FR1 on every URL argument before a log line, before `handleURLs`, and before any filesystem access.

- `presentedSubitemDidAppear(at:)` and `presentedSubitemDidChange(at:)`: a URL that is lexically inside keeps today's log line and `handleURLs` call. A URL that is lexically outside returns immediately. Today's inside log lines stay `presenter callback subitemDidAppear path=` and `presenter callback subitemDidChange path=` plus that URL's path.
- `presentedSubitemDidDisappear(at:)`: a URL that is lexically outside returns immediately. A URL that is lexically inside keeps today's claim-drop, including that drop's resolution of the inside URL.
- Any other subitem method the audit finds already implemented follows the same rule on each of its URL arguments. A method the type does not implement stays unimplemented. Do not add one in this change.

FR5. **Inside behavior preserved.** Once FR1 says a URL is inside, candidate selection, readiness, the claim triple, the webhook body, and the FSEvents path stay as they are. `WatchScope.candidateRegularFiles` remains the selector for those inside URLs. This change does not move the gate into `handleURLs`.

FR6. **Audit.** The build reads `NSFilePresenter` and `drop-box-watcher/Watcher.swift`. It covers `presentedSubitem(at:didMoveTo:)` and every sibling subitem callback: each method the watcher type implements, and each protocol method whose name contains `Subitem`. The build pull request names every such method and says one of two outcomes: the lexical gate runs before filesystem access, or the method is unimplemented and stays unimplemented. This draft already checked the four implementations in `Watcher.swift` (`presentedSubitemDidChange(at:)`, `presentedSubitemDidAppear(at:)`, `presentedSubitem(at:didMoveTo:)`, and `presentedSubitemDidDisappear(at:)`) and Apple's page for `presentedSubitem(at:didMoveTo:)`.

FR7. **Tests.** Darwin-free tests call FR1 and FR2 with path strings. They do not create the external destination, and they do not call `FileManager` on it. A missing path is not the signal: a path that is lexically inside and does not exist is still recheck, and a path that is lexically outside and does not exist is still leave.

Assert at least these rows. Watch spellings are `/data/watch` and `/data/watch` unless a row says otherwise.

- Old `/data/watch/a.md`, new `/other/place/a.md` → leave, drop the old claim.
- Old `/data/watch/sub/dir/file.md`, new `/other/place/dir` → leave, drop the old claim. This is the subfolder row.
- Old `/data/watch/a.md`, new `/data/watch/../other/a.md` → leave, drop the old claim.
- Old `/data/watch/a.md`, new `/data/watch-extra/a.md` → leave, drop the old claim.
- Old `/data/watch/a.md`, new `/data/watch/sub/b.md` → recheck.
- Old `/data/watch/a.md`, new `/data/watch/./sub//b.md` → recheck.
- Old `/other/a.md`, new `/data/watch/b.md` → recheck.
- Old `/outside/a.md`, new `/also/outside/b.md` → leave, do not drop the old claim.
- Configured spelling `/tmp/watch`, resolved spelling `/private/tmp/watch`, new `/private/tmp/watch/b.md` → recheck.
- Those same spellings, new `/private/var/elsewhere/b.md` → leave, drop the old claim when the old path is `/tmp/watch/a.md`.

`tests/linux-unit.sh` fails if `WatchPathGate.swift` contains `FileManager`, `resolvingSymlinksInPath`, `resourceValues`, `attributesOfItem`, `destinationOfSymbolicLink`, `Task.sleep`, `usleep`, `sleep(`, `Timer`, or `asyncAfter`. The same script's existing scans of `Readiness.swift`, `Watcher.swift`, and `WatchScope.swift` stay.

A text scan of `Watcher.swift` fails unless each `presentedSubitem` method contains `WatchPathGate` before any of `handleURLs`, `resolvingSymlinksInPath`, `fileExists`, `resourceValues`, and `writeLine` that appear in that method, and the move method's `newURL.path` appears only after `WatchPathGate`.

The macOS watcher smoke keeps its current cases. It does not gain a case that stats a protected folder or moves a file into one. The move-out coverage is the Darwin-free test above.

FR8. **Docs.** In the same build phase, add one sentence to the watcher paragraph in `README.md`: a path that leaves the watch folder is not read and is not named in the log. Add one bullet under "Things agents get wrong" in `AGENTS.md`: do not stat, resolve, or log a file-presenter path that is outside the configured watch directory; a move out is only a leave. Do not change `docs/setup.md` or `docs/restore.md`. Do not add a hostname, a machine path, or a personal name.

## 6. Acceptance criteria

AC1. `bash tests/linux-unit.sh` exits 0 and prints `linux-unit: OK`. The new tests cover every row in FR7. `WatchPathGate.swift` is on the `swiftc` line. The forbidden-pattern scan in FR7 fails the script when a listed token is present.

AC2. The text scan in FR7 passes for every `presentedSubitem` method in `Watcher.swift`.

AC3. On macOS, `bash tests/macos-watcher.sh` still prints `macos-watcher: build OK`, `macos-watcher: notify OK`, and `macos-watcher: unchanged OK`. The smoke does not mention a protected-folder destination.

AC4. `README.md` and `AGENTS.md` match FR8. `bash tests/setup-docs.sh` prints `setup-docs: all checks passed`. `bash tests/no-secrets.sh` prints `no-secrets: all checks passed`.

AC5. `Readiness.swift` is unchanged in behavior. Nested candidate selection for a path that FR1 says is inside is unchanged. The FSEvents creation flags stay file events, CF types, and no defer, with latency `0`.

## 7. Design decisions

**D1 — The destination is read today, before the scope check.** Checked in `drop-box-watcher/Watcher.swift` and `drop-box-watcher/WatchScope.swift` on 2026-12-01. `presentedSubitem(at:didMoveTo:)` logs `newURL.path` and calls `handleURLs([newURL])`. `candidateRegularFiles` calls `fileExists` on that URL, then `resolvingSymlinksInPath`, and only then `isWithinWatchFolder`. The other three implemented callbacks also run filesystem work on their URL: appear and change log and call `handleURLs`; disappear calls `resolvingSymlinksInPath` inside the claim-drop. What was rejected: resolving the destination first and ignoring it when the resolved path is outside. That resolution is the access this intent removes.

**D2 — Apple allows the new URL to be outside.** Fetched 2026-12-01 from Apple's documentation for `presentedSubitem(at:didMoveTo:)`. The new URL may or may not be located inside the presented directory. The old URL is described as the original URL inside the presented directory. The gate still classifies the old URL lexically, so a callback that does not match that description cannot stat an outside old URL. This draft did not run a watcher on a Mac and does not invent which other callbacks fire for a move out.

**D3 — Lexical standardization is string collapse, not `standardizedFileURL`.** The required comparison removes `.` and `..`, extra slashes, and a trailing slash, then applies the existing one-prefix `/private` strip. It does not resolve symlinks. The gate is its own file so the Linux scan can forbid filesystem APIs without forbidding them in `WatchScope.swift`, which still uses those APIs for paths that are already inside. What was rejected: calling `resolvingSymlinksInPath` or `fileExists` as the outside test. A path that does not exist can be either inside or outside, and FR7 asserts both, so existence is not a stand-in. What was also rejected: sharing `PathCheck.swift` from the snapshot target. The watcher target does not compile those sources.

**D4 — Two spellings, both already known.** The process stores a configured watch URL and a resolved watch URL at start and at retarget, before presenter callbacks run. Presenter URLs may use either spelling. FR1 compares the event string to both, after the same lexical steps, and does not stat the event to choose a spelling. A move into the watch directory therefore stays a recheck when the destination uses the other spelling. What was rejected: comparing only the configured string. That would treat a resolved-spelling move-in as a move out.

**D5 — Leave reuses the disappear claim-drop.** Claims are keyed by the resolved path the recheck stored. After FR1 accepts the old URL, the move-out calls the same drop disappear uses, so the key still matches. The drop is not given the new URL. When the old URL is outside, there is no drop and no log. What was rejected: a new lexical delete of every claim whose string has the old path as a prefix. Disappear drops one standardized path, and this change does not widen that.

**D6 — Inside callbacks stay on the current body.** Appear, change, and an inside move still log the URL path and call `handleURLs`. An inside disappear still only drops that path's claim. The gate is a prefix on those methods, not a new selector. `handleURLs` stays the FSEvents entry, so this change does not gate stream events. What was rejected: moving the gate into `handleURLs`, which would also change the stream path.

**D7 — The automated move-out test does not touch the external path.** The decision is pure. Creating the destination, or pointing a macOS smoke at a protected folder, would do the access the fix exists to avoid. The text scan ties the four presenter methods to the gate. The existing macOS smoke stays the in-folder regression check. What was rejected: a smoke that moves a file out and then stats the destination to assert it.

**D8 — Docs stay one sentence each.** `README.md` already says the tool watches one folder. FR8 adds the leave sentence and one agent bullet. `docs/setup.md` and `docs/restore.md` stay, so their bullet counts stay. What was rejected: a new setup section.

**D9 — Publish behavior is unchanged.** `.github/workflows/release.yml` runs job `publish` on every push to `main`. `scripts/release-version.sh` reads `(#N)` from the squash-merge subject and, with no `release:minor` or `release:major` label, prints the next patch tag. A merge of this design, and a later merge of the build, can each publish that patch for the binaries already built. This intent does not change that job. Agents do not push a tag by hand.

## 8. Open questions

None. The intent's audit question is closed by FR4 and FR6. The build pull request records the method list it read. It does not add a method this draft did not find implemented.
