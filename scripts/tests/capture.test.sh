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
  if grep -Eq -- "$pattern" <<< "$actual"; then echo "ok   - $desc"; pass=$((pass+1))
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
if grep -qx '5' <<< "$out"; then echo "FAIL - grep hides non-matching lines"; fail=$((fail+1)); else echo "ok   - grep hides non-matching lines"; pass=$((pass+1)); fi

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

# saving an output made earlier: producedAt is the file's time
o="$tmp/work dir"; mkdir -p "$o"; echo old > "$o/o_1.out"; echo new > "$o/o_2.out"; echo 'print(1)' > "$o/run.py"
TZ=UTC touch -t 202601011000 "$o/o_1.out" "$o/run.py"
produced() { "$CAP" "$b" "$@" >/dev/null 2>&1; python3 -I -c 'import json,sys; print(next(x for x in json.load(open(sys.argv[1]))["artifacts"] if x["id"]==sys.argv[2]).get("producedAt","none"))' "$b/artifacts.json" "$1"; }
old="2026-01-01T10:00:00Z"
assert_eq "cat of a saved output" "$old" "$(produced p1 -- cat "$o/o_1.out")"
assert_eq "several files -> the oldest" "$old" "$(produced p2 -- cat "$o/o_2.out" "$o/o_1.out")"
assert_eq "inside bash -c, with cd, a glob and a pipe" "$old" "$(produced p3 -- bash -c "cd '$o'; echo ==; cat o_*.out | grep -v zzz 2>&1")"
assert_eq "input redirect" "$old" "$(produced p4 -- bash -c "head -1 < '$o/o_1.out'")"
echo new > "$o/o_2.out"   # written again: on a loaded machine the first copy is already "earlier"
assert_eq "a fresh output needs no mark" "none" "$(produced p5 -- cat "$o/o_2.out")"
assert_eq "a real run fed from an old script" "none" "$(produced p6 -- bash -c "cat '$o/run.py' | python3 -I -")"
assert_eq "a real run" "none" "$(produced p7 -- python3 -I "$o/run.py")"
assert_eq "unbalanced quote doesn't break the capture" "none" "$(produced p8 -- bash -c "echo 'x")"
git -C "$o" init -q; git -C "$o" add run.py
assert_eq "a file tracked by git is source, not output" "none" "$(produced p9 -- cat "$o/run.py")"
assert_match "the session is told" "^PRODUCED: $old" "$("$CAP" "$b" p10 -- cat "$o/o_1.out")"

# broken UTF-8 in the command (macOS bash 3.2 printf %q on a non-ASCII path) doesn't lose the record
bad="$(printf 'caf\303')"
"$CAP" "$b" bad-1 -- echo "$bad" >/dev/null 2>&1; assert_eq "command with broken UTF-8 -> recorded" "0" "$?"
assert_eq "… and is in the index" "echo caf?" "$(python3 -I -c 'import json,sys; print(next(x for x in json.load(open(sys.argv[1]))["artifacts"] if x["id"]=="bad-1")["command"])' "$b/artifacts.json")"
assert_eq "… no temporary file left" "0" "$(find "$b" -maxdepth 1 -name 'tmp*' | wc -l | tr -d ' ')"

# evidence from a build without the change
"$CAP" "$b" base-1 --base abc1234 -- echo x >/dev/null
assert_eq "--base is recorded" "abc1234" "$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["artifacts"][-1]["base"])' "$b/artifacts.json")"
"$CAP" "$b" base-2 --base develop -- echo x >/dev/null 2>&1; assert_eq "--base needs a commit, not a branch -> exit 2" "2" "$?"

"$CAP" "$b" off-1 --off-stand -- echo x >/dev/null
assert_eq "--off-stand is recorded" "True echo x" "$(python3 -I -c 'import json,sys; a=json.load(open(sys.argv[1]))["artifacts"][-1]; print(a["offStand"], a["command"])' "$b/artifacts.json")"

# time limit
t0=$(date +%s); o1="$("$CAP" "$b" slow-1 --timeout 1 -- bash -c 'echo part; sleep 47 & sleep 47')"; rc=$?
assert_eq "a hung command is stopped -> exit 124" "124" "$rc"
assert_eq "… soon after the limit" "yes" "$([ $(( $(date +%s) - t0 )) -lt 20 ] && echo yes)"
assert_match "… and the session is told" "^TIMED OUT: stopped after 1 s" "$o1"
assert_eq "… what it printed is kept" "part" "$(cat "$b/artifacts/notes/slow-1.txt")"
assert_eq "… and registered" "124" "$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["artifacts"][-1]["exitCode"])' "$b/artifacts.json")"
"$CAP" "$b" slow-2 --timeout 30 -- bash -c 'exit 3' >/dev/null; assert_eq "within the limit: its own exit code" "3" "$?"
assert_eq "within the limit: arguments and stdin pass through" "a b|in" "$(echo in | "$CAP" "$b" slow-3 --timeout 30 -- bash -c 'echo "$1|$(cat)"' _ 'a b' | tail -1)"
"$CAP" "$b" slow-4 --timeout 5m -- true >/dev/null 2>&1; assert_eq "--timeout takes seconds only -> exit 2" "2" "$?"

# a check that came before its build / login check
np() { "$CAP" "$b" "$@" | grep '^NOT PROVEN YET'; }
mkdir -p "$b/gates"; echo '{"items":[{"id":"A1","authRole":"customer"},{"id":"A2","authRole":["customer","admin"]},{"id":"A3","authRole":"none"}]}' > "$b/manifest.json"
assert_eq "no reminder before the freeze" "" "$(np A1-p0 -- true)"
echo '{}' > "$b/gates/freeze.json"
assert_match "neither the build nor the login is checked" "the build .* login customer \(auth" "$(np A1-p1 -- true)"
bash "$SCRIPT_DIR/stand-record.sh" "$b" deploy round=R1 phase=start status=ok build=a
bash "$SCRIPT_DIR/stand-record.sh" "$b" auth role=customer round=R1 phase=start status=ok
assert_eq "both checked -> silent" "" "$(np A1-p2 -- true)"
assert_match "the item's other login isn't" "YET: login admin \(" "$(np blind-A2 -- true)"
assert_match "an id that names no item: every login of the manifest" "YET: login admin \(" "$(np flow-p1 -- true)"
assert_eq "an anonymous item needs none" "" "$(np A3-p1 -- true)"
assert_eq "off-stand output needs none" "" "$(np ci-p1 --off-stand -- true)"
"$CAP" "$b" A2-p3 -- bash -c 'exit 4' >/dev/null; assert_eq "the exit code stays the command's" "4" "$?"
bash "$SCRIPT_DIR/stand-record.sh" "$b" deploy round=R2 phase=start status=ok build=a
assert_match "a new round needs its own login checks" "login customer" "$(np A1-p4 -- true)"

# usage errors
"$CAP" "$b" x1 >/dev/null 2>&1;                       assert_eq "no command -> exit 2" "2" "$?"
"$CAP" "$b" x2 --kind weird -- true >/dev/null 2>&1;  assert_eq "unknown kind -> exit 2" "2" "$?"
"$CAP" "$b" 'a/../b' -- true >/dev/null 2>&1;         assert_eq "path-like id -> exit 2" "2" "$?"
"$CAP" "$tmp/nope" x3 -- true >/dev/null 2>&1;        assert_eq "missing bundle -> exit 2" "2" "$?"

# parallel calls: nothing is lost
mkdir -p "$tmp/par"; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do "$CAP" "$tmp/par" p$i --kind logs -- echo hi >/dev/null 2>&1 & done; wait
assert_eq "12 parallel artifacts are all registered" "12" "$(python3 -I -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["artifacts"]))' "$tmp/par/artifacts.json")"

echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
