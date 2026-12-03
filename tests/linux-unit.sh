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
  python3 - <<'PY'
import sys

path = "drop-box-watcher/PresenterRegistration.swift"
data = open(path, "rb").read()
if not data or data[-1] != 0x0A:
    print("linux-unit: PresenterRegistration.swift must end with newline", file=sys.stderr)
    sys.exit(1)
PY
fi

if [[ -f drop-box-watcher/Watcher.swift ]]; then
  python3 - <<'PY'
import re
import sys


def strip_line_comments(src: str) -> str:
    """Remove // comments but keep string length so offsets match the source."""
    out: list[str] = []
    for line in src.splitlines(keepends=True):
        new_line: list[str] = []
        in_str = False
        esc = False
        i = 0
        while i < len(line):
            ch = line[i]
            if in_str:
                new_line.append(ch)
                if esc:
                    esc = False
                elif ch == "\\":
                    esc = True
                elif ch == '"':
                    in_str = False
            elif ch == '"':
                in_str = True
                new_line.append(ch)
            elif ch == "/" and i + 1 < len(line) and line[i + 1] == "/":
                while i < len(line) and line[i] not in "\n\r":
                    new_line.append(" ")
                    i += 1
                continue
            else:
                new_line.append(ch)
            i += 1
        out.append("".join(new_line))
    return "".join(out)


def matching_brace(text: str, open_idx: int) -> int:
    if open_idx < 0 or open_idx >= len(text) or text[open_idx] != "{":
        return -1
    depth = 0
    i = open_idx
    while i < len(text):
        ch = text[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def find_function_bodies(text: str) -> list[tuple[str, int, int, str]]:
    """Return (name, body_start, body_end, body) for each func or deinit."""
    results: list[tuple[str, int, int, str]] = []
    i = 0
    while i < len(text):
        deinit_at = text.find("deinit", i)
        func_at = text.find("func ", i)
        if func_at < 0 and deinit_at < 0:
            break
        if deinit_at >= 0 and (func_at < 0 or deinit_at < func_at):
            name = "deinit"
            sig_start = deinit_at
            j = deinit_at + len("deinit")
            while j < len(text) and text[j].isspace():
                j += 1
            if j >= len(text) or text[j] != "{":
                i = deinit_at + 6
                continue
            body_start = j + 1
        else:
            sig_start = func_at
            j = func_at + len("func ")
            name_start = j
            while j < len(text) and (text[j].isalnum() or text[j] == "_"):
                j += 1
            name = text[name_start:j]
            depth = 0
            while j < len(text):
                ch = text[j]
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
                    if depth == 0:
                        j += 1
                        break
                j += 1
            while j < len(text) and text[j].isspace():
                j += 1
            if j >= len(text) or text[j] != "{":
                i = func_at + 5
                continue
            body_start = j + 1
        depth = 1
        k = body_start
        while k < len(text) and depth:
            ch = text[k]
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
            k += 1
        body_end = k - 1
        body = text[body_start:body_end]
        results.append((name, body_start, body_end, body))
        i = k
    return results


def enclosing_function(offset: int, bodies: list[tuple[str, int, int, str]]) -> str | None:
    for name, start, end, _ in bodies:
        if start <= offset < end:
            return name
    return None


path = "drop-box-watcher/Watcher.swift"
text = open(path, encoding="utf-8").read()
scrubbed = strip_line_comments(text)
bodies = find_function_bodies(scrubbed)
by_name = {name: body for name, _, _, body in bodies}

for forbidden in ("retargetAndWait", "waitUntilFinished"):
    if forbidden in text:
        print(f"linux-unit: {forbidden} must not appear in Watcher.swift", file=sys.stderr)
        sys.exit(1)

add_count = text.count("addFilePresenter")
if add_count != 1:
    print(f"linux-unit: addFilePresenter expected once, got {add_count}", file=sys.stderr)
    sys.exit(1)
reg_body = by_name.get("registerOnMainRunLoop")
if reg_body is None or "addFilePresenter" not in reg_body:
    print("linux-unit: addFilePresenter must be in registerOnMainRunLoop", file=sys.stderr)
    sys.exit(1)

remove_count = text.count("removeFilePresenter")
if remove_count != 2:
    print(f"linux-unit: removeFilePresenter expected twice, got {remove_count}", file=sys.stderr)
    sys.exit(1)
for required in ("performRetarget", "deinit"):
    body = by_name.get(required)
    if body is None:
        print(f"linux-unit: missing {required}", file=sys.stderr)
        sys.exit(1)
    if "removeFilePresenter" not in body:
        print(f"linux-unit: removeFilePresenter missing in {required}", file=sys.stderr)
        sys.exit(1)
for name, _, _, body in bodies:
    if name in ("performRetarget", "deinit"):
        continue
    if "removeFilePresenter" in body:
        print(f"linux-unit: removeFilePresenter must not appear in {name}", file=sys.stderr)
        sys.exit(1)

def is_startup_scan_declaration(scrubbed: str, idx: int) -> bool:
    before = scrubbed[max(0, idx - 48) : idx]
    return re.search(
        r"\b(?:private\s+|fileprivate\s+|internal\s+|public\s+|open\s+)?func\s+$",
        before,
    ) is not None


invocation_idx: list[int] = []
idx = 0
while idx < len(scrubbed):
    hit = scrubbed.find("startupScan()", idx)
    if hit < 0:
        break
    if not is_startup_scan_declaration(scrubbed, hit):
        invocation_idx.append(hit)
    idx = hit + 1

if len(invocation_idx) != 1:
    print(f"linux-unit: expected one startupScan() invocation, got {len(invocation_idx)}", file=sys.stderr)
    sys.exit(1)

owner = enclosing_function(invocation_idx[0], bodies)
if owner != "registerOnMainRunLoop":
    print(
        f"linux-unit: startupScan() must only be invoked from registerOnMainRunLoop, found in {owner}",
        file=sys.stderr,
    )
    sys.exit(1)
for name, _, _, body in bodies:
    if name == "registerOnMainRunLoop" or name == "startupScan":
        continue
    if "startupScan()" in body:
        print(f"linux-unit: startupScan() must not appear in {name}", file=sys.stderr)
        sys.exit(1)

reg_body = by_name["registerOnMainRunLoop"]
add_idx = reg_body.find("addFilePresenter")
scan_idx = reg_body.find("startupScan()")
if scan_idx < 0:
    print("linux-unit: startupScan() missing in registerOnMainRunLoop", file=sys.stderr)
    sys.exit(1)
if add_idx >= 0 and scan_idx < add_idx:
    print("linux-unit: startupScan must follow add-or-skip", file=sys.stderr)
    sys.exit(1)
if add_idx >= 0:
    add_block_start = reg_body.rfind("{", 0, add_idx)
    if add_block_start >= 0:
        add_block_end = matching_brace(reg_body, add_block_start)
        if add_block_end < 0 or scan_idx <= add_block_end:
            print("linux-unit: startupScan must not sit inside addFilePresenter block", file=sys.stderr)
            sys.exit(1)
PY
fi

if [[ -f drop-box-watcher/main.swift ]]; then
  python3 - <<'PY'
import sys

path = "drop-box-watcher/main.swift"
text = open(path, encoding="utf-8").read()
for forbidden in ("retargetAndWait", "waitUntilFinished"):
    if forbidden in text:
        print(f"linux-unit: {forbidden} must not appear in main.swift", file=sys.stderr)
        sys.exit(1)
fn = text.find("func applyReloadedConfig")
if fn < 0:
    print("linux-unit: missing applyReloadedConfig", file=sys.stderr)
    sys.exit(1)
brace = text.find("{", fn)
depth = 1
i = brace + 1
while i < len(text) and depth:
    if text[i] == "{":
        depth += 1
    elif text[i] == "}":
        depth -= 1
    i += 1
body = text[brace + 1 : i - 1]
if "retarget(" not in body:
    print("linux-unit: applyReloadedConfig must call retarget(", file=sys.stderr)
    sys.exit(1)
if "retargetAndWait" in body:
    print("linux-unit: applyReloadedConfig must not call retargetAndWait", file=sys.stderr)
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
