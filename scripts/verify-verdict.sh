#!/usr/bin/env bash
# Verdict gate — what lowers a verdict to "GO with deferrals" must belong to this PR, and a corrected
# expectation must rest on proof from outside the PR.
#
# Why: a real run with no defect from its PR stayed at "GO with deferrals" for three rounds. What it deferred
# were two wrong expectations in the checklist and a release step.
#
# Reads report.json, manifest.json and artifacts.json named in the run-state. Structural: it checks that the
# records are complete and consistent, not that the reasoning in them is right.
#   bugs[]               — `origin`: pr | regression (worked, or worked better, without the PR) | pre-existing; pre-existing also `originProof` (how it was
#                          seen without the PR); `itemIds`: failed items it explains (needed under a GO). Fixed / withdrawn bugs are skipped.
#   deferrals[]          — {bugId | itemId, mitigation, owner, fixDate}; a bug may have `ticket` instead of owner
#                          and fixDate (whoever takes it from the board sets them). bugId: an open minor bug of
#                          origin pr; a major one is a NO-GO, fixed in the same task
#                          (a regression is a NO-GO, never deferred). itemId: a `blocked` item that isn't critical. "GO with deferrals" needs at
#                          least one; a clean GO has none, and no open bug of the PR may be left out.
#   releaseSteps[]       — {step, owner, when}; never affects the verdict.
#   expectedCorrections[]— {itemId, was, now, basis, source}. basis: base-build (artifactRefs from a build
#                          without the PR, or before it) | ticket | user. The PR's own code is not a basis.
#   unknownErrors[]      — {error, tried}: an error whose origin couldn't be established; doesn't affect the verdict, but the
#                          last line counts them, because the final message has to name them.
#   blocked spec-question — `askedUser`: when and what the user was asked. A question isn't parked in the report.
#
# Usage: verify-verdict.sh <run-state.json>
# Output: VERDICT-OK (exit 0) or a list of violations (exit 1).
set -uo pipefail
state="${1:?usage: verify-verdict.sh <run-state.json>}"
[ -f "$state" ] || { echo "STATE-MISSING: $state"; exit 1; }

python3 -I - "$state" <<'PY'
import json, re, sys

def load(path, what):
    try:
        with open(path, encoding='utf-8') as f:
            return json.load(f)
    except (OSError, TypeError, ValueError) as e:
        print(f'FAIL: {what} is missing or unreadable ({path or "not declared"}): {e.__class__.__name__}')
        raise SystemExit(1)

state = load(sys.argv[1], 'run-state')
report = load(state.get('reportJson'), 'report.json')
manifest = load(state.get('manifestJson'), 'manifest.json')
artifacts = {str(a.get('id')) for a in load(state.get('artifactsIndexJson'), 'artifacts.json').get('artifacts') or []}
fails = []

def text(row, key):
    return str(row.get(key) or '').strip()

def rows(key):
    got = report.get(key) or []
    if not isinstance(got, list) or not all(isinstance(r, dict) for r in got):
        fails.append(f'{key}: must be a list of objects')
        return []
    return got

v = report.get('verdict')
if isinstance(v, dict):
    v = v.get('label') or v.get('value')
v = str(v or '').upper().replace('_', ' ')
m = re.search(r'(?<![A-Z])(NO[- ]?GO|GO)(?![A-Z])', v)
kind = 'none' if not m else 'no-go' if m.group(1) != 'GO' else 'deferrals' if 'DEFERRAL' in v else 'exploratory' if 'EXPLORATORY' in v else 'go'
if kind == 'none':
    fails.append('report.json has no verdict (GO / GO with deferrals / GO (exploratory) / NO-GO)')

items = {str(i.get('id')): i for i in manifest.get('items') or []}
results = {str(r.get('itemId')): r for r in report.get('results') or []}

def is_blocked(iid):
    return str(results.get(iid, {}).get('result') or '').strip().lower().startswith('blocked')

bugs = {}
for b in rows('bugs'):
    bid = text(b, 'id')
    if re.match(r'(fixed|withdrawn|closed|rejected)', text(b, 'status').lower()):
        continue
    bugs[bid] = b
    origin = text(b, 'origin')
    if origin not in ('pr', 'regression', 'pre-existing'):
        fails.append(f'bug {bid}: origin must be pr, regression or pre-existing (got {origin or "nothing"})')
    elif origin == 'pre-existing' and not text(b, 'originProof'):
        fails.append(f'bug {bid}: pre-existing without originProof — how was it seen without this PR?')

for n, d in enumerate(rows('deferrals'), 1):
    bid, iid = text(d, 'bugId'), text(d, 'itemId')
    name = bid or iid or f'#{n}'
    if bid:
        if bid not in bugs:
            fails.append(f'deferral {name}: no open bug with this id')
        elif text(bugs[bid], 'origin') == 'pre-existing':
            fails.append(f'deferral {name}: the bug exists without this PR — a separate ticket, not a deferral')
    elif iid:
        if not is_blocked(iid):
            fails.append(f'deferral {name}: the item is not blocked — a release step goes to releaseSteps, a wrong expectation to expectedCorrections')
        elif items.get(iid, {}).get('criticalPath'):
            fails.append(f'deferral {name}: a blocked critical item is a NO-GO, not a deferral')
    else:
        fails.append(f'deferral {name}: names neither a bugId nor an itemId')
    bug = bugs.get(bid, {})
    severity = text(bug, 'severity').lower()
    if text(bug, 'origin') == 'pr' and severity not in ('minor', 'low', 'trivial', 'cosmetic'):
        fails.append(f'deferral {name}: severity {severity or "not set"} — only a minor defect of the PR can be deferred; a worse one is a NO-GO, fixed in this task')
    missing = [k for k in ('owner', 'fixDate') if not text(d, k)]
    if bug and missing:
        missing = [] if text(d, 'ticket') or text(bug, 'ticket') else ['ticket']
    if not text(d, 'mitigation'):
        missing.insert(0, 'mitigation')
    if missing:
        fails.append(f'deferral {name}: no {", ".join(missing)}')
deferred = len(report.get('deferrals') or [])
if kind == 'deferrals' and not deferred:
    fails.append('GO with deferrals, but report.json `deferrals` is empty — nothing of this PR is deferred, so either the verdict is GO or a deferral is missing')
if kind in ('go', 'deferrals'):
    named = {text(d, 'bugId') for d in rows('deferrals')}
    for bid, b in bugs.items():
        if text(b, 'origin') == 'regression':
            fails.append(f'bug {bid}: the PR broke behaviour that worked without it — NO-GO, whatever the severity; it can\'t be deferred')
        elif text(b, 'origin') == 'pr' and bid not in named:
            fails.append(f'bug {bid}: an open defect of this PR under a GO, not in `deferrals` — fix it, defer it with a ticket (minor only), or NO-GO')
    failed = [i for i, r in results.items() if text(r, 'result').lower().startswith('fail')]
    explained = {str(i) for b in bugs.values() for i in b.get('itemIds') or []}
    for i in failed:
        if items.get(i, {}).get('criticalPath'):
            fails.append(f'item {i}: a failed critical-path item under a GO — the change itself is not proven')
        elif i not in explained:
            fails.append(f'item {i}: failed under a GO, but no open bug in report.json names it in `itemIds`')
if kind == 'go' and deferred:
    fails.append(f'clean GO with {deferred} deferral(s) — the verdict is GO with deferrals')

for n, s in enumerate(rows('releaseSteps'), 1):
    missing = [k for k in ('step', 'owner', 'when') if not text(s, k)]
    if missing:
        fails.append(f'release step #{n}: no {", ".join(missing)}')

for n, u in enumerate(rows('unknownErrors'), 1):
    missing = [k for k in ('error', 'tried') if not text(u, k)]
    if missing:
        fails.append(f'unknown error #{n}: no {", ".join(missing)} — compare it with a build without the PR first')

for c in rows('expectedCorrections'):
    iid = text(c, 'itemId')
    if iid not in items:
        fails.append(f'expected correction {iid or "?"}: no such item in the manifest')
    missing = [k for k in ('was', 'now', 'source') if not text(c, k)]
    if missing:
        fails.append(f'expected correction {iid}: no {", ".join(missing)}')
    basis = text(c, 'basis')
    if basis not in ('base-build', 'ticket', 'user'):
        fails.append(f'expected correction {iid}: basis must be base-build, ticket or user (got {basis or "nothing"}) — the PR\'s own code proves nothing about what was intended')
    elif basis == 'base-build':
        refs = [str(r) for r in c.get('artifactRefs') or []]
        if not refs or any(r not in artifacts for r in refs):
            fails.append(f'expected correction {iid}: base-build needs artifactRefs that exist in artifacts.json — the same request answered without the PR')

for iid, r in results.items():
    if is_blocked(iid) and (text(r, 'blockedReason') == 'spec-question' or 'spec-question' in text(r, 'result')) and not text(r, 'askedUser'):
        fails.append(f'item {iid}: blocked on a spec-question without askedUser — ask the user during the run, or prove the expectation (expectedCorrections)')

if fails:
    for f in fails:
        print('FAIL: ' + f)
    print(f'---\n{len(fails)} verdict violation(s)')
    raise SystemExit(1)
print(f'VERDICT-OK: {kind} · deferrals {deferred} · release steps {len(report.get("releaseSteps") or [])} · corrected expectations {len(report.get("expectedCorrections") or [])}'
      + (f' · errors of unknown origin {len(report["unknownErrors"])} — name them to the user' if report.get('unknownErrors') else ''))
PY
