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

if [[ -f drop-box-watcher/Watcher.swift ]]; then
  python3 - <<'PY'
import re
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
pattern = re.compile(
    r"func\s+(presentedSubitem[^(]*)\([^)]*\)\s*\{",
    re.MULTILINE,
)
for match in pattern.finditer(text):
    name = match.group(1)
    start = match.end()
    depth = 1
    i = start
    while i < len(text) and depth:
        ch = text[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
        i += 1
    body = text[start : i - 1]
    gate_idx = body.find("WatchPathGate")
    if gate_idx < 0:
        print(f"linux-unit: {name} missing WatchPathGate", file=sys.stderr)
        sys.exit(1)
    for token in forbidden:
        idx = body.find(token)
        if idx >= 0 and idx < gate_idx:
            print(
                f"linux-unit: {name} uses {token} before WatchPathGate",
                file=sys.stderr,
            )
            sys.exit(1)
    if "didMoveTo" in name:
        move_idx = 0
        while True:
            idx = body.find("newURL.path", move_idx)
            if idx < 0:
                break
            if idx < gate_idx:
                print(
                    f"linux-unit: {name} uses newURL.path before WatchPathGate",
                    file=sys.stderr,
                )
                sys.exit(1)
            move_idx = idx + 1
PY
fi

TMPDIR="${TMPDIR:-/tmp}"
BIN="$(mktemp "$TMPDIR/linux-unit-XXXXXX")"
trap 'rm -f "$BIN"' EXIT

swiftc -O \
  Sources/ToolConfig/TomlSubset.swift \
  drop-box-watcher/Config.swift \
  drop-box-watcher/ConfigReload.swift \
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
