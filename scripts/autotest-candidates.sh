#!/usr/bin/env bash
# Which checklist items of a finished QA run are worth encoding as runnable acceptance tests.
# Deterministic, so the autotest-bridge skill can't cherry-pick: an item is a CANDIDATE only when its
# latest round PASSED on a runtime observation (observed-data / api-response / log) and it was never
# flaky. A fail-then-pass item is a regression candidate (the most valuable test: it pins a fixed bug).
# Everything else is EXCLUDED with the reason — listed, never silently dropped.
#
# Usage: autotest-candidates.sh <manifest.json> <report.json>
# Output: one TSV line per manifest item — CANDIDATE|EXCLUDED <tab> <itemId> <tab> <why> — then a summary.
set -uo pipefail

manifest_json="${1:?usage: autotest-candidates.sh <manifest.json> <report.json>}"
report_json="${2:?usage: autotest-candidates.sh <manifest.json> <report.json>}"
[ -f "$manifest_json" ] || { echo "MANIFEST-JSON-MISSING: $manifest_json"; exit 1; }
[ -f "$report_json" ] || { echo "REPORT-JSON-MISSING: $report_json"; exit 1; }

python3 -I - "$manifest_json" "$report_json" <<'PY'
import json, re, sys
from pathlib import Path

manifest = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
report = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
RUNTIME = {"observed-data", "api-response", "log"}

def round_no(r) -> int:
    m = re.search(r"\d+", str(r or ""))
    return int(m.group()) if m else 0

def bucket(v) -> str:
    n = str(v or "").strip().lower()
    return "pass" if n.startswith("pass") or n == "ok" else n.split()[0] if n else ""

rows = {}
for row in report.get("results", []):
    rows.setdefault(str(row.get("itemId", "")).strip(), []).append(row)

cand = excl = 0
for item in manifest.get("items", []):
    iid = str(item.get("id", "")).strip()
    if not iid:
        continue
    hist = sorted(rows.get(iid, []), key=lambda r: round_no(r.get("round")))
    if not hist:
        verdict, why = "EXCLUDED", "no result row"
    else:
        last = hist[-1]
        flaky = [r for r in hist if bucket(r.get("result")) == "flaky"]
        if flaky:
            verdict, why = "EXCLUDED", f"flaky in {flaky[0].get('round')} — stabilize before automating"
        elif bucket(last.get("result")) == "fail":
            verdict, why = "EXCLUDED", f"open failure in {last.get('round')} — automate after the fix is verified"
        elif bucket(last.get("result")) != "pass":
            verdict, why = "EXCLUDED", f"not passed ({bucket(last.get('result')) or 'empty'})"
        elif last.get("evidenceType") not in RUNTIME:
            verdict, why = "EXCLUDED", f"no runtime observation to encode ({last.get('evidenceType')})"
        else:
            failed = [r for r in hist[:-1] if bucket(r.get("result")) == "fail"]
            verdict = "CANDIDATE"
            why = (f"regression: failed in {failed[0].get('round')}, fixed in {last.get('round')}"
                   if failed else "stable pass")
    if verdict == "CANDIDATE":
        cand += 1
    else:
        excl += 1
    print(f"{verdict}\t{iid}\t{why}")
print(f"CANDIDATES: {cand} · EXCLUDED: {excl}")
PY
