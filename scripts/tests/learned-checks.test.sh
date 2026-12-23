#!/usr/bin/env bash
# Self-contained tests for learned-checks.sh (the feedback-loop store).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LC="$SCRIPT_DIR/learned-checks.sh"
pass=0; fail=0
assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
tmp="$(mktemp -d)"; f="$tmp/learned.md"

# list on a missing file -> NONE
assert_eq "list missing -> NONE" "NONE" "$("$LC" list "$f")"

# add #1 -> creates file, reports #1
out="$("$LC" add "$f" "wallet/balance" "concurrent debit in the window doesn't double-count" "QA-8771 balance drift escaped GO" 2026-06-05)"
assert_eq "add #1 -> reports #1" "LEARNED-CHECK-ADDED: #1 (wallet/balance)" "$out"
assert_eq "file created" "0" "$([ -f "$f" ]; echo $?)"

# list -> exactly one data row
assert_eq "list after 1 add -> 1 row" "1" "$("$LC" list "$f" | grep -c '^|')"

# add #2 -> increments
out2="$("$LC" add "$f" "payout" "verifyCode is actually checked, not auto-approved" "B2 never run" 2026-06-05)"
assert_eq "add #2 -> reports #2" "LEARNED-CHECK-ADDED: #2 (payout)" "$out2"
assert_eq "list after 2 adds -> 2 rows" "2" "$("$LC" list "$f" | grep -c '^|')"

# match by component keyword -> finds the wallet row, not the payout row
assert_eq "match 'wallet' -> 1 row" "1" "$("$LC" match "$f" wallet | grep -c '^|')"
# match by a word in the check text
assert_eq "match 'verifyCode' (in check) -> 1 row" "1" "$("$LC" match "$f" verifyCode | grep -c '^|')"
# match multiple keywords (OR)
assert_eq "match wallet|payout -> 2 rows" "2" "$("$LC" match "$f" wallet payout | grep -c '^|')"
# match a keyword that hits nothing -> NONE
assert_eq "match 'nonexistent' -> NONE" "NONE" "$("$LC" match "$f" nonexistent)"

# a check containing a pipe is sanitized (stays one valid row) and still matches
"$LC" add "$f" "search" "query a|b|c returns rows" "i18n escape bug" 2026-06-05 >/dev/null
assert_eq "pipe-containing check stays 1 row" "3" "$("$LC" list "$f" | grep -c '^|')"
assert_eq "match the sanitized row" "1" "$("$LC" match "$f" "i18n" | grep -c '^|')"

# --- scan (backfill from existing reports) ---
docs="$tmp/docs"; mkdir -p "$docs"
cat > "$docs/QA-100-report.md" <<'MD'
# Test Report
## Found bugs
### QA-100-BUG-01 — [Payments] balance double-counted under concurrency
### QA-100-BUG-02 — [Payments] payout approved without code
## Verdict
NO-GO
MD
cat > "$docs/QA-200-report.md" <<'MD'
# Test Report
## Found bugs
### QA-200-BUG-01 — [Search] unicode query returns 500
## Verdict
NO-GO
MD
cat > "$docs/QA-300-report.md" <<'MD'
# Test Report
## Checklist results
| # | Item | How run | Result | Evidence | Round | Actual |
|---|------|---------|--------|----------|-------|--------|
| 1 | smoke | x | pass | observed-data | R1 | ok |
## Verdict
GO
MD
assert_eq "scan -> 3 bug candidates across reports" "3" "$("$LC" scan "$docs" | grep -c '	')"
assert_eq "scan finds the concurrency bug" "1" "$("$LC" scan "$docs" | grep -c 'double-counted')"

# scan an empty dir -> NONE
mkdir -p "$tmp/empty"
assert_eq "scan empty dir -> NONE" "NONE" "$("$LC" scan "$tmp/empty")"
# scan a missing dir -> exit 1
"$LC" scan "$tmp/nope-dir" >/dev/null 2>&1; assert_eq "scan missing dir -> exit 1" "1" "$?"

# usage errors -> exit 2
"$LC" add "$f" "only-component" >/dev/null 2>&1; assert_eq "add missing args -> exit 2" "2" "$?"
"$LC" bogus "$f" >/dev/null 2>&1; assert_eq "unknown command -> exit 2" "2" "$?"

# --- found-bugs.md: harvest from a report, match by changed files ---
b="$tmp/docs/runs/shop-1/shop-1-r1"; mkdir -p "$b"; fb="$tmp/docs/found-bugs.md"
printf 'app/Services/PayoutService.php\napp/Services/PayoutService.php::pay\napp/Http/Cart.php\ntests/PayoutServiceTest.php\n@runtime::cold-start\n' > "$b/surfaces.txt"
cat > "$b/report.md" <<'MD'
# Test Report
## Found bugs
| SHOP-0-BUG-09 | `Old · x · y` | major |
### SHOP-1-BUG-01 — [Payout] paid | twice
- **Severity:** major
- **Fingerprint:** `Payout · PayoutService::pay · no lock`
- **Status across runs:** new
### BUG-02 — [Cart] total is stale
- **Severity:** minor
- **Fingerprint:** `Cart · Cart::total · cached sum`
### SHOP-1-BUG-03 — [Mail] sent early
- **Severity:** minor
- **Fingerprint:** `Mail · queue · sent before commit`
### SHOP-1-BUG-04 — [Cart] wrong expectation
- **Fingerprint:** `Cart · Cart::add · none`
- **Status across runs:** not a bug
### <SHOP-BUG-NN> — template
- **Fingerprint:** `x · y · z`
## Deferred
MD
assert_eq "harvest saves the bugs" "FOUND-BUGS: 3 new -> $fb" "$("$LC" harvest "$fb" "$b/report.md")"
assert_eq "harvest twice adds nothing" "FOUND-BUGS: 0 new" "$("$LC" harvest "$fb" "$b/report.md")"
row() { grep -F "| $1 |" "$fb" | awk -F'|' -v n="$2" '{gsub(/^ | $/,"",$n); print $n}'; }
assert_eq "changed file named by the bug -> its path" 'app/Services/PayoutService\.php' "$(row SHOP-1-BUG-01 7)"
assert_eq "a pipe in the title keeps the row whole" '[Payout] paid / twice · PayoutService::pay · no lock' "$(row SHOP-1-BUG-01 4)"
assert_eq "id without a task gets one" "minor" "$(row shop-1:BUG-02 5)"
assert_eq "no file named -> the change's code, not its tests" 'app/Services/PayoutService\.php, app/Http/Cart\.php' "$(row SHOP-1-BUG-03 7)"
mkdir -p "$tmp/old/runs/shop-9/r1"; cp "$b/report.md" "$tmp/old/runs/shop-9/r1/report.md"; touch -t 202601151200 "$tmp/old/runs/shop-9/r1/report.md"
"$LC" harvest "$tmp/old/fb.md" "$tmp/old/runs/shop-9/r1/report.md" >/dev/null
assert_eq "an old report keeps its own date" "3" "$(grep -c '| 2026-01-15 |' "$tmp/old/fb.md")"
sed 's/SHOP-1-BUG-01/SHOP-1-BUG-11/' "$b/report.md" > "$b/again.md"
assert_eq "same fingerprint under a new id isn't added" "FOUND-BUGS: 0 new" "$("$LC" harvest "$fb" "$b/again.md")"
b2="$tmp/docs/runs/shop-2/shop-2-r1"; mkdir -p "$b2"; echo 'app/Services/PayoutService.php::pay' > "$b2/surfaces.txt"; echo 'app/Other.php' > "$b2/other.txt"
out="$("$LC" match-surfaces "$fb" "$b2/surfaces.txt")"
assert_eq "another task on the file gets its bugs" "2" "$(grep -c '^| ' <<< "$out")"
assert_eq "worst first" "1" "$(head -1 <<< "$out" | grep -c 'SHOP-1-BUG-01')"
assert_eq "over the limit -> says how many more" "1" "$("$LC" match-surfaces "$fb" "$b2/surfaces.txt" 1 | grep -c '^MORE: 1 ')"
assert_eq "unrelated files -> NONE" "NONE" "$("$LC" match-surfaces "$fb" "$b2/other.txt")"
assert_eq "own task's bugs come as prior findings, not here" "NONE" "$("$LC" match-surfaces "$fb" "$b/surfaces.txt")"
assert_eq "no store yet -> NONE" "NONE" "$("$LC" match-surfaces "$tmp/none.md" "$b2/surfaces.txt")"
"$LC" harvest "$fb" "$tmp/no-report.md" >/dev/null 2>&1; assert_eq "missing report -> exit 1" "1" "$?"
par="$tmp/par.md"; for i in 1 2 3 4 5 6; do mkdir -p "$tmp/p/runs/t-$i/r1"; sed "s/SHOP-1-BUG-0/T-$i-BUG-0/; s/no lock/cause $i/" "$b/report.md" > "$tmp/p/runs/t-$i/r1/report.md"; "$LC" harvest "$par" "$tmp/p/runs/t-$i/r1/report.md" >/dev/null & done; wait
assert_eq "parallel runs: numbers stay unique" "$(grep -c '^| [0-9]' "$par")" "$(grep '^| [0-9]' "$par" | cut -d'|' -f2 | sort -u | wc -l | tr -d ' ')"
assert_eq "parallel runs: one header" "1" "$(grep -c '^# Found bugs' "$par")"

rm -rf "$tmp"
echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
