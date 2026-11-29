#!/usr/bin/env bash
# Automation gate for the autotest-bridge skill — structural, fail-closed.
# A generated test is worth committing only if it ran against staging and passed (green) AND was shown
# able to fail (red: the same test with its key expectation broken went red). A test that was never run,
# or can't fail, is a change detector at best and false confidence at worst.
#
# Checks <automation.json> against the candidate set computed by autotest-candidates.sh:
#   - every CANDIDATE item has a decision: automatable = yes | partial | no;
#   - an EXCLUDED item (flaky, open failure, code-read/mock-ui only, …) is not automated;
#   - yes/partial: testPath, greenRunRef and redRunRef (two different artifacts in the bundle), redHow
#     (what was broken to see it fail) and redKind (sabotaged-response / rejected-input /
#     broken-expectation); partial also partialManual (what stays manual);
#   - no: reason from the closed set below + manualCheck (the check stays in the manual checklist);
#   - suiteImpact is present (a list, may be empty when there is no suite yet); each entry
#     impact = will-break | may-break | safe, and will-break carries the fix.
#
# Usage: verify-autotests.sh <manifest.json> <report.json> <automation.json> <artifacts.json>
# Output: AUTOTEST-OK (exit 0) or the violations (exit 1).
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
usage="usage: verify-autotests.sh <manifest.json> <report.json> <automation.json> <artifacts.json>"
manifest_json="${1:?$usage}"; report_json="${2:?$usage}"; automation_json="${3:?$usage}"; artifacts_json="${4:?$usage}"
for f in "$manifest_json" "$report_json" "$automation_json" "$artifacts_json"; do
  [ -f "$f" ] || { echo "MISSING: $f"; exit 1; }
done

candidates="$("$here/autotest-candidates.sh" "$manifest_json" "$report_json")" || { echo "FAIL: autotest-candidates.sh failed"; exit 1; }

python3 -I - "$automation_json" "$artifacts_json" <<'PY' "$candidates"
import json, sys
from pathlib import Path

automation = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
artifacts = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
art_ids = {a.get("id") for a in artifacts.get("artifacts", []) if a.get("id")}
cand, excl = {}, {}
for line in sys.argv[3].splitlines():
    parts = line.split("\t")
    if len(parts) == 3:
        (cand if parts[0] == "CANDIDATE" else excl)[parts[1]] = parts[2]

NO_REASONS = {
    "external-sandbox",       # needs a real third-party sandbox (payment provider, game engine)
    "real-money",             # only provable with a real charge/payout
    "sms-otp",                # needs a real SMS / OTP / email inbox
    "third-party-auth",       # OAuth / Apple ID / Telegram login with no test bypass
    "visual-only",            # the claim is how it looks, not what the API/DOM returns
    "manual-only-action",     # a step with no API or scriptable UI (manual admin approval)
    "timing-nondeterministic",  # scheduler/cron/queue timing with no way to trigger it
    "no-stable-oracle",       # the expected value changes run to run (live rates, ranking)
}
# How the test was shown able to fail, strongest first: the system's output corrupted under an unchanged
# assertion; an input the rule must reject; the expected value broken in the test (proves only that the
# assertion runs — not that it is specific enough).
RED_KINDS = ("sabotaged-response", "rejected-input", "broken-expectation")
violations = []
fail = violations.append
seen = set()
for e in automation.get("items", []):
    iid = str(e.get("itemId", "")).strip()
    seen.add(iid)
    if iid in excl:
        fail(f"item {iid} is not an automation candidate ({excl[iid]}) — it can't be automated in this run")
        continue
    if iid not in cand:
        fail(f"item {iid} is not in the manifest")
        continue
    label = str(e.get("automatable", "")).strip().lower()
    if label in ("yes", "partial"):
        for k in ("testPath", "greenRunRef", "redRunRef", "redHow", "redKind"):
            if not str(e.get(k, "")).strip():
                fail(f"item {iid} ({label}) has no {k}")
        g, r = str(e.get("greenRunRef", "")).strip(), str(e.get("redRunRef", "")).strip()
        for k, ref in (("greenRunRef", g), ("redRunRef", r)):
            if ref and ref not in art_ids:
                fail(f"item {iid} {k} '{ref}' is not in the bundle's artifacts")
        if g and g == r:
            fail(f"item {iid} green and red runs are the same artifact — a test must be shown passing AND failing")
        rk = str(e.get("redKind", "")).strip().lower()
        if rk and rk not in RED_KINDS:
            fail(f"item {iid} redKind '{rk}' — use {'/'.join(RED_KINDS)}")
        if label == "partial" and not str(e.get("partialManual", "")).strip():
            fail(f"item {iid} is partial but doesn't say what stays manual (partialManual)")
    elif label == "no":
        reason = str(e.get("reason", "")).strip().lower()
        if reason not in NO_REASONS:
            fail(f"item {iid} not automatable for '{reason}' — use one of {'/'.join(sorted(NO_REASONS))}")
        if not str(e.get("manualCheck", "")).strip():
            fail(f"item {iid} not automatable but has no manualCheck (it stays in the manual checklist)")
    else:
        fail(f"item {iid} automatable='{label}' — use yes / partial / no")
for iid, why in cand.items():
    if iid not in seen:
        fail(f"candidate item {iid} ({why}) has no automation decision")

impact = automation.get("suiteImpact")
if not isinstance(impact, list):
    fail("suiteImpact missing — list each existing test the change touches (will-break / may-break / safe), or [] when there is no suite yet")
else:
    for e in impact:
        kind = str(e.get("impact", "")).strip().lower()
        where = e.get("path", "?")
        if kind not in ("will-break", "may-break", "safe"):
            fail(f"suiteImpact {where}: impact '{kind}' — use will-break / may-break / safe")
        elif kind == "will-break" and not str(e.get("fix", "")).strip():
            fail(f"suiteImpact {where}: will-break with no fix")

if violations:
    for v in violations:
        print(f"FAIL: {v}")
    print("---")
    print(f"{len(violations)} automation violation(s) — the generated suite isn't proven")
    raise SystemExit(1)
n_tests = sum(1 for e in automation.get("items", []) if str(e.get("automatable", "")).lower() in ("yes", "partial"))
print(f"AUTOTEST-OK: {len(cand)} candidate(s) decided; {n_tests} test(s) proven green and red on staging; suite impact recorded")
PY
