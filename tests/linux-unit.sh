#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

for pattern in 'Task.sleep' 'usleep' 'sleep(' 'startDownloadingUbiquitousItem'; do
  if grep -q "$pattern" drop-box-watcher/Readiness.swift; then
    echo "linux-unit: forbidden pattern $pattern in Readiness.swift" >&2
    exit 1
  fi
done

for pattern in 'Task.sleep' 'usleep' 'sleep(' 'exit('; do
  for file in drop-box-watcher/ConfigReload.swift drop-box-watcher/ConfigWatch.swift; do
    if grep -q "$pattern" "$file"; then
      echo "linux-unit: forbidden pattern $pattern in $file" >&2
      exit 1
    fi
  done
done

for file in drop-box-watcher/Watcher.swift drop-box-watcher/WatchScope.swift; do
  if [[ -f "$file" ]]; then
    for pattern in 'Task.sleep' 'usleep' 'sleep(' 'Timer' 'asyncAfter'; do
      if grep -q "$pattern" "$file"; then
        echo "linux-unit: forbidden pattern $pattern in $file" >&2
        exit 1
      fi
    done
  fi
done

if [[ -f drop-box-watcher/WatchScope.swift ]]; then
  if grep -q 'startDownloadingUbiquitousItem' drop-box-watcher/WatchScope.swift; then
    echo "linux-unit: forbidden pattern startDownloadingUbiquitousItem in WatchScope.swift" >&2
    exit 1
  fi
fi

if [[ -f drop-box-watcher/WatchPathGate.swift ]]; then
  for pattern in FileManager resolvingSymlinksInPath resourceValues attributesOfItem destinationOfSymbolicLink \
    Task.sleep usleep 'sleep(' Timer asyncAfter; do
    if grep -q "$pattern" drop-box-watcher/WatchPathGate.swift; then
      echo "linux-unit: forbidden pattern $pattern in WatchPathGate.swift" >&2
      exit 1
    fi
  done
fi

if [[ -f drop-box-watcher/PresenterRegistration.swift ]]; then
  for pattern in CoreServices NSFileCoordinator FileManager Timer asyncAfter 'Task.sleep' usleep 'sleep('; do
    if grep -q "$pattern" drop-box-watcher/PresenterRegistration.swift; then
      echo "linux-unit: forbidden pattern $pattern in PresenterRegistration.swift" >&2
      exit 1
    fi
  done
fi

if [[ -f drop-box-watcher/Watcher.swift ]]; then
  python3 - <<'PY'
import sys

path = "drop-box-watcher/Watcher.swift"
text = open(path, encoding="utf-8").read()
if text.count("addFilePresenter") != 1:
    print("linux-unit: addFilePresenter must appear once", file=sys.stderr)
    sys.exit(1)
idx = text.find("addFilePresenter")
if "registerOnMainRunLoop" not in text[max(0, idx - 800):idx]:
    print("linux-unit: addFilePresenter must be in registerOnMainRunLoop", file=sys.stderr)
    sys.exit(1)
remove_count = text.count("removeFilePresenter")
if remove_count != 2:
    print(f"linux-unit: removeFilePresenter expected twice, got {remove_count}", file=sys.stderr)
    sys.exit(1)
for label in ("retarget", "deinit"):
    fn = text.find(f"func {label}")
    if fn < 0 and label == "deinit":
        fn = text.find("deinit {")
    if fn < 0:
        print(f"linux-unit: missing {label}", file=sys.stderr)
        sys.exit(1)
    snippet = text[fn:fn + 2500]
    if "removeFilePresenter" not in snippet:
        print(f"linux-unit: removeFilePresenter missing in {label}", file=sys.stderr)
        sys.exit(1)
reg_start = text.find("func registerOnMainRunLoop")
if reg_start < 0:
    print("linux-unit: missing registerOnMainRunLoop", file=sys.stderr)
    sys.exit(1)
reg_end = text.find("\n    private func ", reg_start + 1)
if reg_end < 0:
    reg_end = text.find("\n    func ", reg_start + 20)
body = text[reg_start:reg_end] if reg_end > reg_start else text[reg_start:]
if body.count("startupScan()") != 1:
    print("linux-unit: startupScan must appear once in registerOnMainRunLoop", file=sys.stderr)
    sys.exit(1)
add_idx = body.find("addFilePresenter")
scan_idx = body.find("startupScan()")
if add_idx >= 0 and scan_idx < add_idx:
    print("linux-unit: startupScan must follow add-or-skip", file=sys.stderr)
    sys.exit(1)
if add_idx >= 0:
    add_block_start = body.rfind("{", 0, add_idx)
    scan_block = body[add_block_start:scan_idx] if add_block_start >= 0 else ""
    if "startupScan()" in scan_block:
        print("linux-unit: startupScan must not sit inside addFilePresenter block", file=sys.stderr)
        sys.exit(1)
PY
fi

if [[ -f drop-box-watcher/Watcher.swift ]]; then
  python3 - <<'PY'
import sys

path = "drop-box-watcher/Watcher.swift"
text = open(path, encoding="utf-8").read()
forbidden = [
    "handleURLs",
    "resolvingSymlinksInPath",
    "fileExists",
    "resourceValues",
    "writeLine",
]
needle = "func presentedSubitem"
pos = 0
while True:
    idx = text.find(needle, pos)
    if idx < 0:
        break
    sig_start = idx
    i = idx + len("func ")
    while i < len(text) and text[i] != "(":
        i += 1
    if i >= len(text):
        break
    depth = 0
    while i < len(text):
        ch = text[i]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                i += 1
                break
        i += 1
    signature = text[sig_start:i]
    while i < len(text) and text[i].isspace():
        i += 1
    if i >= len(text) or text[i] != "{":
        pos = idx + len(needle)
        continue
    body_start = i + 1
    depth = 1
    i = body_start
    while i < len(text) and depth:
        ch = text[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
        i += 1
    body = text[body_start : i - 1]
    label = signature.replace("\n", " ").strip()
    gate_idx = body.find("WatchPathGate")
    if gate_idx < 0:
        print(f"linux-unit: {label} missing WatchPathGate", file=sys.stderr)
        sys.exit(1)
    for token in forbidden:
        tok_idx = body.find(token)
        if tok_idx >= 0 and tok_idx < gate_idx:
            print(
                f"linux-unit: {label} uses {token} before WatchPathGate",
                file=sys.stderr,
            )
            sys.exit(1)
    if "didMoveTo" in signature:
        move_idx = 0
        while True:
            path_idx = body.find("newURL.path", move_idx)
            if path_idx < 0:
                break
            if path_idx < gate_idx:
                print(
                    f"linux-unit: {label} uses newURL.path before WatchPathGate",
                    file=sys.stderr,
                )
                sys.exit(1)
            move_idx = path_idx + 1
    pos = idx + len(needle)
PY
fi

TMPDIR="${TMPDIR:-/tmp}"
BIN="$(mktemp "$TMPDIR/linux-unit-XXXXXX")"
trap 'rm -f "$BIN"' EXIT

swiftc -O \
  Sources/ToolConfig/TomlSubset.swift \
  Sources/backup-folder/Retention.swift \
  Sources/backup-folder/PathCheck.swift \
  Sources/backup-folder/FolderJob.swift \
  Sources/backup-folder/BackupConfig.swift \
  drop-box-watcher/Config.swift \
  drop-box-watcher/ConfigReload.swift \
  drop-box-watcher/PresenterRegistration.swift \
  drop-box-watcher/Readiness.swift \
  drop-box-watcher/WatchPathGate.swift \
  drop-box-watcher/WatchScope.swift \
  drop-box-watcher/Log.swift \
  drop-box-watcher/WebhookHTTP.swift \
  drop-box-watcher/WebhookNotifier.swift \
  tests/drop-box-watcher-tests.swift \
  -o "$BIN"

"$BIN"
echo "linux-unit: OK"
