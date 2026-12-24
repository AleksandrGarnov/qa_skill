#!/usr/bin/env bash
# Self-contained tests for verify-freeze.sh (critical items and exit criteria stay as frozen).
set -uo pipefail
D="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; pass=0; fail=0
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT; unset CLAUDE_PROJECT_DIR
eq() { if [ "$2" = "$3" ]; then echo "ok   - $1"; pass=$((pass+1)); else echo "FAIL - $1"; echo "       want: [$2]"; echo "       got:  [$3]"; echo "       out:  [${out:-}]"; fail=$((fail+1)); fi; }
docs="$tmp/p/.claude/docs"; mkdir -p "$docs"; st="$tmp/p/.claude/qa-runs/shop-1.json"
b="$(bash "$D/qa-bundle.sh" init "$docs" SHOP-1 shop-1-r1 feature/x | sed -n 's/^BUNDLE-DIR: //p')"; snap="$b/gates/freeze.json"
set_() { bash "$D/qa-bundle.sh" state set "$st" "$@"; }
# man <python editing `items` and `exit_`> [extra manifest line]
man() { python3 -I - "$b" "$1" "${2:-}" <<'PY'
import json, sys
b, edit, extra = sys.argv[1:]
items = [dict(id='1', title='old keys against all stands', expected='0 matches', criticalPath=True),
         dict(id='2', title='export opens', expected='10 rows', criticalPath=True), dict(id='3', title='menu', expected='opens', criticalPath=False)]
exit_ = ['- [ ] 0 open blockers', '- [ ] old keys match nowhere']
exec(edit)
rows = ''.join(f"| **{i['id']}** | {i.get('journey', 'J1')} | {i['title']} | {i['expected']} | {i.get('source', 'spec 1')} | use-case |\n" for i in items if 'norow' not in i)
json.dump({'items': [{k: i[k] for k in ('id', 'criticalPath')} for i in items]}, open(f'{b}/manifest.json', 'w'))   # like most real ones: no text
open(f'{b}/manifest.md', 'w').write('# Checklist\n## Journeys\n| J | Actor |\n|---|---|\n| J1 | user |\n## Items (all)\n| ID | Journey | Check | Expected | Expected source | Technique |\n|---|---|---|---|---|---|\n' + rows + '## Exit criteria (locked)\n**Core:**\n' + '\n'.join(exit_) + '\n' + extra + '\n## Notes\n- not a criterion\n')
PY
}
# chk <description> <expected rc> <text the output must contain>
chk() { out="$(bash "$D/verify-freeze.sh" "$st" 2>&1)"; local rc=$?; eq "$1" "$2 yes" "$rc $(grep -qF -- "$3" <<< "$out" && echo yes || echo no)"; }

chk "never frozen -> red" 1 "never frozen"
eq "freezing before the manifest is written is refused aloud" "1" "$(set_ status=approved | grep -c '^FREEZE-SKIPPED')"
eq "a critical item without a row isn't frozen blind" "1" "$(man "items[0]['norow']=1"; set_ status=approved | grep -c 'FREEZE-SKIPPED: critical item(s) 1 have no row')"
eq "a source that is the code itself isn't frozen" "1 1" "$(man "items[2]['source']='TTL из кода'"; set_ status=approved > "$tmp/o"; echo "$(grep -c 'names the implementation as its own oracle' "$tmp/o") $(grep -c '^FREEZE-SKIPPED' "$tmp/o")")"
eq "planning doesn't freeze" "0" "$(man ''; set_ status=planning | grep -c FROZEN)"
eq "freeze" "FROZEN: 3 item(s), 2 critical, 2 exit criteria" "$(set_ status=approved | tail -1)"
chk "unchanged" 0 "FREEZE-OK: 2 critical item(s) and 2 exit criteria as frozen"
man "items[0].update(expected='0 matches on production')"; chk "expected result narrowed" 1 'critical item 1 has another check or expected result: was "old keys against all stands | 0 matches | spec 1"'
man "items[0]['title']='old keys against production'"; chk "check narrowed" 1 "critical item 1 has another check"
man "items[0]['criticalPath']=False"; chk "critical mark taken off" 1 "critical item 1 is no longer critical"
man "del items[0]"; chk "critical item removed" 1 "critical item 1 is gone"
man "exit_[1]='- [ ] old keys do not match production'"; chk "exit criterion narrowed" 1 'after the freeze: "- [ ] old keys match nowhere"'
set_ status=approved >/dev/null; chk "a second freeze doesn't replace the copy" 1 "exit criterion changed"
W='changed after freeze: 1 — user: "production only"'
man "items[0]['expected']='0 on production'" "$W"; chk "changed by the user's word" 0 "1 changed by the user — name it"
man "items[0]['expected']='0 on production'" "changed after freeze: 1 — it is an old bug"; chk "a reason without the user's words isn't enough" 1 "critical item 1"
man "items[1]['expected']='9 rows'" "$W"; chk "the word covers its own item only" 1 "critical item 2"
man "exit_[1]='- [ ] production only'" '- `changed after freeze: exit criteria — user: «только прод»`'; chk "exit criteria by the user's word" 0 "changed by the user"
man "exit_[0]='- [x] 0  open blockers'; items[2]['expected']='x'; items[0].update(title='*Old keys*  against all stands', journey='J2'); items.append(dict(id='4', title='t', expected='e', criticalPath=True)); exit_.append('- [ ] more')"
chk "ticks, spacing, a non-critical edit, additions" 0 "FREEZE-OK"

# --- evidence older than the freeze ---
man ""; python3 -I -c 'import json,sys;p=sys.argv[1];s=json.load(open(p));s["frozenAt"]=1767268800;json.dump(s,open(p,"w"))' "$snap"   # 2026-01-01T12:00:00Z
rep() { python3 -I - "$b" "$1" "${2:-pass}" <<'PY'
import json, sys
b, refs, res = sys.argv[1:]
json.dump({'artifacts': [{'id': 'old', 'capturedAt': '2026-01-01T11:00:00Z'}, {'id': 'new', 'capturedAt': '2026-01-01T13:00:00Z'},
                         {'id': 'copy', 'capturedAt': '2026-01-01T13:00:00Z', 'producedAt': '2026-01-01T11:00:00Z'}]}, open(f'{b}/artifacts.json', 'w'))
json.dump({'results': [{'itemId': '1', 'result': res, 'artifactRefs': refs.split(',')}, {'itemId': '3', 'result': 'pass', 'artifactRefs': ['old']}]}, open(f'{b}/report.json', 'w'))
PY
}
rep old; chk "critical pass seen only before the freeze" 1 "critical item(s) 1: all the cited evidence is older"
rep copy; chk "a later copy of an old output is old" 1 "older than the freeze"
rep old,new; chk "a base snapshot next to fresh evidence" 0 "FREEZE-OK"
rep old fail; chk "a fail isn't evidence for a GO" 0 "FREEZE-OK"

# --- merge gate ---
man "del items[0]"; echo '# r' > "$b/report.md"
eq "the merge gate runs it" "1" "$(bash "$D/finalize-gate.sh" --check "$st" 2>&1 | grep -c 'not green:.* FREEZE')"
python3 -I -c 'import json,sys;p=sys.argv[1];s=json.load(open(p));del s["freeze"];json.dump(s,open(p,"w"))' "$st"
eq "a run started on an older version skips it" "0" "$(bash "$D/finalize-gate.sh" --check "$st" 2>&1 | grep -c 'FREEZE')"
bash "$D/verify-freeze.sh" "$tmp/nope.json" >/dev/null 2>&1; eq "missing run-state -> 2" "2" "$?"
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
