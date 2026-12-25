#!/usr/bin/env bash
# Self-contained tests for verify-evidence.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VE="$SCRIPT_DIR/verify-evidence.sh"
pass=0; fail=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
rc() { "$VE" "$1" "$2" "$3" >/dev/null 2>&1; echo "$?"; }

tmp="$(mktemp -d)"
mkdir -p "$tmp/artifacts"
printf 'raw http response\n' > "$tmp/artifacts/api-R1-1.txt"
printf 'independent rerun output\n' > "$tmp/artifacts/reexec-R1-1.txt"
cat > "$tmp/artifacts.json" <<JSON
{
  "artifacts": [
    {"id": "api-R1-1", "path": "$tmp/artifacts/api-R1-1.txt", "kind": "api"},
    {"id": "reexec-R1-1", "path": "$tmp/artifacts/reexec-R1-1.txt", "kind": "independent-reexecution"}
  ]
}
JSON

cat > "$tmp/manifest_good.json" <<JSON
{
  "schemaVersion": 1,
  "items": [
    {"id": "1", "journeyRef": "J1", "acRefs": ["AC1"], "criticalPath": true},
    {"id": "2", "journeyRef": "J1", "acRefs": ["AC2"], "criticalPath": false}
  ],
  "acceptanceCriteria": [
    {"id": "AC1", "kind": "runtime"},
    {"id": "AC2", "kind": "static"}
  ]
}
JSON

cat > "$tmp/report_good.json" <<JSON
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "pass", "evidenceType": "api-response", "round": "R1", "rawQuote": "HTTP 200 balance=90", "artifactRefs": ["api-R1-1"]},
    {"itemId": "2", "result": "pass", "evidenceType": "code-read", "round": "R1", "rawQuote": "Button label matches spec", "artifactRefs": []}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "pass", "coveringItemIds": ["1"]},
    {"acId": "AC2", "status": "pass", "coveringItemIds": ["2"]}
  ],
  "independentReexecution": [
    {"itemId": "1", "status": "agree", "artifactRefs": ["reexec-R1-1"]}
  ]
}
JSON
assert_eq "runtime AC + corroborated critical path -> exit 0" "0" "$(rc "$tmp/manifest_good.json" "$tmp/report_good.json" "$tmp/artifacts.json")"

cat > "$tmp/report_mocked_runtime.json" <<JSON
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "pass", "evidenceType": "unit:mocked", "round": "R1", "rawQuote": "mock returned 200", "artifactRefs": []}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "pass", "coveringItemIds": ["1"]}
  ],
  "independentReexecution": [
    {"itemId": "1", "status": "agree", "artifactRefs": ["reexec-R1-1"]}
  ]
}
JSON
assert_eq "runtime AC with mocked-only evidence -> exit 1" "1" "$(rc "$tmp/manifest_good.json" "$tmp/report_mocked_runtime.json" "$tmp/artifacts.json")"

cat > "$tmp/report_missing_reexec.json" <<JSON
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "pass", "evidenceType": "observed-data", "round": "R1", "rawQuote": "balance=90", "artifactRefs": ["api-R1-1"]}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "pass", "coveringItemIds": ["1"]}
  ],
  "independentReexecution": []
}
JSON
assert_eq "critical-path pass without corroboration -> exit 1" "1" "$(rc "$tmp/manifest_good.json" "$tmp/report_missing_reexec.json" "$tmp/artifacts.json")"

cat > "$tmp/report_acceptance_test_equivalent.json" <<JSON
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "pass", "evidenceType": "log", "round": "R1", "rawQuote": "accepted by black-box suite", "artifactRefs": ["api-R1-1"], "acceptanceTestEquivalent": true}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "pass", "coveringItemIds": ["1"]}
  ],
  "independentReexecution": []
}
JSON
assert_eq "critical-path acceptance-test equivalent bypasses corroboration -> exit 0" "0" "$(rc "$tmp/manifest_good.json" "$tmp/report_acceptance_test_equivalent.json" "$tmp/artifacts.json")"

cat > "$tmp/report_missing_artifact.json" <<JSON
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "pass", "evidenceType": "api-response", "round": "R1", "rawQuote": "HTTP 200", "artifactRefs": ["missing-artifact"]}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "pass", "coveringItemIds": ["1"]}
  ],
  "independentReexecution": [
    {"itemId": "1", "status": "agree", "artifactRefs": ["reexec-R1-1"]}
  ]
}
JSON
assert_eq "missing artifact ref -> exit 1" "1" "$(rc "$tmp/manifest_good.json" "$tmp/report_missing_artifact.json" "$tmp/artifacts.json")"

cat > "$tmp/report_missing_raw_quote.json" <<JSON
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "pass", "evidenceType": "observed-data", "round": "R1", "rawQuote": "", "artifactRefs": ["api-R1-1"]}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "pass", "coveringItemIds": ["1"]}
  ],
  "independentReexecution": [
    {"itemId": "1", "status": "agree", "artifactRefs": ["reexec-R1-1"]}
  ]
}
JSON
assert_eq "runtime pass without raw quote -> exit 1" "1" "$(rc "$tmp/manifest_good.json" "$tmp/report_missing_raw_quote.json" "$tmp/artifacts.json")"

# BYPASS-8: 'passed' (not the exact string 'pass') must NOT skip the requirements.
cat > "$tmp/report_passed_variant.json" <<JSON
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "passed", "evidenceType": "observed-data", "round": "R1", "rawQuote": "balance=90", "artifactRefs": ["api-R1-1"]}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "passed", "coveringItemIds": ["1"]}
  ],
  "independentReexecution": []
}
JSON
assert_eq "'passed' variant still needs corroboration -> exit 1" "1" "$(rc "$tmp/manifest_good.json" "$tmp/report_passed_variant.json" "$tmp/artifacts.json")"

# BYPASS-9: a self-asserted acceptanceTestEquivalent with NO backing artifact/ref must not bypass corroboration.
cat > "$tmp/report_ate_unbacked.json" <<JSON
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "pass", "evidenceType": "log", "round": "R1", "rawQuote": "trust me", "artifactRefs": [], "acceptanceTestEquivalent": true}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "pass", "coveringItemIds": ["1"]}
  ],
  "independentReexecution": []
}
JSON
assert_eq "unbacked acceptanceTestEquivalent -> exit 1" "1" "$(rc "$tmp/manifest_good.json" "$tmp/report_ate_unbacked.json" "$tmp/artifacts.json")"

# acceptanceTestEquivalent backed by an explicit acceptanceTestRef (no artifactRefs) is honored -> exit 0.
cat > "$tmp/report_ate_ref.json" <<JSON
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "pass", "evidenceType": "log", "round": "R1", "rawQuote": "black-box suite green", "artifactRefs": [], "acceptanceTestEquivalent": true, "acceptanceTestRef": "tests/acceptance/charge_spec.rb::double_spend"}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "pass", "coveringItemIds": ["1"]}
  ],
  "independentReexecution": []
}
JSON
assert_eq "acceptanceTestEquivalent backed by ref -> exit 0" "0" "$(rc "$tmp/manifest_good.json" "$tmp/report_ate_ref.json" "$tmp/artifacts.json")"

# --- control probe for absence claims ("X no longer happens") ---
cat > "$tmp/manifest_absence.json" <<JSON
{
  "schemaVersion": 1,
  "items": [{"id": "3", "journeyRef": "J1", "acRefs": [], "criticalPath": false, "absence": true}],
  "acceptanceCriteria": []
}
JSON
mk_absence() {  # $1 = file, $2 = result, $3 = extra JSON fields
  cat > "$1" <<JSON
{"schemaVersion": 1, "results": [{"itemId": "3", "result": "$2", "evidenceType": "api-response", "round": "R1", "rawQuote": "HTTP 200 no second charge"$3}], "acMatrix": [], "independentReexecution": []}
JSON
}
mk_absence "$tmp/r_abs_ok.json" "pass" ', "controlQuote": "same request without the key -> HTTP 200, 2 ledger rows"'
assert_eq "absence pass with control probe -> exit 0" "0" "$(rc "$tmp/manifest_absence.json" "$tmp/r_abs_ok.json" "$tmp/artifacts.json")"
mk_absence "$tmp/r_abs_noctl.json" "pass" ''
assert_eq "absence pass without control probe -> exit 1" "1" "$(rc "$tmp/manifest_absence.json" "$tmp/r_abs_noctl.json" "$tmp/artifacts.json")"
mk_absence "$tmp/r_abs_blank.json" "Passed" ', "controlQuote": "   "'
assert_eq "absence 'Passed' with blank control -> exit 1" "1" "$(rc "$tmp/manifest_absence.json" "$tmp/r_abs_blank.json" "$tmp/artifacts.json")"
mk_absence "$tmp/r_abs_fail.json" "fail" ''
assert_eq "absence fail needs no control -> exit 0" "0" "$(rc "$tmp/manifest_absence.json" "$tmp/r_abs_fail.json" "$tmp/artifacts.json")"
mk_absence "$tmp/r_abs_ctlref.json" "pass" ', "controlArtifactRef": "api-R1-1"'
assert_eq "absence pass with control artifact ref -> exit 0" "0" "$(rc "$tmp/manifest_absence.json" "$tmp/r_abs_ctlref.json" "$tmp/artifacts.json")"
mk_absence "$tmp/r_abs_ctlbad.json" "pass" ', "controlArtifactRef": "nope"'
assert_eq "absence pass with missing control artifact -> exit 1" "1" "$(rc "$tmp/manifest_absence.json" "$tmp/r_abs_ctlbad.json" "$tmp/artifacts.json")"

# --- blocked needs a typed reason ---
mk_blocked() {  # $1 = file, $2 = result, $3 = extra JSON fields
  cat > "$1" <<JSON
{"schemaVersion": 1, "results": [{"itemId": "2", "result": "$2", "evidenceType": "code-read", "round": "R1", "rawQuote": "401 on staging login"$3}], "acMatrix": [], "independentReexecution": []}
JSON
}
for r in unreachable spec-question not-run; do
  mk_blocked "$tmp/r_blk_$r.json" "blocked" ", \"blockedReason\": \"$r\""
  assert_eq "blocked with reason '$r' -> exit 0" "0" "$(rc "$tmp/manifest_good.json" "$tmp/r_blk_$r.json" "$tmp/artifacts.json")"
done
mk_blocked "$tmp/r_blk_none.json" "blocked" ''
assert_eq "blocked without blockedReason -> exit 1" "1" "$(rc "$tmp/manifest_good.json" "$tmp/r_blk_none.json" "$tmp/artifacts.json")"
mk_blocked "$tmp/r_blk_bad.json" "Blocked (env)" ', "blockedReason": "later"'
assert_eq "blocked with unknown reason -> exit 1" "1" "$(rc "$tmp/manifest_good.json" "$tmp/r_blk_bad.json" "$tmp/artifacts.json")"
mk_blocked "$tmp/r_blk_case.json" "BLOCKED" ', "blockedReason": " Spec-Question "'
assert_eq "blocked reason is case/space-insensitive -> exit 0" "0" "$(rc "$tmp/manifest_good.json" "$tmp/r_blk_case.json" "$tmp/artifacts.json")"

# --- setup read-back: an item whose precondition is created data passes only with the re-read object ---
cat > "$tmp/manifest_setup.json" <<JSON
{
  "schemaVersion": 1,
  "items": [{"id": "4", "journeyRef": "J1", "acRefs": [], "criticalPath": false, "setup": true}],
  "acceptanceCriteria": []
}
JSON
mk_setup() {  # $1 = file, $2 = result, $3 = extra JSON fields
  cat > "$1" <<JSON
{"schemaVersion": 1, "results": [{"itemId": "4", "result": "$2", "evidenceType": "api-response", "round": "R1", "rawQuote": "HTTP 200 wager applied 30x"$3}], "acMatrix": [], "independentReexecution": []}
JSON
}
mk_setup "$tmp/r_set_ok.json" "pass" ', "setupReadBack": "GET /bonus/77 -> {wager: 30, currency: EUR}"'
assert_eq "setup item with read-back -> exit 0" "0" "$(rc "$tmp/manifest_setup.json" "$tmp/r_set_ok.json" "$tmp/artifacts.json")"
mk_setup "$tmp/r_set_none.json" "pass" ''
assert_eq "setup item passes without read-back -> exit 1" "1" "$(rc "$tmp/manifest_setup.json" "$tmp/r_set_none.json" "$tmp/artifacts.json")"
mk_setup "$tmp/r_set_ref.json" "pass" ', "setupReadBackRef": "api-R1-1"'
assert_eq "setup read-back as artifact ref -> exit 0" "0" "$(rc "$tmp/manifest_setup.json" "$tmp/r_set_ref.json" "$tmp/artifacts.json")"
mk_setup "$tmp/r_set_badref.json" "pass" ', "setupReadBackRef": "nope"'
assert_eq "setup read-back ref missing from bundle -> exit 1" "1" "$(rc "$tmp/manifest_setup.json" "$tmp/r_set_badref.json" "$tmp/artifacts.json")"
mk_setup "$tmp/r_set_fail.json" "fail" ''
assert_eq "setup item that fails needs no read-back -> exit 0" "0" "$(rc "$tmp/manifest_setup.json" "$tmp/r_set_fail.json" "$tmp/artifacts.json")"

assert_eq "missing manifest json -> exit 1" "1" "$(rc "$tmp/nope_manifest.json" "$tmp/report_good.json" "$tmp/artifacts.json")"
assert_eq "missing report json -> exit 1" "1" "$(rc "$tmp/manifest_good.json" "$tmp/nope_report.json" "$tmp/artifacts.json")"
assert_eq "missing artifacts index -> exit 1" "1" "$(rc "$tmp/manifest_good.json" "$tmp/report_good.json" "$tmp/nope_artifacts.json")"

# how a critical item was confirmed
how() { # <description> <expected rc> <text in the output> <python edit of the reexecution row>
  python3 -I - "$tmp" "$4" <<'PY'
import json, sys
r = json.load(open(sys.argv[1] + '/report_good.json')); row = r['independentReexecution'][0]
exec(sys.argv[2]); json.dump(r, open(sys.argv[1] + '/report_how.json', 'w'))
PY
  local out rc; out="$(bash "$VE" "$tmp/manifest_good.json" "$tmp/report_how.json" "$tmp/artifacts.json" 2>&1)"; rc=$?
  assert_eq "$1" "$2 yes" "$rc $(grep -qF -- "$3" <<< "$out" && echo yes || echo "no: $out")"
}
how "blind repeat is counted as blind" 0 "CRITICAL: 1 blind" "row['how']='blind'"
how "another way is counted apart" 0 "CRITICAL: 1 another way" "row.update(how='other', note='recon measured it before the run')"
how "an older report without the field passes" 0 "CRITICAL: 1 kind not stated" ""
how "a green acceptance test is counted too" 0 "CRITICAL: 1 by a green test" "r['results'][0]['acceptanceTestEquivalent']=True"
how "another way without a note" 1 "without a note" "row['how']='other'"
how "another way by the item's own artifact" 1 "read twice" "row.update(how='other', note='x', artifactRefs=['api-R1-1'])"
how "unknown kind" 1 "must be blind or other" "row['how']='sort of'"

rm -rf "$tmp"
echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
