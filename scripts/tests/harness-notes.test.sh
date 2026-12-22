#!/usr/bin/env bash
# Self-contained tests for harness-notes.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HN="$SCRIPT_DIR/harness-notes.sh"
pass=0; fail=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
assert_contains() {
  local desc="$1" needle="$2" hay="$3"
  case "$hay" in *"$needle"*) echo "ok   - $desc"; pass=$((pass+1));;
    *) echo "FAIL - $desc"; echo "       expected to contain: [$needle]"; echo "       in: [$hay]"; fail=$((fail+1));; esac
}

tmp="$(mktemp -d)"; f="$tmp/docs/qa-harness.md"

assert_eq "show on a missing file -> NONE" "NONE" "$("$HN" show "$f")"
assert_eq "first note -> ADDED" "ADDED" "$("$HN" add "$f" SHOP-7 'prompt-gap: deposit runs in the app container, not the worker')"
assert_contains "file has the header" "# QA harness notes" "$(cat "$f")"
assert_contains "prompt-gap prefix stripped, task tagged" "SHOP-7] deposit runs in the app container, not the worker" "$(cat "$f")"
assert_eq "same note, other case/spacing -> DUPLICATE" "DUPLICATE" "$("$HN" add "$f" SHOP-8 'Deposit runs in  the app container, NOT the worker')"
assert_eq "a note with a pipe and a backslash -> ADDED" "ADDED" "$("$HN" add "$f" SHOP-7 'admin PUT needs a parent id | App\Models path')"
assert_eq "two notes stored" "2" "$(grep -c '^- ' "$f")"
assert_contains "show prints the notes" "parent id" "$("$HN" show "$f")"

"$HN" add "$f" PAY-1 "" >/dev/null 2>&1; assert_eq "empty note -> exit 2" "2" "$?"
"$HN" >/dev/null 2>&1; assert_eq "no args -> exit 2" "2" "$?"

rm -rf "$tmp"
echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
