#!/usr/bin/env bash
# Self-contained tests for capture.sh (full output to an artifact, short view to the session).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CAP="$SCRIPT_DIR/capture.sh"
pass=0; fail=0
assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
assert_match() {
  local desc="$1" pattern="$2" actual="$3"
  if printf '%s' "$actual" | grep -Eq -- "$pattern"; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       pattern:  [$pattern]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
b="$tmp/bundle"; mkdir -p "$b"

# 100-line output: full file kept, only --head lines shown
out="$("$CAP" "$b" api-R1-1 --kind api --head 5 -- seq 1 100)"; rc=$?
assert_eq "exit code is the command's (0)" "0" "$rc"
assert_eq "full output kept in the artifact" "100" "$(wc -l < "$b/artifacts/api/api-R1-1.txt" | tr -d ' ')"
assert_match "header names id, path, exit, size" "^ARTIFACT: api-R1-1 · $b/artifacts/api/api-R1-1.txt · exit 0 · 100 lines" "$out"
assert_eq "prints header + 5 lines + truncation note" "7" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
assert_match "truncation note counts the hidden lines" "… 95 more lines in" "$out"
assert_eq "artifact registered in artifacts.json" "api-R1-1 api 0" \
  "$(python3 -I -c 'import json,sys; a=json.load(open(sys.argv[1]))["artifacts"][0]; print(a["id"], a["kind"], a["exitCode"])' "$b/artifacts.json")"

# --grep: only matching lines + count
out="$("$CAP" "$b" log-1 --kind logs --grep '^(7|77)$' -- seq 1 100)"
assert_match "grep prints the match count" "MATCHES: 2" "$out"
assert_match "grep prints numbered matching lines" "^77:77$" "$out"
if printf '%s' "$out" | grep -qx '5'; then echo "FAIL - grep hides non-matching lines"; fail=$((fail+1)); else echo "ok   - grep hides non-matching lines"; pass=$((pass+1)); fi

# one huge line (minified JSON) is clipped to --width
out="$("$CAP" "$b" body-1 --kind api --width 20 -- python3 -I -c 'print("{\"a\":\"" + "x"*5000 + "\"}")')"
assert_eq "long line clipped to width" "20" "$(printf '%s\n' "$out" | sed -n 2p | tr -d '\n' | wc -c | tr -d ' ')"
assert_eq "clipped line still saved in full" "5009" "$(wc -c < "$b/artifacts/api/body-1.txt" | tr -d ' ')"

# failing command: exit code passed through, stderr captured
"$CAP" "$b" fail-1 -- bash -c 'echo boom >&2; exit 3' >/dev/null; rc=$?
assert_eq "failing command's exit code passed through" "3" "$rc"
assert_eq "stderr captured into the artifact" "boom" "$(cat "$b/artifacts/notes/fail-1.txt")"

# evidence is never overwritten
"$CAP" "$b" api-R1-1 -- echo again >/dev/null 2>&1; rc=$?
assert_eq "duplicate artifact id refused (exit 2)" "2" "$rc"
assert_eq "original artifact untouched" "100" "$(wc -l < "$b/artifacts/api/api-R1-1.txt" | tr -d ' ')"
assert_eq "index holds 4 artifacts" "4" "$(python3 -I -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["artifacts"]))' "$b/artifacts.json")"

# usage errors
"$CAP" "$b" x1 >/dev/null 2>&1;                       assert_eq "no command -> exit 2" "2" "$?"
"$CAP" "$b" x2 --kind weird -- true >/dev/null 2>&1;  assert_eq "unknown kind -> exit 2" "2" "$?"
"$CAP" "$b" 'a/../b' -- true >/dev/null 2>&1;         assert_eq "path-like id -> exit 2" "2" "$?"
"$CAP" "$tmp/nope" x3 -- true >/dev/null 2>&1;        assert_eq "missing bundle -> exit 2" "2" "$?"

echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
