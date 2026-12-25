#!/usr/bin/env bash
# Stand gate — the results of this round came from one known build, through logins that worked.
# Structural: reads the records made by verify-deploy.sh / auth-probe.sh (<bundle>/gates/stand.json)
# plus the sidecars; it never touches the network. Fails closed unless, for the current round:
#   build  - each service has an OK start check and, last, an OK end check on the same build, made after
#            the last captured artifact;
#          - a service started with an image id ends with the same one: a rebuilt image is another build
#            even on the same commit;
#          - if the build changed after the start: report.json `buildChange` accounts for every passing
#            item — in `rerunItemIds` (with an artifact captured on the new build) or in `unaffected`
#            [{itemId, reason}];
#   login  - every manifest item names its `authRole` (a name, a list of names, or "none" = anonymous) and
#            each one has an OK start probe (a login only `blocked` items need isn't asked for: nothing ran as it);
#          - passing `api-response` rows carry `httpStatus` (number or list; for an item with several logins
#            an object {role: number or list}), and one role's codes aren't ALL
#            4xx — a dead login passes every "must be refused" item. A role that is only ever refused by
#            design needs an OK end probe made after the last artifact;
#   order  - both start checks come before the evidence they vouch for: an artifact cited by a passing row
#            and captured earlier proves nothing about the build or login it ran on. An output saved to a file
#            and registered later counts from when the file was written (`producedAt`, set by capture.sh);
#   base   - an artifact marked `base` (capture.sh --base <commit>) shows a build without the change: it dates
#            nothing here, but its commit can't be the tested build, and a pass needs evidence besides it;
#   off    - an artifact marked `offStand` (CI, git, production reads) dates nothing either. Its command can't name
#            the stand's address, and an item that runs under a login can't pass on such artifacts alone.
#
# Usage: verify-stand.sh <run-state.json> [--before-report]
# Output: STAND-OK (exit 0) or a list of violations (exit 1).
# --before-report: the same build, login and order checks without report.json, while a re-run is still cheap. An item's
#   evidence is the artifacts whose id names it (A1-R1, blind-A1); an item fails when all of it is too early. What can't
#   be decided from the ids is a CHECK line. Prints STAND-READY (exit 0) — not STAND-OK, the gate itself needs the report.
set -uo pipefail

usage="usage: verify-stand.sh <run-state.json> [--before-report]"
state="${1:?$usage}"; pre="${2:-}"
case "$pre" in ""|--before-report) ;; *) echo "$usage" >&2; exit 2 ;; esac
[ -f "$state" ] || { echo "STATE-MISSING: $state"; exit 1; }

python3 -I - "$state" "$pre" <<'PY'
import datetime, json, os, re, sys

def load(path, what):
    try:
        with open(path, encoding='utf-8') as f:
            return json.load(f)
    except (OSError, TypeError, ValueError) as e:
        print(f'FAIL: {what} is missing or unreadable ({path or "not declared"}): {e.__class__.__name__}')
        raise SystemExit(1)

state, pre = load(sys.argv[1], 'run-state'), bool(sys.argv[2])
stand = load(state.get('stand'), 'stand.json — run verify-deploy.sh / auth-probe.sh with --bundle')
manifest = load(state.get('manifestJson'), 'manifest.json')
if not pre and not os.path.exists(state.get('reportJson') or ''):
    print('NOTE: there is no report yet — before it, run this with --before-report')
report = {} if pre else load(state.get('reportJson'), 'report.json')
artifacts = load(state.get('artifactsIndexJson'), 'artifacts.json').get('artifacts') or []
rnd = str(state.get('currentRound') or '')
fails = []

# producedAt: capture.sh saved an output made earlier — it proves what the stand did then, not at the copy
captured = {str(a.get('id')): a.get('producedAt') or a.get('capturedAt') or '' for a in artifacts if not a.get('base') and not a.get('offStand')}
off_refs = {str(a.get('id')) for a in artifacts if a.get('offStand')}
base_refs = {str(a.get('id')): str(a['base']) for a in artifacts if a.get('base')}
last_capture = max(captured.values(), default='')
items = {str(i.get('id')): i for i in manifest.get('items') or []}
passed, blocked = {}, set()
for r in report.get('results') or []:
    if str(r.get('round') or rnd) != rnd:
        continue   # carried over from an earlier round, which had its own checks
    iid = str(r.get('itemId'))
    passed.pop(iid, None); blocked.discard(iid)
    if str(r.get('result', '')).strip().lower().startswith('blocked'):
        blocked.add(iid)
    if str(r.get('result', '')).strip().lower() == 'pass':
        passed[iid] = r

def names(ids, ref):
    """The item an artifact id names: A1-R1, blind-A1, A1b-R1. The round mark isn't an item called R1, unless it comes first."""
    found = [(m.start(), -len(i), i) for i in ids for m in [re.search(rf'(?:^|(?<=[-_.])){re.escape(i)}[a-z]?(?=[-_.]|$)', ref)]
             if m and not (m.start() and re.fullmatch(r'R\d+', i))]
    return min(found)[2] if found else None

named = {}   # --before-report: artifact id -> the item its id names
if pre:
    begun = state.get('roundStartedAt')
    since = datetime.datetime.fromtimestamp(begun, datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ') if begun else ''
    captured = {k: v for k, v in captured.items() if v >= since}   # an earlier round had its own checks
    named = {ref: iid for ref in captured for iid in [names(items, ref)] if iid}
    for ref, iid in named.items():
        passed.setdefault(iid, {'artifactRefs': []})['artifactRefs'].append(ref)

def refs_of(row):
    return [str(r) for r in list(row.get('artifactRefs') or []) + ([row['artifactRef']] if row.get('artifactRef') else [])]

def captured_before(iids, moment):
    """Passing items citing evidence captured before `moment`."""
    # before the report nobody has chosen the evidence yet: one artifact in time is enough
    enough = all if pre else any
    return [i for i in iids if i in passed and refs_of(passed[i]) and enough(captured.get(r) and captured[r] < moment for r in refs_of(passed[i]))]

# --- base-build evidence ---
tested = {str(r.get('build')) for r in stand.get('deploy') or [] if r.get('round') == rnd and r.get('status') == 'ok' and r.get('build')}
for ref, commit in base_refs.items():
    if any(commit.startswith(b) or b.startswith(commit) for b in tested):
        fails.append(f'artifact {ref}: marked as the base build {commit}, but that is the tested build')
for iid, row in passed.items():
    refs = refs_of(row)
    if refs and all(r in base_refs for r in refs):
        fails.append(f'item {iid}: passes only on base-build evidence ({", ".join(refs)}) — cite an artifact from the tested build')

# --- evidence that isn't from the stand ---
address = str(state.get('standAddress') or '')
for a in artifacts:
    if a.get('offStand') and address and address in str(a.get('command') or ''):
        fails.append(f'artifact {a.get("id")}: marked --off-stand, but its command goes to the stand ({address})')
for iid, row in passed.items():
    raw = items.get(iid, {}).get('authRole')
    logins = [n for n in (raw if isinstance(raw, list) else [raw]) if str(n or '').strip().lower() not in ('', 'none')]
    refs = refs_of(row)
    if logins and refs and all(r in off_refs for r in refs):
        fails.append(f'item {iid}: runs as {", ".join(map(str, logins))}, but passes only on evidence marked --off-stand')

# --- build ---
def other_image(a, b):
    return bool(a.get('image') and b.get('image') and a['image'] != b['image'])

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
    early = captured_before(items, first.get('checkedAt', ''))
    if early:
        fails.append(f'service {name}: evidence captured before the first OK start check — re-run after it: {", ".join(early)}')
    if end.get('phase') != 'end' or end.get('status') != 'ok':
        fails.append(f'service {name}: the last check is {end.get("phase")}/{end.get("status")} — the round must close with an OK end check')
    elif end.get('build') != start.get('build'):
        fails.append(f'service {name}: started on build {start.get("build")}, ended on {end.get("build")}')
    elif start.get('image') and not end.get('image'):
        fails.append(f'service {name}: the start check recorded the image, the end check didn\'t — repeat it with --image')
    elif other_image(end, start):
        fails.append(f'service {name}: started on image {start.get("image")}, ended on {end.get("image")}')
    elif end.get('checkedAt', '') < last_capture:
        fails.append(f'service {name}: evidence was captured after the end check ({last_capture}) — repeat the end check')
    if any(r.get('status') == 'mismatch' or (r.get('status') == 'ok' and (r.get('build') != first.get('build') or other_image(r, first)))
           for r in recs[starts[0]:]):
        restarted_at = max(restarted_at, start.get('checkedAt', ''))
        if start is first:
            fails.append(f'service {name}: the build changed after the start and no new start check was made')

if restarted_at:
    change = report.get('buildChange') or {}
    rerun = {str(i) for i in change.get('rerunItemIds') or []}
    unaffected = {str(u.get('itemId')): str(u.get('reason') or '').strip() for u in change.get('unaffected') or []}
    for iid, row in passed.items() if not pre else []:
        if iid in rerun:
            if not any(captured.get(ref, '') >= restarted_at for ref in refs_of(row)):
                fails.append(f'item {iid}: marked re-run after the build change, but no artifact was captured on the new build')
        elif not unaffected.get(iid):
            fails.append(f'item {iid}: the build changed during the round — re-run it or list it in buildChange.unaffected with a reason')

# --- login ---
probes = [r for r in stand.get('auth') or [] if r.get('round') == rnd]
roles, proven, idle = {}, {}, []
for iid, item in items.items():
    raw = item.get('authRole')
    names = [str(n or '').strip() for n in (raw if isinstance(raw, list) else [raw])]
    if not names or not all(names):
        fails.append(f'item {iid}: no authRole in manifest.json (the login it runs as, or "none")')
        continue
    item['_roles'] = [n for n in dict.fromkeys(names) if n.lower() != 'none']
    for role in item['_roles'] if iid not in blocked else []:
        roles.setdefault(role, []).append(iid)
for role, ids in roles.items():
    start = [p for p in probes if p.get('role') == role and p.get('phase') == 'start']
    if pre and not any(i in passed for i in ids) and not any(p.get('status') == 'ok' for p in start):
        idle.append(role)   # its items may all be blocked: the report will tell
    elif not start or start[-1].get('status') != 'ok':
        fails.append(f'role {role}: no OK login probe for round {rnd} — auth-probe.sh --role {role}')
    good = [p.get('checkedAt', '') for p in start if p.get('status') == 'ok']
    if good:
        proven[role] = good[0]
    early = captured_before(ids, good[0]) if good else []
    if early:
        fails.append(f'role {role}: evidence captured before the login was proven — re-run after the probe{" (the new artifact id starts with the item id)" if pre else ""}: {", ".join(early)}')
    codes, missing = [], []
    for iid in ids:
        row = passed.get(iid)
        if not row or row.get('evidenceType') != 'api-response':
            continue
        raw = row.get('httpStatus')
        if isinstance(raw, dict):
            raw = raw.get(role)
        elif len(items[iid]['_roles']) > 1:
            raw = None   # one flat list would let a dead login hide behind a healthy one
        got = [c for c in (raw if isinstance(raw, list) else [raw]) if isinstance(c, int) and not isinstance(c, bool)]
        if got:
            codes += got
        else:
            missing.append(iid)
    if missing:
        fails.append(f'role {role}: api-response pass without httpStatus for this login: {", ".join(missing)}')
    if codes and all(400 <= c < 500 for c in codes):
        alive = any(p.get('role') == role and p.get('phase') == 'end' and p.get('status') == 'ok'
                    and p.get('checkedAt', '') >= last_capture for p in probes)
        if not alive:
            fails.append(f'role {role}: every passing API answer is 4xx ({", ".join(map(str, sorted(set(codes))))}) — a dead login looks the same; '
                         'prove it is alive with auth-probe.sh --phase end, or re-run the items')

if pre:
    if idle:
        print(f'CHECK: no OK login probe for {", ".join(idle)} and no artifact names an item of it — fine only if all its items are blocked')
    groups = {}
    for ref, at in captured.items():
        late = [r for r, moment in proven.items() if at < moment and (ref not in named or r in items[named[ref]].get('_roles', []))]
        if late:
            groups.setdefault(', '.join(late), []).append(ref)
    for late, refs in groups.items():
        print(f'CHECK: captured before the login was proven ({late}): {", ".join(refs)} — can\'t carry a pass of an item that runs as it; cite a later artifact or re-run the item now')
if fails:
    for f in fails:
        print('FAIL: ' + f)
    print(f'---\n{len(fails)} stand violation(s) — the results are not tied to one build and a working login')
    raise SystemExit(1)
if pre:
    print('STAND-READY: build and logins are in order; read the CHECK lines, if any, then start the report')
    raise SystemExit(0)
builds = ', '.join(f'{n}={r[-1].get("build")}' for n, r in services.items())
print(f'STAND-OK: round {rnd} on one build ({builds}); logins proven: {", ".join(roles) or "none needed"}')
PY
