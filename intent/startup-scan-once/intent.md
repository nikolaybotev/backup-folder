# intent.md — One startup scan on retarget

| | |
|---|---|
| Author | Maintainer |
| Captured | 2026-12-02 |
| Status | Draft |
| Stage | 1 · Plan |
| Feeds | [spec.md](spec.md). `plan.md` is a later pull request. |
| Builds on | [File presenter flag](../file-presenter-flag/intent.md) |

## Problem

A config reload scans the watch folder twice. `performRetarget` calls `startupScan()`, and `registerOnMainRunLoop` queues `startupScan()` again. The second call is the one [file presenter flag](../file-presenter-flag/spec.md) specified. The extra call, and a blocking `retargetAndWait`, were added so the macOS reload smoke would see a scan before that wait returned. `retarget` itself has no production caller. The Linux text scan anchors `removeFilePresenter` on `func retarget` with a fixed window, so it accepts the unused function, and it counts `startupScan()` only inside `registerOnMainRunLoop`, so the extra call is invisible. `PresenterRegistration.swift` does not end with a newline.

## Proposed outcome

Start and retarget each run `startupScan()` once, on the path the spec names. Config reload uses one retarget function, with the queue constraint written down. The Darwin-free text scan fails when a second `startupScan()` call appears, and it anchors `removeFilePresenter` on the function that production runs. `PresenterRegistration.swift` ends with a newline. The macOS reload smoke passes from that one scan.

## Affected users and systems

- **Users:** the person whose watcher reloads a config, and the routine that receives one nudge per ready file.
- **Systems:** this repo. The watcher binary, `tests/linux-unit.sh`, `tests/macos-watcher.sh`, and the watcher bullet in `AGENTS.md`. Not a live backup, not an installed binary, and not a LaunchAgent load.

## Constraints and principles

- `startupScan()` runs on initial start and on config reload, including when the presenter is not registered. It is not scheduled only because the presenter was registered.
- One call path. The spec names it. A second call does not stay.
- One retarget API. A blocking wait on `presentedItemOperationQueue` from that queue is a deadlock.
- `[behavior] file_presenter` stays default false when the key is omitted. No re-check timer and no product polling loop.
- The registration table, `WatchPathGate`, FSEvents flags, and the claim coordinator stay as the file-presenter flag left them.
- Docs stay generic. Prose about this repo says "this repo".
- This pull request is the design only. It has `intent.md` and `spec.md`. It has no `plan.md`. The plan is a later pull request. The build is one phase after that plan.

## Open questions (carried into spec.md)

1. Which single call path runs `startupScan()` on start and on retarget?
2. Which one function is the retarget API, and which queue must not call a blocking retarget?
3. How does the Linux text scan name the production function, and how does it fail when `startupScan()` is called from any other function in `Watcher.swift`?

## Original prompt (verbatim)

```
Stage 1 only of a new backup-folder change: write the intent and spec, open the spec pull request, and stop. Do not merge. Do not review your own PR. Do not start the plan or the build.

Repo: nikolaybotev/backup-folder (public). Say "this repo" in prose. Docs and code stay generic: no hostnames, account names, real local paths, phones, emails, or resource IDs.

Read before writing:
- /cursor/stores/bc-c9ff0ffd-b9bd-509f-8397-dfe181f02de7/personal-data.md
- /cursor/stores/bc-c9ff0ffd-b9bd-509f-8397-dfe181f02de7/review-and-merge.md
- /cursor/stores/bc-c9ff0ffd-b9bd-509f-8397-dfe181f02de7/preferences.md (pull-request and model rules)
- Existing chain: intent/file-presenter-flag/intent.md, spec.md, plan.md
- Current code the spec must match or correct: drop-box-watcher/Watcher.swift (performRetarget, registerOnMainRunLoop, retarget, retargetAndWait), drop-box-watcher/main.swift config-reload path, tests/linux-unit.sh presenter/startupScan scans, drop-box-watcher/PresenterRegistration.swift, tests/macos-watcher.sh reload assertions
- AGENTS.md in the repo for commands and conventions

Outcome: a new intent directory (do not rewrite intent/file-presenter-flag in place) with intent.md and spec.md only. Follow the solo AI-native SDLC shape already used in this repo (intent then spec; requirements the plan and build can implement). The spec decides the design; do not leave the call-path choice open.

The post-merge review of PR #59 (squash 4f00194c23d2e253bb587006a2a12b08a05af694, intent/file-presenter-flag) found three drifts. The spec must resolve all three:

1. Double startupScan on retarget. Watcher.swift calls startupScan() inside performRetarget and queues startupScan() again from registerOnMainRunLoop. That duplicates the scan on every config reload and contradicts intent/file-presenter-flag spec FR3, FR4, and FR8 and plan step 3. The extra call and retargetAndWait were added to stabilize tests/macos-watcher.sh. Pick one clean path and justify it: either startupScan runs once from registerOnMainRunLoop and the reload smoke harness is fixed so that is enough, or one other single call path that you specify explicitly. Do not leave both calls.

2. Blocking retargetAndWait is undocumented, and func retarget has zero production callers (main.swift uses retargetAndWait). Specify one retarget API. Document any queue or deadlock constraint, including never calling a blocking retarget from presentedItemOperationQueue.

3. Test-scan precision and hygiene, specified so the build can do them:
   - tests/linux-unit.sh anchors removeFilePresenter to find("func retarget") with a 2500-char window, which hits the unused retarget and prefix-matches retargetAndWait. Point the check at the actual production function.
   - The startupScan count only looks inside registerOnMainRunLoop, so the extra call in performRetarget slipped past. The check must fail if startupScan() is called anywhere else in Watcher.swift than the one path the spec chooses.
   - PresenterRegistration.swift is missing a trailing newline.

Out of scope: no settle timer, no polling, no change to the file_presenter default (off), no install, no LaunchAgents, no live home, no pins, no tags.

Git: branch from current main. Signed commits only. git commit and git merge sign via commit.gpgsign. Never use git commit-tree without -S, never --no-gpg-sign, never commit.gpgsign=false. To omit the managed Co-authored-by trailer and stay signed, use git -c core.hooksPath=/dev/null commit. Before push, git cat-file commit HEAD must contain gpgsig. Do not force-push. Do not rewrite published commits.

Open a pull request against main. If gh pr create returns 403, stop and report the branch name and SHA; do not retry with another credential. Do not merge. Required checks are macos and linux; you do not have to wait them out if the PR is open and the SHA is known, but report their state if they have started.

Reply with the PR URL, the full head commit SHA, the branch name, and a short summary of the call-path and retarget-API decisions. Nothing else needs to be installed.
```
