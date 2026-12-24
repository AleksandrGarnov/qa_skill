#!/usr/bin/env bash
# Self-contained tests for verify-deploy.sh — no external test framework.
# Uses file:// URLs pointing at temp files to stand in for the version endpoint.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERIFY="$SCRIPT_DIR/verify-deploy.sh"
pass=0; fail=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    echo "ok   - $desc"; pass=$((pass+1))
  else
    echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1))
  fi
}

# exit code of a verify-deploy run (output suppressed)
run_rc() { "$VERIFY" "$1" "$2" >/dev/null 2>&1; echo "$?"; }

tmp="$(mktemp -d)"
COMMIT="deadbeef1234567"      # short = deadbee

# Case 1: deployed commit present in the response -> OK (exit 0)
printf '{"build":"deadbeef1234567","env":"stage"}' > "$tmp/ok.json"
assert_eq "commit present -> exit 0" "0" "$(run_rc "file://$tmp/ok.json" "$COMMIT")"

# Case 2: short hash present even when full hash differs downstream -> OK (matches on short)
printf 'version deadbee built today' > "$tmp/short.txt"
assert_eq "short hash match -> exit 0" "0" "$(run_rc "file://$tmp/short.txt" "$COMMIT")"

# Case 3: a different commit is deployed -> MISMATCH (exit 2)
printf '{"build":"cafebabe9999000"}' > "$tmp/bad.json"
assert_eq "wrong build -> exit 2" "2" "$(run_rc "file://$tmp/bad.json" "$COMMIT")"

# Case 4: endpoint unreachable -> exit 1
assert_eq "unreachable -> exit 1" "1" "$(run_rc "file://$tmp/does-not-exist.json" "$COMMIT")"

# Case 5: case-insensitive match (grep -i) -> OK
printf 'BUILD: DEADBEE' > "$tmp/upper.txt"
assert_eq "case-insensitive match -> exit 0" "0" "$(run_rc "file://$tmp/upper.txt" "$COMMIT")"

# Case 6: a long page with the commit on its first line (grep -q used to close the pipe early -> false mismatch)
python3 -I -c 'print("deadbee"); print(("y"*80+"\n")*20000)' > "$tmp/long.txt"
assert_eq "commit at the top of a long page -> exit 0" "0" "$(run_rc "file://$tmp/long.txt" "$COMMIT")"

# --- recording for the stand gate ---
b="$tmp/bundle"; mkdir -p "$b"
rec() { python3 -I -c 'import json,sys; r=json.load(open(sys.argv[1]))["deploy"][-1]; print("/".join(r[k] for k in sys.argv[2:]))' "$b/gates/stand.json" "$@"; }
vd() { "$VERIFY" "$@" >/dev/null 2>&1; echo "$?"; }
assert_eq "recorded start check -> exit 0" "0" "$(vd "file://$tmp/ok.json" "$COMMIT" --bundle "$b" --phase start --round R1)"
assert_eq "record has service/phase/status/build" "app/start/ok/deadbee" "$(rec service phase status build)"
assert_eq "wrong build at the end -> exit 2" "2" "$(vd "file://$tmp/bad.json" "$COMMIT" --bundle "$b" --phase end --round R1)"
assert_eq "mismatch is recorded" "end/mismatch" "$(rec phase status)"
assert_eq "unreachable is recorded" "1/unreachable" "$(vd "file://$tmp/none" "$COMMIT" --bundle "$b" --phase end --round R1)/$(rec status)"
assert_eq "--bundle without a phase -> usage" "3" "$(vd "file://$tmp/ok.json" "$COMMIT" --bundle "$b" --round R1)"
# build read by hand
assert_eq "by hand: needs --how" "3" "$(vd - "$COMMIT" --build img-1)"
assert_eq "by hand: start -> exit 0" "0" "$(vd - "$COMMIT" --build img-1 --how "image id" --bundle "$b" --phase start --round R1 --service web)"
assert_eq "by hand: same id at the end -> exit 0" "0" "$(vd - "$COMMIT" --build img-1 --how "image id" --bundle "$b" --phase end --round R1 --service web)"
assert_eq "by hand: another id at the end -> exit 2" "2" "$(vd - "$COMMIT" --build img-2 --how "image id" --bundle "$b" --phase end --round R1 --service web)"
assert_eq "by hand: no start in this round -> exit 2" "2" "$(vd - "$COMMIT" --build img-1 --how "image id" --bundle "$b" --phase end --round R2 --service web)"

# the image is part of the build
im="$tmp/im"; mkdir -p "$im"; b="$im"
assert_eq "image: start -> exit 0" "0" "$(vd "file://$tmp/ok.json" "$COMMIT" --image img1 --bundle "$im" --phase start --round R1)"
assert_eq "image is recorded" "img1" "$(rec image)"
assert_eq "same image at the end -> exit 0" "0" "$(vd "file://$tmp/ok.json" "$COMMIT" --image img1 --bundle "$im" --phase end --round R1)"
assert_eq "same commit, another image -> exit 2" "2" "$(vd "file://$tmp/ok.json" "$COMMIT" --image img2 --bundle "$im" --phase end --round R1)"
assert_eq "image mismatch is recorded" "mismatch/img2" "$(rec status image)"
assert_eq "by hand: another image -> exit 2" "2" "$(vd - "$COMMIT" --build deadbee --how git --image img2 --bundle "$im" --phase end --round R1)"

rm -rf "$tmp"
echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
