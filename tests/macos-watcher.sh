#!/usr/bin/env bash
# AC6 — macOS watcher smoke (harness may poll; product readiness path does not sleep).
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "macos-watcher: requires macOS" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ -f "$ROOT/drop-box-watcher" && -x "$ROOT/drop-box-watcher" ]]; then
  BIN="$ROOT/drop-box-watcher"
elif [[ -x "$ROOT/drop-box-watcher/drop-box-watcher" ]]; then
  BIN="$ROOT/drop-box-watcher/drop-box-watcher"
else
  echo "Missing drop-box-watcher binary; run bash scripts/build.sh" >&2
  exit 1
fi

TMPROOT="$(mktemp -d "${TMPDIR:-/tmp}/macos-watcher-XXXXXX")"
REAL_WATCH="$TMPROOT/watch-real"
LINK_WATCH="/tmp/macos-watcher-watch-$$"
LOG="$TMPROOT/watcher.log"
POSTS="$TMPROOT/posts.jsonl"
WATCHER_STDERR="$TMPROOT/watcher.stderr"
WATCHER_STDOUT="$TMPROOT/watcher.stdout"
CONFIG="$TMPROOT/config.toml"
LOOSE="$TMPROOT/loose.toml"
HTTP_PY="$TMPROOT/http_server.py"
CONFIG_LOG_PY="$TMPROOT/config_log_path.py"
LOG_CONTAINS_PY="$TMPROOT/log_file_contains.py"
PRINT_LOG_HEAD_PY="$TMPROOT/print_log_head.py"
POLL_FOR_FILES_PY="$TMPROOT/poll_for_files.py"
HTTP_PID=""
WATCHER_PID=""

cleanup() {
  if [[ -n "${HTTP_PID:-}" ]]; then kill "$HTTP_PID" 2>/dev/null || true; fi
  if [[ -n "${WATCHER_PID:-}" ]]; then kill "$WATCHER_PID" 2>/dev/null || true; fi
  rm -f "$LINK_WATCH"
  rm -rf "$TMPROOT"
}
trap cleanup EXIT

echo "macos-watcher: build OK"

set +e
"$BIN" >/dev/null 2>&1
rc=$?
set -e
if [[ "$rc" -ne 2 ]]; then
  echo "macos-watcher: expected exit 2 with no arguments, got $rc" >&2
  exit 1
fi

mkdir -p "$REAL_WATCH"
ln -sf "$REAL_WATCH" "$LINK_WATCH"

cat >"$LOOSE.toml" <<EOF
watch_folder = "$LINK_WATCH"
[webhook]
url = "http://127.0.0.1:9/"
key = "k"
[behavior]
ignore = [".DS_Store"]
[log]
path = "$LOG"
EOF
chmod 0644 "$LOOSE.toml"
set +e
"$BIN" "$LOOSE.toml" >/dev/null 2>&1
rc=$?
set -e
if [[ "$rc" -ne 2 ]]; then
  echo "macos-watcher: expected exit 2 for loose config permissions, got $rc" >&2
  exit 1
fi

PORT="$(python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
)"

TEST_KEY="macos-watcher-test-key"

cat >"$HTTP_PY" <<'PY'
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

port = int(sys.argv[1])
out_path = sys.argv[2]

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length)
        auth = self.headers.get("Authorization", "")
        record = {"authorization": auth, "body": body.decode("utf-8", errors="replace")}
        with open(out_path, "a", encoding="utf-8") as f:
            f.write(json.dumps(record) + "\n")
        self.send_response(200)
        self.end_headers()

HTTPServer(("127.0.0.1", port), Handler).serve_forever()
PY

cat >"$CONFIG_LOG_PY" <<'PY'
import re, sys
text = open(sys.argv[1]).read()
m = re.search(r'^\s*path\s*=\s*"((?:\\.|[^"\\])*)"', text, re.M)
if not m:
    sys.exit(1)
s = m.group(1).replace("\\\\", "\\").replace('\\"', '"')
print(s, end="")
PY

cat >"$LOG_CONTAINS_PY" <<'PY'
import os, sys
path, needle = sys.argv[1], sys.argv[2]
if not os.path.isfile(path) or os.path.getsize(path) == 0:
    sys.exit(1)
with open(path, encoding="utf-8", errors="replace") as f:
    if needle not in f.read():
        sys.exit(1)
PY

cat >"$PRINT_LOG_HEAD_PY" <<'PY'
import sys
path = sys.argv[1]
with open(path, encoding="utf-8", errors="replace") as f:
    for i, line in enumerate(f):
        if i >= 5:
            break
        print(line.rstrip("\n"))
PY

cat >"$POLL_FOR_FILES_PY" <<'PY'
import json, sys
path, want_s, key, skip_s = sys.argv[1:5]
want = json.loads(want_s)
skip = int(skip_s)
try:
    lines = open(path).read().splitlines()
except FileNotFoundError:
    sys.exit(1)
for line in lines[skip:]:
    if not line.strip():
        continue
    rec = json.loads(line)
    if rec.get("authorization") != f"Bearer {key}":
        continue
    body = json.loads(rec["body"])
    if set(body.get("files", [])) == set(want):
        sys.exit(0)
sys.exit(1)
PY

python3 -u "$HTTP_PY" "$PORT" "$POSTS" &
HTTP_PID=$!

cat >"$CONFIG" <<EOF
watch_folder = "$LINK_WATCH"
[webhook]
url = "http://127.0.0.1:${PORT}/"
key = "${TEST_KEY}"
[behavior]
ignore = [".DS_Store", ".*", "*.icloud", "*.download", "*.crdownload", "*.part"]
[log]
path = "$LOG"
EOF
chmod 0600 "$CONFIG"

config_log_path() {
  python3 "$CONFIG_LOG_PY" "$CONFIG"
}

log_file_contains() {
  local log_path="$1"
  local needle="$2"
  python3 "$LOG_CONTAINS_PY" "$log_path" "$needle"
}

print_log_head() {
  local log_path="$1"
  python3 "$PRINT_LOG_HEAD_PY" "$log_path"
}

wait_for_log_line() {
  local needle="$1"
  local log_path="$2"
  local timeout_secs="${3:-5}"
  local start end now
  start=$(date +%s)
  end=$((start + timeout_secs))
  while :; do
    now=$(date +%s)
    if (( now >= end )); then
      return 1
    fi
    if log_file_contains "$log_path" "$needle"; then
      echo "macos-watcher: log path=${log_path}" >&2
      echo "macos-watcher: log head after '${needle}':" >&2
      print_log_head "$log_path" >&2
      return 0
    fi
    if ! kill -0 "$WATCHER_PID" 2>/dev/null; then
      return 1
    fi
    sleep 0.1
  done
}

print_watcher_diagnostics() {
  local rc=unknown
  local config_log=""
  if ! kill -0 "$WATCHER_PID" 2>/dev/null; then
    set +e
    wait "$WATCHER_PID" 2>/dev/null
    rc=$?
    set -e
  fi
  config_log="$(config_log_path 2>/dev/null || true)"
  echo "macos-watcher: watcher exit code: ${rc}" >&2
  echo "macos-watcher: harness log path=${LOG}" >&2
  echo "macos-watcher: config [log].path=${config_log}" >&2
  if [[ -f "$LOG" ]]; then
    echo "macos-watcher: log byte size=$(wc -c < "$LOG" | tr -d ' ')" >&2
  fi
  echo "macos-watcher: stdout:" >&2
  cat "$WATCHER_STDOUT" 2>/dev/null >&2 || true
  echo "macos-watcher: stderr:" >&2
  cat "$WATCHER_STDERR" 2>/dev/null >&2 || true
  echo "macos-watcher: log:" >&2
  cat "$LOG" 2>/dev/null >&2 || true
}

CONFIG_LOG="$(config_log_path)"
if [[ -z "$CONFIG_LOG" ]]; then
  echo "macos-watcher: config missing [log].path" >&2
  exit 1
fi
if [[ "$CONFIG_LOG" != "$LOG" ]]; then
  echo "macos-watcher: log path mismatch harness=${LOG} config=${CONFIG_LOG}" >&2
  exit 1
fi
echo "macos-watcher: operational log path=${LOG}" >&2

printf 'scan' >"$LINK_WATCH/bootstrap-scan.txt"

"$BIN" "$CONFIG" >"$WATCHER_STDOUT" 2>"$WATCHER_STDERR" &
WATCHER_PID=$!

poll_for_files() {
  local want_json="$1"
  local skip_lines="${2:-0}"
  local deadline=$((SECONDS + 10))
  while (( SECONDS < deadline )); do
    if python3 "$POLL_FOR_FILES_PY" "$POSTS" "$want_json" "$TEST_KEY" "$skip_lines"; then
      return 0
    fi
    sleep 0.2
  done
  return 1
}

for _ in $(seq 1 50); do
  if kill -0 "$WATCHER_PID" 2>/dev/null; then
    break
  fi
  sleep 0.1
done

if ! kill -0 "$WATCHER_PID" 2>/dev/null; then
  echo "macos-watcher: watcher process exited before smoke" >&2
  print_watcher_diagnostics
  exit 1
fi

if ! wait_for_log_line "operational_log path=${LOG}" "$LOG"; then
  echo "macos-watcher: process never wrote operational_log path line" >&2
  print_watcher_diagnostics
  exit 1
fi

if ! wait_for_log_line "started watch_folder=" "$LOG"; then
  echo "macos-watcher: watcher never logged startup (check log path or start())" >&2
  print_watcher_diagnostics
  if ! kill -0 "$WATCHER_PID" 2>/dev/null; then
    echo "macos-watcher: watcher exited during startup wait" >&2
  fi
  exit 1
fi

if ! wait_for_log_line "fsevents stream started" "$LOG"; then
  echo "macos-watcher: watcher never started fsevents stream" >&2
  print_watcher_diagnostics
  exit 1
fi

if python3 - "$LOG" <<'PY'
import sys
text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
for needle in ("registering file presenter", "registered file presenter", "removed file presenter"):
    if needle in text:
        sys.exit(1)
PY
then
  :
else
  echo "macos-watcher: default start must not log presenter registration" >&2
  print_watcher_diagnostics
  exit 1
fi

if ! poll_for_files '["bootstrap-scan.txt"]'; then
  echo "macos-watcher: timed out waiting for startup-scan nudge for bootstrap-scan.txt" >&2
  cat "$POSTS" 2>/dev/null >&2 || true
  print_watcher_diagnostics
  exit 1
fi

NOTE_CONTENT="hello-note"
printf '%s' "$NOTE_CONTENT" >"$LINK_WATCH/note.txt"

if ! poll_for_files '["note.txt"]'; then
  echo "macos-watcher: timed out waiting for first nudge for note.txt" >&2
  echo "macos-watcher: posts captured:" >&2
  cat "$POSTS" 2>/dev/null >&2 || true
  print_watcher_diagnostics
  exit 1
fi

actual="$(cat "$LINK_WATCH/note.txt")"
if [[ "$actual" != "$NOTE_CONTENT" ]]; then
  echo "macos-watcher: note.txt bytes changed" >&2
  exit 1
fi
echo "macos-watcher: unchanged OK"

posts_before_ds="$(wc -l < "$POSTS" | tr -d ' ')"
printf 'ds' >"$LINK_WATCH/.DS_Store"
sleep 1
if python3 - "$POSTS" "$posts_before_ds" <<'PY'
import json, sys
path = sys.argv[1]
before = int(sys.argv[2])
lines = open(path).read().splitlines()
for line in lines[before:]:
    rec = json.loads(line)
    body = json.loads(rec["body"])
    if ".DS_Store" in body.get("files", []):
        print("macos-watcher: .DS_Store must not appear in webhook files", file=sys.stderr)
        sys.exit(1)
sys.exit(0)
PY
then
  :
else
  exit 1
fi

printf ' more' >>"$LINK_WATCH/note.txt"
posts_before_grow="$(wc -l < "$POSTS" | tr -d ' ')"
if ! poll_for_files '["note.txt"]' "$posts_before_grow"; then
  echo "macos-watcher: timed out waiting for second nudge after grow" >&2
  cat "$POSTS" 2>/dev/null >&2 || true
  exit 1
fi

post_count="$(wc -l < "$POSTS" | tr -d ' ')"
if [[ "$post_count" -lt 2 ]]; then
  echo "macos-watcher: expected at least two POSTs, got $post_count" >&2
  exit 1
fi

echo "macos-watcher: notify OK"

count_webhook_enqueues() {
  python3 - "$LOG" <<'PY'
import sys
path = sys.argv[1]
try:
    text = open(path, encoding="utf-8", errors="replace").read()
except FileNotFoundError:
    print(0)
    raise SystemExit
print(text.count("webhook enqueue files="))
PY
}

assert_post_files_set() {
  local skip_lines="$1"
  local want_json="$2"
  python3 - "$POSTS" "$skip_lines" "$want_json" "$TEST_KEY" <<'PY'
import json, sys
path, skip_s, want_s, key = sys.argv[1:5]
skip = int(skip_s)
want = set(json.loads(want_s))
lines = open(path).read().splitlines()
seen = []
for line in lines[skip:]:
    if not line.strip():
        continue
    rec = json.loads(line)
    if rec.get("authorization") != f"Bearer {key}":
        continue
    body = json.loads(rec["body"])
    seen.append(set(body.get("files", [])))
if want not in seen:
    sys.exit(1)
PY
}

posts_before_nested="$(wc -l < "$POSTS" | tr -d ' ')"
enqueues_before_nested="$(count_webhook_enqueues)"

STAGED="$TMPROOT/staged-drop"
mkdir -p "$STAGED/nested"
printf 'a' >"$STAGED/a.md"
printf 'b' >"$STAGED/b.md"
printf 'c' >"$STAGED/nested/c.md"
printf 'ds' >"$STAGED/.DS_Store"
mv "$STAGED" "$LINK_WATCH/dropped-tree"

if ! poll_for_files '["a.md","b.md","c.md"]' "$posts_before_nested"; then
  echo "macos-watcher: timed out waiting for nested folder drop nudge" >&2
  cat "$POSTS" 2>/dev/null >&2 || true
  print_watcher_diagnostics
  exit 1
fi

new_posts=$(( $(wc -l < "$POSTS" | tr -d ' ') - posts_before_nested ))
if [[ "$new_posts" -ne 1 ]]; then
  echo "macos-watcher: expected exactly one new POST for folder drop, got $new_posts" >&2
  exit 1
fi

assert_post_files_set "$posts_before_nested" '["a.md","b.md","c.md"]'

enqueue_after_drop="$(count_webhook_enqueues)"
new_enqueues=$(( enqueue_after_drop - enqueues_before_nested ))
if [[ "$new_enqueues" -ne 1 ]]; then
  echo "macos-watcher: expected one new webhook enqueue for folder drop, got $new_enqueues" >&2
  exit 1
fi

python3 - "$LOG" "$enqueues_before_nested" <<'PY'
import sys
path = sys.argv[1]
before = int(sys.argv[2])
lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
new_lines = [ln for ln in lines if "webhook enqueue files=" in ln][before:]
if len(new_lines) != 1:
    sys.exit(1)
line = new_lines[0]
for name in ("a.md", "b.md", "c.md"):
    if name not in line:
        sys.exit(1)
for bad in (".DS_Store", "dropped-tree"):
    if bad in line:
        sys.exit(1)
PY

sleep 1
if [[ "$(wc -l < "$POSTS" | tr -d ' ')" -ne $((posts_before_nested + 1)) ]]; then
  echo "macos-watcher: POST count grew after quiet period following folder drop" >&2
  exit 1
fi
if [[ "$(count_webhook_enqueues)" -ne "$enqueue_after_drop" ]]; then
  echo "macos-watcher: enqueue count grew after quiet period following folder drop" >&2
  exit 1
fi

posts_before_delete="$posts_before_nested"
enqueue_before_delete="$enqueue_after_drop"
rm -f "$LINK_WATCH/dropped-tree/a.md" "$LINK_WATCH/dropped-tree/b.md" "$LINK_WATCH/dropped-tree/nested/c.md"
rmdir "$LINK_WATCH/dropped-tree/nested" "$LINK_WATCH/dropped-tree" 2>/dev/null || true

sleep 1
if [[ "$(wc -l < "$POSTS" | tr -d ' ')" -ne $((posts_before_delete + 1)) ]]; then
  echo "macos-watcher: POST count changed after emptied-folder delete" >&2
  exit 1
fi
if [[ "$(count_webhook_enqueues)" -ne "$enqueue_before_delete" ]]; then
  echo "macos-watcher: enqueue count changed after emptied-folder delete" >&2
  exit 1
fi

posts_before_deep="$(wc -l < "$POSTS" | tr -d ' ')"
mkdir -p "$LINK_WATCH/level/inner"
printf 'only' >"$LINK_WATCH/level/inner/only.md"
if ! poll_for_files '["only.md"]' "$posts_before_deep"; then
  echo "macos-watcher: timed out waiting for nested create only.md" >&2
  cat "$POSTS" 2>/dev/null >&2 || true
  print_watcher_diagnostics
  exit 1
fi
deep_new=$(( $(wc -l < "$POSTS" | tr -d ' ') - posts_before_deep ))
if [[ "$deep_new" -ne 1 ]]; then
  echo "macos-watcher: expected one POST for level/inner/only.md, got $deep_new" >&2
  exit 1
fi

log_byte_count() {
  wc -c < "$1" | tr -d ' '
}

assert_watcher_alive() {
  if ! kill -0 "$WATCHER_PID" 2>/dev/null; then
    echo "macos-watcher: watcher exited during config reload" >&2
    print_watcher_diagnostics
    exit 1
  fi
}

wait_for_new_log_line() {
  local needle="$1"
  local log_path="$2"
  local start_size="$3"
  local timeout_secs="${4:-10}"
  local deadline=$((SECONDS + timeout_secs))
  while (( SECONDS < deadline )); do
    if ! kill -0 "$WATCHER_PID" 2>/dev/null; then
      return 1
    fi
    if python3 - "$log_path" "$needle" "$start_size" <<'PY'
import sys
path, needle, start = sys.argv[1:]
data = open(path, "rb").read()
sys.exit(0 if needle.encode() in data[int(start):] else 1)
PY
    then
      return 0
    fi
    sleep 0.1
  done
  return 1
}

assert_one_second_txt_enqueue_in_reload_tail() {
  if ! python3 - "$LOG" "$reload_size" <<'PY'
import sys
text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
tail = text[int(sys.argv[2]):]
needle = "webhook enqueue files=second.txt"
if tail.count(needle) != 1:
    sys.exit(1)
PY
  then
    echo "macos-watcher: reload log must contain one enqueue for second.txt" >&2
    print_watcher_diagnostics
    exit 1
  fi
}

write_watcher_config() {
  local watch_folder="$1"
  local mode="$2"
  local file_presenter="${3:-}"
  {
    cat <<EOF
watch_folder = "${watch_folder}"
[webhook]
url = "http://127.0.0.1:${PORT}/"
key = "${TEST_KEY}"
[behavior]
EOF
    if [[ -n "$file_presenter" ]]; then
      echo "file_presenter = ${file_presenter}"
    fi
    cat <<EOF
ignore = [".DS_Store", ".*", "*.icloud", "*.download", "*.crdownload", "*.part"]
[log]
path = "${LOG}"
EOF
  } >"$CONFIG"
  chmod "$mode" "$CONFIG"
}

reload_size="$(log_byte_count "$LOG")"
cat >"$CONFIG" <<'EOF'
not valid watcher config
EOF
chmod 0600 "$CONFIG"
if ! wait_for_new_log_line "config reload rejected" "$LOG" "$reload_size" 10; then
  echo "macos-watcher: invalid config did not log config reload rejected" >&2
  print_watcher_diagnostics
  exit 1
fi
assert_watcher_alive
posts_before_reload="$(wc -l < "$POSTS" | tr -d ' ')"
printf 'still-watching' >"$LINK_WATCH/reload-note.txt"
if ! poll_for_files '["reload-note.txt"]' "$posts_before_reload"; then
  echo "macos-watcher: old folder did not notify after invalid config" >&2
  cat "$POSTS" 2>/dev/null >&2 || true
  print_watcher_diagnostics
  exit 1
fi

reload_size="$(log_byte_count "$LOG")"
chmod 0644 "$CONFIG"
if ! wait_for_new_log_line "config reload rejected" "$LOG" "$reload_size" 10; then
  echo "macos-watcher: mode 0644 did not log config reload rejected" >&2
  print_watcher_diagnostics
  exit 1
fi
assert_watcher_alive
posts_before_mode="$(wc -l < "$POSTS" | tr -d ' ')"
printf 'still-watching' >"$LINK_WATCH/reload-mode.txt"
if ! poll_for_files '["reload-mode.txt"]' "$posts_before_mode"; then
  echo "macos-watcher: old folder did not notify after mode 0644" >&2
  cat "$POSTS" 2>/dev/null >&2 || true
  print_watcher_diagnostics
  exit 1
fi

WATCH_TWO="$TMPROOT/watch-two"
mkdir -p "$WATCH_TWO"
printf 'second-folder' >"$WATCH_TWO/second.txt"
# Match watchFolderURL.path from resolvingSymlinksInPath().standardizedFileURL (not realpath:
# TMPDIR often yields T//… while the process logs T/… with one slash).
WATCH_TWO_LOG="$(python3 - "$WATCH_TWO" <<'PY'
import os, sys
print(os.path.normpath(os.path.abspath(sys.argv[1])))
PY
)"
reload_size="$(log_byte_count "$LOG")"
posts_before_two="$(wc -l < "$POSTS" | tr -d ' ')"
write_watcher_config "$WATCH_TWO" 600
if ! wait_for_new_log_line "config reloaded" "$LOG" "$reload_size" 10; then
  echo "macos-watcher: valid second folder did not log config reloaded" >&2
  print_watcher_diagnostics
  exit 1
fi
if ! wait_for_new_log_line "started watch_folder=${WATCH_TWO_LOG}" "$LOG" "$reload_size" 10; then
  echo "macos-watcher: reload did not retarget to the second folder" >&2
  print_watcher_diagnostics
  exit 1
fi
if ! wait_for_new_log_line "fsevents stream started" "$LOG" "$reload_size" 10; then
  echo "macos-watcher: reload did not start the second folder" >&2
  print_watcher_diagnostics
  exit 1
fi
if ! wait_for_new_log_line "webhook enqueue files=second.txt" "$LOG" "$reload_size" 15; then
  echo "macos-watcher: second folder startup scan did not enqueue second.txt" >&2
  print_watcher_diagnostics
  exit 1
fi
assert_watcher_alive
if ! poll_for_files '["second.txt"]' "$posts_before_two"; then
  echo "macos-watcher: second folder did not notify for pre-reload file" >&2
  cat "$POSTS" 2>/dev/null >&2 || true
  print_watcher_diagnostics
  exit 1
fi
assert_one_second_txt_enqueue_in_reload_tail
posts_before_after_reload="$(wc -l < "$POSTS" | tr -d ' ')"
printf 'after-stream' >"$WATCH_TWO/after-reload.txt"
if ! poll_for_files '["after-reload.txt"]' "$posts_before_after_reload"; then
  echo "macos-watcher: second folder did not notify after stream start" >&2
  cat "$POSTS" 2>/dev/null >&2 || true
  print_watcher_diagnostics
  exit 1
fi
assert_one_second_txt_enqueue_in_reload_tail
if python3 - "$LOG" "$reload_size" <<'PY'
import sys
text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
start = int(sys.argv[2])
tail = text[start:]
for needle in ("registering file presenter", "registered file presenter", "removed file presenter"):
    if needle in tail:
        sys.exit(1)
PY
then
  :
else
  echo "macos-watcher: folder reload must not log presenter lines" >&2
  exit 1
fi
assert_watcher_alive

REAL_PRES="$TMPROOT/watch-presenter-on"
LOG_PRES="$TMPROOT/watcher-presenter.log"
WATCHER_STDOUT_PRES="$TMPROOT/watcher-presenter.stdout"
WATCHER_STDERR_PRES="$TMPROOT/watcher-presenter.stderr"
CONFIG_PRES="$TMPROOT/config-presenter.toml"
mkdir -p "$REAL_PRES"
printf 'pre-presenter' >"$REAL_PRES/pre-presenter.txt"
cat >"$CONFIG_PRES" <<EOF
watch_folder = "${REAL_PRES}"
[webhook]
url = "http://127.0.0.1:${PORT}/"
key = "${TEST_KEY}"
[behavior]
file_presenter = true
ignore = [".DS_Store", ".*", "*.icloud", "*.download", "*.crdownload", "*.part"]
[log]
path = "${LOG_PRES}"
EOF
chmod 0600 "$CONFIG_PRES"
"$BIN" "$CONFIG_PRES" >"$WATCHER_STDOUT_PRES" 2>"$WATCHER_STDERR_PRES" &
PRES_PID=$!
if ! wait_for_log_line "registered file presenter" "$LOG_PRES" 15; then
  echo "macos-watcher: cold start with file_presenter true never registered" >&2
  kill "$PRES_PID" 2>/dev/null || true
  exit 1
fi
if ! poll_for_files '["pre-presenter.txt"]'; then
  echo "macos-watcher: presenter-on cold start missed pre-existing file" >&2
  kill "$PRES_PID" 2>/dev/null || true
  exit 1
fi
posts_pres_before="$(wc -l < "$POSTS" | tr -d ' ')"
printf 'post-presenter' >"$REAL_PRES/post-presenter.txt"
if ! poll_for_files '["post-presenter.txt"]' "$posts_pres_before"; then
  echo "macos-watcher: presenter-on cold start missed post-registration file" >&2
  kill "$PRES_PID" 2>/dev/null || true
  exit 1
fi
kill "$PRES_PID" 2>/dev/null || true
wait "$PRES_PID" 2>/dev/null || true

reload_size="$(log_byte_count "$LOG")"
write_watcher_config "$WATCH_TWO" 600 true
if ! wait_for_new_log_line "registered file presenter" "$LOG" "$reload_size" 15; then
  echo "macos-watcher: reload to file_presenter true never registered" >&2
  print_watcher_diagnostics
  exit 1
fi
assert_watcher_alive
posts_before_enable="$(wc -l < "$POSTS" | tr -d ' ')"
printf 'enable-on' >"$WATCH_TWO/enable-on.txt"
if ! poll_for_files '["enable-on.txt"]' "$posts_before_enable"; then
  echo "macos-watcher: reload to true did not notify" >&2
  print_watcher_diagnostics
  exit 1
fi

reload_size="$(log_byte_count "$LOG")"
write_watcher_config "$WATCH_TWO" 600 false
if ! wait_for_new_log_line "removed file presenter" "$LOG" "$reload_size" 15; then
  echo "macos-watcher: reload to file_presenter false never removed presenter" >&2
  print_watcher_diagnostics
  exit 1
fi
if python3 - "$LOG" "$reload_size" <<'PY'
import sys
text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
tail = text[int(sys.argv[2]):]
remove_at = tail.find("removed file presenter")
if remove_at < 0:
    sys.exit(1)
after_remove = tail[remove_at:]
if "registered file presenter" in after_remove:
    sys.exit(1)
PY
then
  :
else
  echo "macos-watcher: must not re-register after reload to false" >&2
  exit 1
fi
assert_watcher_alive
posts_before_disable="$(wc -l < "$POSTS" | tr -d ' ')"
printf 'disable-off' >"$WATCH_TWO/disable-off.txt"
if ! poll_for_files '["disable-off.txt"]' "$posts_before_disable"; then
  echo "macos-watcher: reload to false did not notify" >&2
  print_watcher_diagnostics
  exit 1
fi
assert_watcher_alive
