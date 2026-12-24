#!/usr/bin/env bash
# Freeze gate: what decides the verdict isn't rewritten after the results are seen.
#
# Why: a real run started its items before the freeze, saw a critical one fail, split it so that the failing half was
# no longer critical, narrowed the matching exit criterion, and ended in a GO. It said so, but nobody had been asked.
#
# `qa-bundle.sh state set <run-state> status=approved` keeps a copy of the checklist in the file the run-state declares
# as `freeze`; the copy is made once per bundle. Against it this gate checks:
#   1. every item that was critical at the freeze is still there, still critical, with the same check and expected result;
#   2. every exit criterion of the freeze is still there (ticking a box is fine);
#   3. each passing critical item cites at least one artifact captured after the freeze (for this round's results).
# Adding items or criteria, making an item critical, and editing non-critical items are not violations.
# 1 and 2 may differ only by the user's word, one line per change in manifest.md:
#   changed after freeze: <item id | exit criteria> — user: "<their words>"
#
# STRUCTURAL only: it can't tell that an item was tried before the freeze and quietly reworded; step 7 forbids that.
# An item's text is its row in the manifest.md `## Items` table (real manifest.json files often carry only ids and flags).
# Usage: verify-freeze.sh <run-state.json>
#        verify-freeze.sh --take <run-state.json>   # make the copy (qa-bundle.sh calls it); silent while planning or once made;
#                                              # skipped while verify-coverage.sh --checklist is red
# Exit: 0 FREEZE-OK · 1 violations · 2 usage / unreadable run-state.
set -uo pipefail
take=0; [ "${1:-}" = "--take" ] && { take=1; shift; }
state="${1:?usage: verify-freeze.sh [--take] <run-state.json>}"
[ -f "$state" ] || { echo "STATE-MISSING: $state" >&2; exit 2; }

python3 -I - "$state" "$take" "$(dirname "$0")/verify-coverage.sh" <<'PY'
import json, os, re, subprocess, sys, time
from datetime import datetime, timezone

def load(path):
    try:
        with open(path, encoding='utf-8') as f:
            got = json.load(f)
        return got if isinstance(got, dict) else {}
    except (OSError, TypeError, ValueError):
        return {}

def flat(s):
    return ' '.join(re.sub(r'[*`]', '', '' if s is None else str(s)).split()).lower()

def section(text, name):
    m = re.search(r'(?mis)^## +(?:' + name + r')\b[^\n]*\n(.*?)(?=^## |\Z)', text)
    return m.group(1) if m else ''

def cells(line):
    return [c.strip().replace('\0', '|') for c in line.strip().replace('\\|', '\0').strip('|').split('|')]

def checklist(state):
    """Items (id -> critical mark, text of the check) and exit criteria as written now."""
    try:
        with open(state['manifest'], encoding='utf-8', errors='replace') as f:
            text = f.read()
    except OSError:
        text = ''
    rows, skip = {}, set()
    for line in section(text, 'items').splitlines():
        if not line.lstrip().startswith('|'):
            continue
        c = cells(line)
        if flat(c[0]) in ('id', '#', '№'):      # bookkeeping columns don't change what is checked
            skip = {n for n, h in enumerate(c) if n and re.match(r'(journey|ac\b|ac refs|technique|auth|login|critical|risk|smoke)', flat(h))}
        else:
            rows.setdefault(flat(c[0]), ' | '.join(x for n, x in enumerate(c) if n and n not in skip))
    items = {str(i['id']): {'criticalPath': bool(i.get('criticalPath')), 'row': rows.get(flat(i['id']), ''), 'expected': i.get('expected')}
             for i in load(state.get('manifestJson')).get('items') or [] if isinstance(i, dict) and i.get('id') is not None}
    exits = [l for l in section(text, 'exit criteria|критерии выхода').splitlines()
             if re.match(r'\s*[-*] |\s*\|', l) and not re.match(r'^[\s|:-]+$', l) and 'changed after freeze:' not in l.lower()]
    return items, exits, text

state = load(sys.argv[1])
if sys.argv[2] == '1':
    snap = state.get('freeze')
    if not snap or state.get('status') == 'planning' or os.path.isfile(snap):
        sys.exit(0)
    items, exits, _ = checklist(state) if state.get('manifest') else ({}, [], '')
    bare = [i for i, v in items.items() if v['criticalPath'] and not v['row']]
    if not items or bare:
        print('FREEZE-SKIPPED: ' + (f'critical item(s) {", ".join(bare)} have no row in the `## Items` table of manifest.md' if bare else 'no items in manifest.json yet')
              + ' — write both files, then set status=approved again, before the first item runs')
        sys.exit(0)
    # What the coverage gate would refuse at the end is refused now, while the checklist may still be edited.
    got = subprocess.run(['bash', sys.argv[3], '--checklist', state['manifest']], stdout=subprocess.PIPE, universal_newlines=True)
    if got.returncode:
        print(got.stdout.strip() + '\nFREEZE-SKIPPED: the checklist has the violations above — fix manifest.md, then set status=approved again, before the first item runs')
        sys.exit(0)
    os.makedirs(os.path.dirname(snap), exist_ok=True)
    with open(snap, 'w', encoding='utf-8') as f:
        json.dump({'frozenAt': int(time.time()), 'items': items, 'exitCriteria': exits}, f, ensure_ascii=False, indent=2); f.write('\n')
    print(f'FROZEN: {len(items)} item(s), {sum(v["criticalPath"] for v in items.values())} critical, {len(exits)} exit criteria')
    sys.exit(0)
if not state.get('freeze') or not state.get('manifest'):
    print('STATE-UNREADABLE: no freeze / manifest', file=sys.stderr); sys.exit(2)
frozen = load(state['freeze'])
if not frozen.get('items'):
    print('FAIL: the checklist was never frozen — once manifest.md and manifest.json are written: qa-bundle.sh state set <run-state> status=approved. '
          'Items that already ran are run again after it')
    sys.exit(1)

now, _, text = checklist(state)
allowed = {m.strip('`*# ').lower() for m in re.findall(r'(?im)^\W*changed after freeze:\s*(.+?)\s+[—–-]+\s*user:\s*["«“].{2,}', text)}
fails, changed = [], 0

for iid, was in frozen['items'].items():
    if not was.get('criticalPath'):
        continue
    cur = now.get(iid)
    if cur is None:
        diff = 'is gone'
    elif not cur.get('criticalPath'):
        diff = 'is no longer critical'
    else:
        diff = next((f'has another {name}: was "{str(was.get(k))[:300]}", now "{str(cur.get(k))[:300]}"' for k, name in (('row', 'check or expected result'), ('expected', 'expected result'))
                     if flat(was.get(k)) != flat(cur.get(k))), '')
    if diff and iid.lower() in allowed:
        changed += 1
    elif diff:
        fails.append(f'critical item {iid} {diff} — changed after the freeze')

def criterion(line):
    return flat(re.sub(r'\[[ xX]\]|[☐☑☒✅❌]', '', line)).strip('-* ')

have = {criterion(l) for l in text.splitlines()}
gone = [l for l in frozen.get('exitCriteria') or [] if criterion(l) not in have]
if gone and 'exit criteria' in allowed:
    changed += len(gone)
else:
    fails += [f'exit criterion changed or removed after the freeze: "{l.strip()[:200]}"' for l in gone]
if fails:
    fails.append('put it back as it was, or ask the user in one line and record the answer in manifest.md: '
                 'changed after freeze: <item id | exit criteria> — user: "<their words>". A wrong expectation goes to expectedCorrections, an old bug '
                 'to `bugs`; neither rewrites the checklist')

def when(a):
    try:
        t = datetime.strptime(str(a.get('producedAt') or a.get('capturedAt')), '%Y-%m-%dT%H:%M:%SZ')
        return t.replace(tzinfo=timezone.utc).timestamp()
    except ValueError:
        return None

times = {str(a.get('id')): when(a) for a in load(state.get('artifactsIndexJson')).get('artifacts') or [] if isinstance(a, dict)}
early = []
for r in load(state.get('reportJson')).get('results') or []:
    iid = str(r.get('itemId'))
    if not (now.get(iid) or {}).get('criticalPath') or flat(r.get('result')) != 'pass':
        continue
    refs = r.get('artifactRefs') or r.get('artifactRef') or []
    got = [times[x] for x in map(str, refs if isinstance(refs, list) else [refs]) if times.get(x)]
    if got and max(got) < float(frozen.get('frozenAt') or 0):
        early.append(iid)
if early:
    fails.append(f'critical item(s) {", ".join(early)}: all the cited evidence is older than the freeze — run them again and cite the new artifacts')

if fails:
    for f in fails:
        print('FAIL: ' + f)
    print('---'); print(f'{len(fails)} freeze violation line(s)'); sys.exit(1)
crit = sum(1 for i in frozen['items'].values() if i.get('criticalPath'))
print(f'FREEZE-OK: {crit} critical item(s) and {len(frozen.get("exitCriteria") or [])} exit criteria as frozen'
      + (f'; {changed} changed by the user — name it in the final message' if changed else ''))
PY
