#!/usr/bin/env bash
# Self-contained tests for verify-journal.sh (run journal: resume point + stand data accounted for).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VJ="$SCRIPT_DIR/verify-journal.sh"
pass=0; fail=0
assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
rc() { "$VJ" "$1" >/dev/null 2>&1; echo "$?"; }
tmp="$(mktemp -d)"

mk() {  # $1 = file, $2 = Resume-here body, $3 = Left-on-stand body
  printf '# Run journal — PAY-1 / r1\n## Resume here\n%s\n## Left on stand\n%s\n## Log (append-only, UTC)\n- 2026-11-29 10:14 UTC · dev: "refund cap is per order"\n' "$2" "$3" > "$1"
}
TABLE_HDR=$'| What | Where / id | Created (step / item) | Status |\n|---|---|---|---|'

mk "$tmp/ok.md" "Round R1 · last done: item 4 · next: item 5" "$TABLE_HDR"$'\n| test user | staging uid 123 | 8 / #2 | reverted |\n| flag new_payout=on | admin flags | 8 / #4 | kept: needed for R2 retest |'
assert_eq "resume filled + every stand row reverted/kept -> exit 0" "0" "$(rc "$tmp/ok.md")"

mk "$tmp/none.md" "done — verdict GO, nothing pending" "none — every scenario used read-only checks"
assert_eq "explicit none on stand -> exit 0" "0" "$(rc "$tmp/none.md")"

mk "$tmp/open.md" "next: item 5" "$TABLE_HDR"$'\n| test user | staging uid 123 | 8 / #2 | open |'
assert_eq "stand row still open -> exit 1" "1" "$(rc "$tmp/open.md")"

mk "$tmp/empty_status.md" "next: item 5" "$TABLE_HDR"$'\n| test user | staging uid 123 | 8 / #2 |  |'
assert_eq "stand row with empty status -> exit 1" "1" "$(rc "$tmp/empty_status.md")"

mk "$tmp/kept_noreason.md" "next: item 5" "$TABLE_HDR"$'\n| flag | admin | 8 / #4 | kept |'
assert_eq "kept without a reason -> exit 1" "1" "$(rc "$tmp/kept_noreason.md")"

mk "$tmp/kept_colon.md" "next: item 5" "$TABLE_HDR"$'\n| flag | admin | 8 / #4 | kept:   |'
assert_eq "kept: with blank reason -> exit 1" "1" "$(rc "$tmp/kept_colon.md")"

mk "$tmp/case.md" "next: item 5" "$TABLE_HDR"$'\n| user | uid 9 | 8 / #1 | Reverted (API delete) |\n| order | id 77 | 8 / #3 | Removed |'
assert_eq "status case-insensitive, removed accepted -> exit 0" "0" "$(rc "$tmp/case.md")"

mk "$tmp/noresume.md" "<round · last done · next step>" "none"
assert_eq "resume only a placeholder -> exit 1" "1" "$(rc "$tmp/noresume.md")"

mk "$tmp/nostand.md" "next: item 5" ""
assert_eq "left-on-stand empty -> exit 1" "1" "$(rc "$tmp/nostand.md")"

printf '# Run journal\n## Resume here\nnext: item 2\n' > "$tmp/nosection.md"
assert_eq "no Left on stand section -> exit 1" "1" "$(rc "$tmp/nosection.md")"

assert_eq "missing file -> exit 1" "1" "$(rc "$tmp/nope.md")"

rm -rf "$tmp"
echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
