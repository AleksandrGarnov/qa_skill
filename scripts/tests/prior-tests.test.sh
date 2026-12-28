#!/usr/bin/env bash
# Self-contained tests for prior-tests.sh — no external test framework.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PT="$SCRIPT_DIR/prior-tests.sh"
pass=0; fail=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    echo "ok   - $desc"; pass=$((pass+1))
  else
    echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1))
  fi
}

docs="$(mktemp -d)"
printf '# checklist\n' > "$docs/checklist-QA-9801-2026-06-01.md"   # filename match
printf 'see ticket QA-9801 for context\n' > "$docs/report-OTHER-2.md"  # content match
printf 'unrelated notes\n' > "$docs/random.md"                     # no match

out="$("$PT" "$docs" QA-9801 2>/dev/null)"
assert_eq "reports PRIOR-DOCS header" "yes" "$(grep -q '^PRIOR-DOCS' <<< "$out" && echo yes || echo no)"
assert_eq "finds filename match"      "yes" "$(grep -q 'checklist-QA-9801' <<< "$out" && echo yes || echo no)"
assert_eq "finds content match"       "yes" "$(grep -q 'report-OTHER-2' <<< "$out"   && echo yes || echo no)"
assert_eq "excludes non-match"        "no"  "$(grep -q 'random.md' <<< "$out"         && echo yes || echo no)"

# no match -> NONE
assert_eq "no prior doc -> NONE" "NONE" "$("$PT" "$docs" ZZ-0000 2>/dev/null)"

# missing docs dir -> DOCS-PATH-MISSING (not silently NONE)
miss_out="$("$PT" "$docs/nope-subdir" QA-9801 2>/dev/null)"
assert_eq "missing dir -> DOCS-PATH-MISSING" "yes" "$(grep -q '^DOCS-PATH-MISSING' <<< "$miss_out" && echo yes || echo no)"

# case-insensitive key match
assert_eq "case-insensitive key" "yes" "$(grep -q 'checklist-QA-9801' <<< "$("$PT" "$docs" qa-9801 2>/dev/null)" && echo yes || echo no)"

# only documents count: a run's saved outputs and scripts are not prior tests
r="$docs/runs/qa-7001/qa-7001-r1"; mkdir -p "$r/artifacts/api" "$docs/runs/other/other-r1"
printf 'QA-7001 QA-7002\n' > "$r/artifacts/api/out-QA-7002.txt"
printf 'QA-7002\n' > "$r/artifacts/notes.md"; printf 'QA-7002\n' > "$r/probe.php"
assert_eq "a key only in artifacts and scripts -> NONE" "NONE" "$("$PT" "$docs" QA-7002 2>/dev/null)"
printf 'see QA-7001\n' > "$docs/runs/other/other-r1/my report.md"
out="$("$PT" "$docs" QA-7001 2>/dev/null)"
assert_eq "a run's report is found by content, spaces in the name included" "yes" "$(grep -q 'other-r1/my report.md' <<< "$out" && echo yes || echo no)"
printf 'QA-7003\n' > "$docs/old-notes.txt"
assert_eq "a document in another format outside runs/ is found" "yes" "$(grep -q 'old-notes.txt' <<< "$("$PT" "$docs" QA-7003 2>/dev/null)" && echo yes || echo no)"
assert_eq "the second id is searched too" "yes" "$(grep -q 'old-notes.txt' <<< "$("$PT" "$docs" ZZ-0000 qa-7003 2>/dev/null)" && echo yes || echo no)"

rm -rf "$docs"
echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
