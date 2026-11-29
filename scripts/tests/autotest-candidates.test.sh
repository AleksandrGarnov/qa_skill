#!/usr/bin/env bash
# Self-contained tests for autotest-candidates.sh (which checklist items are worth encoding as tests).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AC="$SCRIPT_DIR/autotest-candidates.sh"
pass=0; fail=0
assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/manifest.json" <<'JSON'
{"schemaVersion": 1, "items": [
  {"id": "1"}, {"id": "2"}, {"id": "3"}, {"id": "4"}, {"id": "5"}, {"id": "6"}, {"id": "7"}, {"id": "8"}
]}
JSON
cat > "$tmp/report.json" <<'JSON'
{"schemaVersion": 1, "results": [
  {"itemId": "1", "result": "pass", "evidenceType": "api-response", "round": "R1", "rawQuote": "200"},
  {"itemId": "2", "result": "fail", "evidenceType": "api-response", "round": "R1", "rawQuote": "500"},
  {"itemId": "2", "result": "pass", "evidenceType": "api-response", "round": "R2", "rawQuote": "200"},
  {"itemId": "3", "result": "pass", "evidenceType": "code-read", "round": "R1", "rawQuote": "looks right"},
  {"itemId": "4", "result": "flaky", "evidenceType": "observed-data", "round": "R1", "rawQuote": "1 of 3"},
  {"itemId": "4", "result": "pass", "evidenceType": "observed-data", "round": "R2", "rawQuote": "ok"},
  {"itemId": "5", "result": "pass", "evidenceType": "api-response", "round": "R1", "rawQuote": "200"},
  {"itemId": "5", "result": "fail", "evidenceType": "api-response", "round": "R2", "rawQuote": "409"},
  {"itemId": "6", "result": "blocked", "evidenceType": "code-read", "round": "R1", "rawQuote": "no access", "blockedReason": "unreachable"},
  {"itemId": "7", "result": "pass", "evidenceType": "mock-ui", "round": "R1", "rawQuote": "banner shown"},
  {"itemId": "8", "result": "Passed", "evidenceType": "log", "round": "R10", "rawQuote": "charge ok"},
  {"itemId": "8", "result": "fail", "evidenceType": "log", "round": "R9", "rawQuote": "double charge"}
]}
JSON
out="$("$AC" "$tmp/manifest.json" "$tmp/report.json")"; rc=$?
line() { printf '%s\n' "$out" | awk -F'\t' -v k="$1" '$2==k {print $1 "\t" $3; exit}'; }

assert_eq "exit 0 on valid input" "0" "$rc"
assert_eq "stable runtime pass -> candidate" "CANDIDATE	stable pass" "$(line 1)"
assert_eq "fail then pass -> regression candidate" "CANDIDATE	regression: failed in R1, fixed in R2" "$(line 2)"
assert_eq "code-read pass -> excluded" "EXCLUDED	no runtime observation to encode (code-read)" "$(line 3)"
assert_eq "flaky in any round -> excluded" "EXCLUDED	flaky in R1 — stabilize before automating" "$(line 4)"
assert_eq "latest round failed -> excluded" "EXCLUDED	open failure in R2 — automate after the fix is verified" "$(line 5)"
assert_eq "blocked -> excluded with its result" "EXCLUDED	not passed (blocked)" "$(line 6)"
assert_eq "mock-ui pass -> excluded" "EXCLUDED	no runtime observation to encode (mock-ui)" "$(line 7)"
assert_eq "rounds sort numerically (R9 < R10)" "CANDIDATE	regression: failed in R9, fixed in R10" "$(line 8)"
assert_eq "summary line" "CANDIDATES: 3 · EXCLUDED: 5" "$(printf '%s\n' "$out" | tail -1)"

# a manifest item with no result row at all is excluded, not silently skipped
cat > "$tmp/manifest2.json" <<'JSON'
{"schemaVersion": 1, "items": [{"id": "1"}, {"id": "9"}]}
JSON
out="$("$AC" "$tmp/manifest2.json" "$tmp/report.json")"
assert_eq "item without results -> excluded" "EXCLUDED	no result row" "$(line 9)"

"$AC" "$tmp/nope.json" "$tmp/report.json" >/dev/null 2>&1
assert_eq "missing manifest -> exit 1" "1" "$?"

echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
