#!/usr/bin/env bash
# Stand gate — the results of this round came from one known build, through logins that worked.
# Structural: reads the records made by verify-deploy.sh / auth-probe.sh (<bundle>/gates/stand.json)
# plus the sidecars; it never touches the network. Fails closed unless, for the current round:
#   build  - each service has an OK start check and, last, an OK end check on the same build, made after
#            the last captured artifact;
#          - if the build changed after the start: report.json `buildChange` accounts for every passing
#            item — in `rerunItemIds` (with an artifact captured on the new build) or in `unaffected`
#            [{itemId, reason}];
#   login  - every manifest item names an `authRole` ("none" = anonymous) and each role has an OK start probe;
#          - passing `api-response` rows of a role carry `httpStatus` (number or list), and they aren't ALL
#            4xx — a dead login passes every "must be refused" item. A role that is only ever refused by
#            design needs an OK end probe made after the last artifact.
#
# Usage: verify-stand.sh <run-state.json>
# Output: STAND-OK (exit 0) or a list of violations (exit 1).
set -uo pipefail

state="${1:?usage: verify-stand.sh <run-state.json>}"
[ -f "$state" ] || { echo "STATE-MISSING: $state"; exit 1; }

python3 -I - "$state" <<'PY'
import json, sys

def load(path, what):
    try:
        with open(path, encoding='utf-8') as f:
            return json.load(f)
    except (OSError, TypeError, ValueError) as e:
        print(f'FAIL: {what} is missing or unreadable ({path or "not declared"}): {e.__class__.__name__}')
        raise SystemExit(1)

state = load(sys.argv[1], 'run-state')
stand = load(state.get('stand'), 'stand.json — run verify-deploy.sh / auth-probe.sh with --bundle')
manifest = load(state.get('manifestJson'), 'manifest.json')
report = load(state.get('reportJson'), 'report.json')
artifacts = load(state.get('artifactsIndexJson'), 'artifacts.json').get('artifacts') or []
rnd = str(state.get('currentRound') or '')
fails = []

captured = {str(a.get('id')): a.get('capturedAt') or '' for a in artifacts}
last_capture = max(captured.values(), default='')
items = {str(i.get('id')): i for i in manifest.get('items') or []}
passed = {}
for r in report.get('results') or []:
    if str(r.get('round') or rnd) != rnd:
        continue   # carried over from an earlier round, which had its own checks
    iid = str(r.get('itemId'))
    passed.pop(iid, None)
    if str(r.get('result', '')).strip().lower() == 'pass':
        passed[iid] = r

# --- build ---
services = {}
for r in stand.get('deploy') or []:
    if r.get('round') == rnd:
        services.setdefault(r.get('service') or 'app', []).append(r)
if not services:
    fails.append(f'no deploy check recorded for round {rnd or "?"} — verify-deploy.sh … --bundle --phase start --round {rnd}')
restarted_at = ''
for name, recs in services.items():
    starts = [i for i, r in enumerate(recs) if r.get('phase') == 'start' and r.get('status') == 'ok']
    if not starts:
        fails.append(f'service {name}: no OK start check — the tested build is unknown')
        continue
    first, start, end = recs[starts[0]], recs[starts[-1]], recs[-1]
    if end.get('phase') != 'end' or end.get('status') != 'ok':
        fails.append(f'service {name}: the last check is {end.get("phase")}/{end.get("status")} — the round must close with an OK end check')
    elif end.get('build') != start.get('build'):
        fails.append(f'service {name}: started on build {start.get("build")}, ended on {end.get("build")}')
    elif end.get('checkedAt', '') < last_capture:
        fails.append(f'service {name}: evidence was captured after the end check ({last_capture}) — repeat the end check')
    if any(r.get('status') == 'mismatch' or (r.get('status') == 'ok' and r.get('build') != first.get('build'))
           for r in recs[starts[0]:]):
        restarted_at = max(restarted_at, start.get('checkedAt', ''))
        if start is first:
            fails.append(f'service {name}: the build changed after the start and no new start check was made')

if restarted_at:
    change = report.get('buildChange') or {}
    rerun = {str(i) for i in change.get('rerunItemIds') or []}
    unaffected = {str(u.get('itemId')): str(u.get('reason') or '').strip() for u in change.get('unaffected') or []}
    for iid, row in passed.items():
        if iid in rerun:
            refs = list(row.get('artifactRefs') or []) + ([row['artifactRef']] if row.get('artifactRef') else [])
            if not any(captured.get(str(ref), '') >= restarted_at for ref in refs):
                fails.append(f'item {iid}: marked re-run after the build change, but no artifact was captured on the new build')
        elif not unaffected.get(iid):
            fails.append(f'item {iid}: the build changed during the round — re-run it or list it in buildChange.unaffected with a reason')

# --- login ---
probes = [r for r in stand.get('auth') or [] if r.get('round') == rnd]
roles = {}
for iid, item in items.items():
    role = str(item.get('authRole') or '').strip()
    if not role:
        fails.append(f'item {iid}: no authRole in manifest.json (the role it runs as, or "none")')
    elif role.lower() != 'none':
        roles.setdefault(role, []).append(iid)
for role, ids in roles.items():
    start = [p for p in probes if p.get('role') == role and p.get('phase') == 'start']
    if not start or start[-1].get('status') != 'ok':
        fails.append(f'role {role}: no OK login probe for round {rnd} — auth-probe.sh --role {role}')
    codes, missing = [], []
    for iid in ids:
        row = passed.get(iid)
        if not row or row.get('evidenceType') != 'api-response':
            continue
        raw = row.get('httpStatus')
        got = [c for c in (raw if isinstance(raw, list) else [raw]) if isinstance(c, int) and not isinstance(c, bool)]
        if got:
            codes += got
        else:
            missing.append(iid)
    if missing:
        fails.append(f'role {role}: api-response pass without httpStatus: {", ".join(missing)}')
    if codes and all(400 <= c < 500 for c in codes):
        alive = any(p.get('role') == role and p.get('phase') == 'end' and p.get('status') == 'ok'
                    and p.get('checkedAt', '') >= last_capture for p in probes)
        if not alive:
            fails.append(f'role {role}: every passing API answer is 4xx ({", ".join(map(str, sorted(set(codes))))}) — a dead login looks the same; '
                         'prove it is alive with auth-probe.sh --phase end, or re-run the items')

if fails:
    for f in fails:
        print('FAIL: ' + f)
    print(f'---\n{len(fails)} stand violation(s) — the results are not tied to one build and a working login')
    raise SystemExit(1)
builds = ', '.join(f'{n}={r[-1].get("build")}' for n, r in services.items())
print(f'STAND-OK: round {rnd} on one build ({builds}); logins proven: {", ".join(roles) or "none needed"}')
PY
