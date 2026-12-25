#!/usr/bin/env bash
# Structured evidence gate for manifest/report JSON sidecars.
# Checks runtime AC evidence, critical-path corroboration, raw quotes, and artifact refs.
set -uo pipefail

manifest_json="${1:?usage: verify-evidence.sh <manifest.json> <report.json> <artifacts.json>}"
report_json="${2:?usage: verify-evidence.sh <manifest.json> <report.json> <artifacts.json>}"
artifacts_json="${3:?usage: verify-evidence.sh <manifest.json> <report.json> <artifacts.json>}"

[ -f "$manifest_json" ] || { echo "MANIFEST-JSON-MISSING: $manifest_json"; exit 1; }
[ -f "$report_json" ] || { echo "REPORT-JSON-MISSING: $report_json"; exit 1; }
[ -f "$artifacts_json" ] || { echo "ARTIFACTS-JSON-MISSING: $artifacts_json"; exit 1; }

python3 - <<'PY' "$manifest_json" "$report_json" "$artifacts_json"
import json
import sys
from pathlib import Path

manifest = json.loads(Path(sys.argv[1]).read_text(encoding='utf-8'))
report = json.loads(Path(sys.argv[2]).read_text(encoding='utf-8'))
artifacts = json.loads(Path(sys.argv[3]).read_text(encoding='utf-8'))

violations = []

def fail(msg: str) -> None:
    violations.append(msg)

def is_pass(v) -> bool:
    # A pass is a pass however it's spelled — 'pass', 'passed', 'PASS', ' ok '.
    # Keying the requirements on the exact string 'pass' let 'passed' skip every check.
    n = str(v or '').strip().lower()
    return n.startswith('pass') or n == 'ok'

def is_blocked(v) -> bool:
    return str(v or '').strip().lower().startswith('blocked')

# unreachable: needs someone/something outside QA's reach (name who can confirm);
# spec-question: the expected behaviour is undecided (a PO/author question);
# not-run: reachable, but time/env/tooling stopped the attempt (documented attempt).
BLOCKED_REASONS = {'unreachable', 'spec-question', 'not-run'}

artifact_ids = {a.get('id') for a in artifacts.get('artifacts', []) if a.get('id')}
results_by_item = {}
for row in report.get('results', []):
    item_id = str(row.get('itemId', '')).strip()
    if item_id:
      results_by_item.setdefault(item_id, []).append(row)

items = {str(item.get('id')): item for item in manifest.get('items', []) if item.get('id') is not None}
ac_defs = {str(ac.get('id')): ac for ac in manifest.get('acceptanceCriteria', []) if ac.get('id') is not None}
reexec_by_item = {}
for row in report.get('independentReexecution', []):
    item_id = str(row.get('itemId', '')).strip()
    if item_id:
        reexec_by_item.setdefault(item_id, []).append(row)

runtime_evidence = {'observed-data', 'api-response', 'log'}

for item_id, rows in results_by_item.items():
    for row in rows:
        if is_pass(row.get('result')) and row.get('evidenceType') in runtime_evidence and not str(row.get('rawQuote', '')).strip():
            fail(f"item {item_id} passes on runtime evidence but has no raw quote")
        for ref in row.get('artifactRefs', []) or []:
            if ref not in artifact_ids:
                fail(f"item {item_id} references missing artifact '{ref}'")

        # An absence claim ("X no longer happens") passes vacuously if X could never have happened in
        # that setup. The pass must carry the control run: same state with one value changed so X MUST
        # occur — a raw quote or an artifact. No control -> the absence was never shown to be meaningful.
        if is_pass(row.get('result')) and items.get(item_id, {}).get('absence'):
            ctl_ref = str(row.get('controlArtifactRef', '')).strip()
            if ctl_ref and ctl_ref not in artifact_ids:
                fail(f"item {item_id} control probe references missing artifact '{ctl_ref}'")
            elif not (str(row.get('controlQuote', '')).strip() or ctl_ref):
                fail(f"item {item_id} passes an absence claim without a control probe (controlQuote / controlArtifactRef where X does occur)")
        # A precondition built by the run (a bonus, a user, a flag) is only "ready" once it was re-read
        # and matched what was sent — servers silently clamp, default or drop fields. A pass resting on
        # an unverified setup is a pass on an assumed state.
        if is_pass(row.get('result')) and items.get(item_id, {}).get('setup'):
            rb_ref = str(row.get('setupReadBackRef', '')).strip()
            if rb_ref and rb_ref not in artifact_ids:
                fail(f"item {item_id} setup read-back references missing artifact '{rb_ref}'")
            elif not (str(row.get('setupReadBack', '')).strip() or rb_ref):
                fail(f"item {item_id} passes on a created precondition that was never read back (setupReadBack / setupReadBackRef)")
        # 'blocked' hides three different gaps with three different owners; the type must be named.
        if is_blocked(row.get('result')):
            reason = str(row.get('blockedReason', '')).strip().lower()
            if reason not in BLOCKED_REASONS:
                fail(f"item {item_id} is blocked without a typed blockedReason ({'/'.join(sorted(BLOCKED_REASONS))}), got '{reason}'")

for row in report.get('independentReexecution', []):
    item_id = str(row.get('itemId', '')).strip() or '?'
    for ref in row.get('artifactRefs', []) or []:
        if ref not in artifact_ids:
            fail(f"independent re-execution for item {item_id} references missing artifact '{ref}'")

for ac_row in report.get('acMatrix', []):
    ac_id = str(ac_row.get('acId', '')).strip()
    if not ac_id:
        continue
    ac = ac_defs.get(ac_id, {})
    kind = str(ac.get('kind', '')).strip().lower()
    status = str(ac_row.get('status', '')).strip().lower()
    covering = [str(x) for x in (ac_row.get('coveringItemIds') or [])]
    if kind != 'runtime' or not is_pass(status):
        continue

    evidence_rows = []
    for item_id in covering:
        evidence_rows.extend(results_by_item.get(item_id, []))

    if not evidence_rows:
        fail(f"runtime AC {ac_id} passes but has no covering item results")
        continue

    runtime_rows = [row for row in evidence_rows if is_pass(row.get('result')) and row.get('evidenceType') in runtime_evidence]
    if not runtime_rows:
        fail(f"runtime AC {ac_id} passes without observed/api/log evidence")
        continue

    if not any(str(row.get('rawQuote', '')).strip() for row in runtime_rows):
        fail(f"runtime AC {ac_id} passes without a raw quote on runtime evidence")

confirmed = {'blind': 0, 'other': 0, 'test': 0, '': 0}
for item_id, item in items.items():
    if not item.get('criticalPath'):
        continue
    rows = [row for row in results_by_item.get(item_id, []) if is_pass(row.get('result'))]
    if not rows:
        continue
    # acceptanceTestEquivalent is a self-asserted escape hatch from independent corroboration.
    # Honor it ONLY when backed by a real artifact (a black-box test run in the index) or an
    # explicit acceptanceTestRef — otherwise a bare `true` would silently drop corroboration.
    ate_rows = [row for row in rows if row.get('acceptanceTestEquivalent')]
    if ate_rows:
        backed = any(
            str(row.get('acceptanceTestRef', '')).strip()
            or any(ref in artifact_ids for ref in (row.get('artifactRefs') or []))
            for row in ate_rows
        )
        if backed:
            confirmed['test'] += 1
            continue
        fail(f"critical-path item {item_id} claims acceptanceTestEquivalent but no backing artifact/acceptanceTestRef — a self-asserted flag cannot bypass corroboration")
        continue
    corroborated = False
    own = {ref for row in rows for ref in list(row.get('artifactRefs') or []) + ([row['artifactRef']] if row.get('artifactRef') else [])}
    for row in reexec_by_item.get(item_id, []):
        status = str(row.get('status', '')).strip().lower()
        if status in {'agree', 'corroborated', 'pass'}:
            corroborated = True
            # how: 'blind' = repeated by an agent that hadn't seen the results; 'other' = confirmed some other way.
            # An absent `how` (reports written before the field existed) is counted, not refused.
            how = str(row.get('how') or '').strip().lower()
            if how not in ('', 'blind', 'other'):
                fail(f"critical-path item {item_id}: corroboration `how` must be blind or other, got '{how}'")
            elif how == 'other':
                if not str(row.get('note') or '').strip():
                    fail(f"critical-path item {item_id}: confirmed another way without a note saying what was compared")
                if not set(row.get('artifactRefs') or []) - own:
                    fail(f"critical-path item {item_id}: confirmed another way by the same artifact its own pass cites — one output read twice is not a second observation")
            if how in ('', 'blind', 'other'):
                confirmed[how] += 1
            break
    if not corroborated:
        fail(f"critical-path item {item_id} passes without independent corroboration")

if violations:
    for msg in violations:
        print(f"FAIL: {msg}")
    print('---')
    print(f"{len(violations)} evidence violation(s) — structured evidence gate is red")
    raise SystemExit(1)

kinds = [f'{n} {label}' for n, label in ((confirmed['blind'], 'blind'), (confirmed['other'], 'another way'), (confirmed['test'], 'by a green test'), (confirmed[''], 'kind not stated')) if n]
print('CRITICAL: ' + (', '.join(kinds) or 'none re-run'))
print('EVIDENCE-OK: runtime ACs have real evidence, critical path corroborated, absence claims control-probed, setups read back, blocked items typed, artifact refs valid')
PY
