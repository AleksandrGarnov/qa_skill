#!/usr/bin/env bash
# History gate: a run answers for what earlier runs already know.
#
# Why: a real run skipped the project's found-bugs.md although a past bug in the same code path was there, and
# re-tested 8 of the previous round's 33 scenarios on its own decision. Prose asked for both.
#
#   1. Past bugs. Every row of <test-docs>/found-bugs.md that matches the changed files (learned-checks.sh
#      match-surfaces, at most 12, without this task's own bugs and trivial ones) is named in the manifest: by an item in
#      `## Items` or by a line `<bug id> — N/A: <reason>`. The rows are kept in the file the run-state declares as
#      `history`; they follow the store while the checklist is being planned and are fixed once it is frozen, so a
#      bug another run finds later doesn't turn this run red.
#   2. Re-test scope. Every item id of the previous round's manifest.json is in this round's one, or has a line
#      `dropped: <id> — <reason>` (the behaviour is gone, or merged into item N), or the user cut the scope:
#      `re-test scope: reduced by user — "<their words>"`. A round cut that way isn't the next round's yardstick.
#
# STRUCTURAL only: whether the item would catch the bug, or the reason holds, is for the step 6.5 review.
# Usage: verify-history.sh <run-state.json>
# Exit: 0 HISTORY-OK · 1 violations (each names what is missing) · 2 usage / unreadable run-state.
set -uo pipefail
state="${1:?usage: verify-history.sh <run-state.json>}"
[ -f "$state" ] || { echo "STATE-MISSING: $state" >&2; exit 2; }
QA_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; export QA_SCRIPTS

python3 -I - "$state" <<'PY'
import glob, json, os, re, subprocess, sys
def load(path):
    try:
        with open(path, encoding='utf-8') as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}
state = load(sys.argv[1])
bundle, manifest = (state.get('bundleDir') or '').rstrip('/'), state.get('manifest') or ''
if not bundle or not manifest:
    print('STATE-UNREADABLE: no bundleDir / manifest', file=sys.stderr); sys.exit(2)
text = open(manifest, encoding='utf-8', errors='replace').read() if os.path.isfile(manifest) else ''
fails, notes = [], []

# --- 1. past bugs in the changed files ---
task_dir = os.path.dirname(bundle)
runs = os.path.dirname(task_dir)
store = os.path.join(os.path.dirname(runs), 'found-bugs.md')
surfaces = state.get('surfaces') or os.path.join(bundle, 'surfaces.txt')
snap = state.get('history') or os.path.join(bundle, 'gates', 'history.json')
kept = load(snap)
if state.get('status') == 'planning' or 'bugs' not in kept:
    if not os.path.isfile(store):
        kept = {'bugs': []}
    elif not os.path.isfile(surfaces):
        kept = {'bugs': []}; fails.append(f'no surfaces file {surfaces} — freeze the changed surfaces first, past bugs are matched by them')
    else:
        r = subprocess.run(['bash', os.path.join(os.environ['QA_SCRIPTS'], 'learned-checks.sh'), 'match-surfaces', store, surfaces],
                           stdout=subprocess.PIPE, text=True)
        rows = [[c.strip() for c in l.strip().strip('|').split('|')] for l in r.stdout.splitlines() if re.match(r'^\|\s*\d+\s*\|', l)]
        kept = {'bugs': [{'id': c[4], 'severity': c[3], 'component': c[1], 'what': c[2]} for c in rows if len(c) >= 7 and c[3].lower() != 'trivial']}
    if not fails:
        os.makedirs(os.path.dirname(snap), exist_ok=True)
        with open(snap, 'w', encoding='utf-8') as f:
            json.dump(kept, f, ensure_ascii=False, indent=2); f.write('\n')
items = re.search(r'(?ms)^## +Items\b.*?(?=^## |\Z)', text)
item_rows = [l for l in (items.group(0) if items else '').splitlines() if l.startswith('|')]
for b in kept['bugs']:
    has = re.compile(r'(?<![\w-])' + re.escape(b['id']) + r'(?![\w-])', re.I)
    na = re.compile(r'(?<![\w-])' + re.escape(b['id']) + r'(?![\w-]).*?N/A\W+\w.{4,}', re.I)
    if not any(has.search(l) for l in item_rows) and not any(na.search(l) for l in text.splitlines()):
        fails.append(f"past bug {b['id']} ({b['severity']}, {b['component']}) was found in a file this change touches: {b['what'][:200]} "
                     f"— name it in an item that would catch it again, or add `{b['id']} — N/A: <reason>` under ## Learned risks")

# --- 2. the previous round's scenarios ---
cut = re.compile(r'(?im)^\W*re-?test scope\W+reduced by user\W+["«“].{3,}')
def ids(path):
    return {str(i.get('id') or i.get('itemId') or '').strip() for i in load(path).get('items') or [] if isinstance(i, dict)} - {''}
def is_cut(path):
    md = os.path.join(os.path.dirname(path), 'manifest.md')
    return os.path.isfile(md) and bool(cut.search(open(md, encoding='utf-8', errors='replace').read()))
prior = sorted((p for p in glob.glob(os.path.join(task_dir, '*', 'manifest.json')) if os.path.dirname(p) != bundle), key=os.path.getmtime, reverse=True)
prior = next((p for p in prior if ids(p) and not is_cut(p)), None)
now = ids(state.get('manifestJson') or os.path.join(bundle, 'manifest.json'))
if prior and now and not cut.search(text):
    dropped = {m.strip('`* ') for m in re.findall(r'(?im)^\W*dropped:\s*(\S+)\s+[—–-]+\s*\w.{4,}', text)}
    missing = sorted(ids(prior) - now - dropped, key=lambda x: (len(x), x))
    if missing:
        fails.append(f"{len(missing)} of the {len(ids(prior))} items of the previous round ({os.path.basename(os.path.dirname(prior))}) are not in this one: "
                     f"{', '.join(missing[:40])} — a re-test runs them all: carry them over under the same ids. The behaviour is gone or merged → "
                     "`dropped: <id> — <reason>`. Only the user cuts the scope → `re-test scope: reduced by user — \"<their words>\"`")
    else:
        notes.append(f"previous round's {len(ids(prior))} item(s) accounted for")

if fails:
    for f in fails:
        print('FAIL: ' + f)
    print('---'); print(f'{len(fails)} history violation(s)'); sys.exit(1)
notes.insert(0, f"{len(kept['bugs'])} past bug(s) answered")
print('HISTORY-OK: ' + '; '.join(notes))
PY
