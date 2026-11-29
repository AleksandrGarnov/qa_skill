#!/usr/bin/env bash
# Self-contained tests for verify-autotests.sh (automation sidecar: every candidate decided, every
# written test proven green AND red on staging, every manual one says what stays manual).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VA="$SCRIPT_DIR/verify-autotests.sh"
pass=0; fail=0
assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
rc() { "$VA" "$tmp/manifest.json" "$tmp/report.json" "$1" "$tmp/artifacts.json" >/dev/null 2>&1; echo "$?"; }

cat > "$tmp/manifest.json" <<'JSON'
{"schemaVersion": 1, "items": [{"id": "1"}, {"id": "2"}, {"id": "3"}]}
JSON
# 1 and 2 are candidates; 3 passed on code-read only -> excluded
cat > "$tmp/report.json" <<'JSON'
{"schemaVersion": 1, "results": [
  {"itemId": "1", "result": "pass", "evidenceType": "api-response", "round": "R1", "rawQuote": "200"},
  {"itemId": "2", "result": "pass", "evidenceType": "observed-data", "round": "R1", "rawQuote": "sms sent"},
  {"itemId": "3", "result": "pass", "evidenceType": "code-read", "round": "R1", "rawQuote": "ok"}
]}
JSON
cat > "$tmp/artifacts.json" <<'JSON'
{"artifacts": [{"id": "green-1", "path": "a"}, {"id": "red-1", "path": "b"}]}
JSON

# $1 = file, $2 = entry for item 1, $3 = entry for item 2, $4 = suiteImpact JSON
mk() {
  printf '{"schemaVersion": 1, "acceptanceRepo": "/repo", "baseUrl": "https://staging.example", "build": "abc123", "items": [%s, %s], "suiteImpact": %s}\n' "$2" "$3" "$4" > "$1"
}
YES='{"itemId": "1", "automatable": "yes", "testPath": "tests/api/pay-1.spec.ts", "greenRunRef": "green-1", "redRunRef": "red-1", "redHow": "refund over the cap sent -> test failed on 200", "redKind": "rejected-input"}'
NO='{"itemId": "2", "automatable": "no", "reason": "sms-otp", "manualCheck": "receive the OTP on the test phone"}'
SAFE='[{"path": "tests/api/wallet.spec.ts", "impact": "safe"}]'

mk "$tmp/ok.json" "$YES" "$NO" "$SAFE"
assert_eq "yes proven green+red, no with reason+manual -> exit 0" "0" "$(rc "$tmp/ok.json")"
mk "$tmp/empty_impact.json" "$YES" "$NO" '[]'
assert_eq "empty suiteImpact list (no existing suite) -> exit 0" "0" "$(rc "$tmp/empty_impact.json")"

printf '{"schemaVersion": 1, "items": [%s], "suiteImpact": []}\n' "$YES" > "$tmp/missing_cand.json"
assert_eq "a candidate with no decision -> exit 1" "1" "$(rc "$tmp/missing_cand.json")"

mk "$tmp/no_red.json" '{"itemId": "1", "automatable": "yes", "testPath": "t.spec.ts", "greenRunRef": "green-1", "redHow": "x", "redKind": "broken-expectation"}' "$NO" "$SAFE"
assert_eq "test without a red run -> exit 1" "1" "$(rc "$tmp/no_red.json")"
mk "$tmp/same_run.json" '{"itemId": "1", "automatable": "yes", "testPath": "t.spec.ts", "greenRunRef": "green-1", "redRunRef": "green-1", "redHow": "x", "redKind": "broken-expectation"}' "$NO" "$SAFE"
assert_eq "green and red are the same run -> exit 1" "1" "$(rc "$tmp/same_run.json")"
mk "$tmp/bad_ref.json" '{"itemId": "1", "automatable": "yes", "testPath": "t.spec.ts", "greenRunRef": "green-1", "redRunRef": "nope", "redHow": "x", "redKind": "broken-expectation"}' "$NO" "$SAFE"
assert_eq "red run not in the bundle -> exit 1" "1" "$(rc "$tmp/bad_ref.json")"
mk "$tmp/no_redhow.json" '{"itemId": "1", "automatable": "yes", "testPath": "t.spec.ts", "greenRunRef": "green-1", "redRunRef": "red-1"}' "$NO" "$SAFE"
assert_eq "red run without what was broken -> exit 1" "1" "$(rc "$tmp/no_redhow.json")"
mk "$tmp/no_redkind.json" '{"itemId": "1", "automatable": "yes", "testPath": "t.spec.ts", "greenRunRef": "green-1", "redRunRef": "red-1", "redHow": "x"}' "$NO" "$SAFE"
assert_eq "red run without redKind -> exit 1" "1" "$(rc "$tmp/no_redkind.json")"
mk "$tmp/bad_redkind.json" '{"itemId": "1", "automatable": "yes", "testPath": "t.spec.ts", "greenRunRef": "green-1", "redRunRef": "red-1", "redHow": "x", "redKind": "vibes"}' "$NO" "$SAFE"
assert_eq "unknown redKind -> exit 1" "1" "$(rc "$tmp/bad_redkind.json")"
mk "$tmp/sabotage.json" '{"itemId": "1", "automatable": "yes", "testPath": "t.spec.ts", "greenRunRef": "green-1", "redRunRef": "red-1", "redHow": "page.route dropped the result row; test.fail()", "redKind": "Sabotaged-Response"}' "$NO" "$SAFE"
assert_eq "sabotaged-response (case-insensitive) -> exit 0" "0" "$(rc "$tmp/sabotage.json")"
mk "$tmp/no_path.json" '{"itemId": "1", "automatable": "yes", "greenRunRef": "green-1", "redRunRef": "red-1", "redHow": "x", "redKind": "broken-expectation"}' "$NO" "$SAFE"
assert_eq "yes without testPath -> exit 1" "1" "$(rc "$tmp/no_path.json")"
mk "$tmp/partial_nomanual.json" '{"itemId": "1", "automatable": "partial", "testPath": "t.spec.ts", "greenRunRef": "green-1", "redRunRef": "red-1", "redHow": "x", "redKind": "broken-expectation"}' "$NO" "$SAFE"
assert_eq "partial without the manual part -> exit 1" "1" "$(rc "$tmp/partial_nomanual.json")"
mk "$tmp/partial_ok.json" '{"itemId": "1", "automatable": "partial", "partialManual": "push notification text checked by hand", "testPath": "t.spec.ts", "greenRunRef": "green-1", "redRunRef": "red-1", "redHow": "x", "redKind": "broken-expectation"}' "$NO" "$SAFE"
assert_eq "partial with the manual part -> exit 0" "0" "$(rc "$tmp/partial_ok.json")"

mk "$tmp/no_badreason.json" "$YES" '{"itemId": "2", "automatable": "no", "reason": "too hard", "manualCheck": "x"}' "$SAFE"
assert_eq "no with a reason outside the closed set -> exit 1" "1" "$(rc "$tmp/no_badreason.json")"
mk "$tmp/no_nomanual.json" "$YES" '{"itemId": "2", "automatable": "no", "reason": "sms-otp"}' "$SAFE"
assert_eq "no without manualCheck -> exit 1" "1" "$(rc "$tmp/no_nomanual.json")"
mk "$tmp/bad_label.json" "$YES" '{"itemId": "2", "automatable": "maybe"}' "$SAFE"
assert_eq "unknown automatable label -> exit 1" "1" "$(rc "$tmp/bad_label.json")"

mk "$tmp/excluded.json" "$YES" "$NO" "$SAFE"
python3 - "$tmp/excluded.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d["items"].append({"itemId": "3", "automatable": "yes", "testPath": "t3.spec.ts", "greenRunRef": "green-1", "redRunRef": "red-1", "redHow": "x", "redKind": "broken-expectation"})
json.dump(d, open(p, "w"))
PY
assert_eq "automating an excluded (code-read) item -> exit 1" "1" "$(rc "$tmp/excluded.json")"

mk "$tmp/willbreak_nofix.json" "$YES" "$NO" '[{"path": "tests/api/w.spec.ts:12", "impact": "will-break"}]'
assert_eq "will-break without a fix -> exit 1" "1" "$(rc "$tmp/willbreak_nofix.json")"
mk "$tmp/willbreak_fix.json" "$YES" "$NO" '[{"path": "tests/api/w.spec.ts:12", "impact": "will-break", "fix": "expect 409 not 400 (refund cap)"}]'
assert_eq "will-break with a fix -> exit 0" "0" "$(rc "$tmp/willbreak_fix.json")"
mk "$tmp/bad_impact.json" "$YES" "$NO" '[{"path": "w.spec.ts", "impact": "fine"}]'
assert_eq "unknown impact value -> exit 1" "1" "$(rc "$tmp/bad_impact.json")"
printf '{"schemaVersion": 1, "items": [%s, %s]}\n' "$YES" "$NO" > "$tmp/no_impact_key.json"
assert_eq "suiteImpact missing entirely -> exit 1" "1" "$(rc "$tmp/no_impact_key.json")"

assert_eq "missing automation json -> exit 1" "1" "$(rc "$tmp/nope.json")"

echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
