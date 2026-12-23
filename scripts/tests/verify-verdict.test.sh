#!/usr/bin/env bash
# Self-contained tests for verify-verdict.sh (deferrals, corrected expectations, release steps).
set -uo pipefail
S="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/verify-verdict.sh"
pass=0; fail=0; tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
# check <description> <expected rc> <python editing report/manifest/artifacts> [text the output must contain]
check() {
  python3 -I - "$tmp" "$3" <<'PY'
import json, sys
d, edit = sys.argv[1:]
bug = dict(id='B1', status='new', origin='pr', severity='minor')
dfr = dict(bugId='B1', mitigation='flag off', owner='dev', fixDate='2026-02-01')
cor = dict(itemId='2', was='302', now='200', basis='base-build', source='same request on the base build', artifactRefs=['base-2'])
q = dict(itemId='2', result='blocked', blockedReason='spec-question')
manifest = {'items': [{'id': '1', 'criticalPath': True}, {'id': '2'}]}
report = {'verdict': 'GO', 'results': [{'itemId': '1', 'result': 'pass'}, {'itemId': '2', 'result': 'pass'}]}
artifacts = {'artifacts': [{'id': 'base-2'}]}
exec(edit)
state = {'reportJson': f'{d}/report.json', 'manifestJson': f'{d}/manifest.json', 'artifactsIndexJson': f'{d}/artifacts.json'}
for n in ('manifest', 'report', 'artifacts', 'state'):
    json.dump(globals()[n], open(f'{d}/{n}.json', 'w'))
PY
  local out rc; out="$(bash "$S" "$tmp/state.json" 2>&1)"; rc=$?
  if [ "$rc" = "$2" ] && grep -qF -- "${4:-}" <<< "$out"; then echo "ok   - $1"; pass=$((pass+1))
  else echo "FAIL - $1 (rc $rc, expected $2)"; echo "$out"; fail=$((fail+1)); fi
}
D="report['verdict']='⚠️ GO with deferrals'; report['bugs']=[bug]; report['deferrals']=[dfr];"
check "clean GO" 0 "" "VERDICT-OK: go"
check "no verdict" 1 "report['verdict']=''" "no verdict"
check "GO with a deferred PR defect" 0 "$D" "VERDICT-OK: deferrals"
check "enum spelling" 0 "$D report['verdict']='GO_WITH_DEFERRALS'" "VERDICT-OK: deferrals"
check "GO with deferrals, nothing deferred" 1 "report['verdict']='GO with deferrals'" "nothing of this PR is deferred"
check "clean GO with a deferral" 1 "$D report['verdict']='GO'" "clean GO with 1 deferral"
check "open PR defect under a clean GO" 1 "report['bugs']=[bug]" "not in \`deferrals\`"
check "second PR defect left out of the deferrals" 1 "$D report['bugs'].append(dict(bug, id='B2'))" "bug B2: an open defect"
check "failed item without a bug under a GO" 1 "report['results'][1]['result']='fail'" "no open bug in report.json names it"
check "item failed by an old major bug, clean GO" 0 "report['results'][1]['result']='fail'; report['bugs']=[dict(bug, severity='major', origin='pre-existing', originProof='base-2', itemIds=['2'])]" "VERDICT-OK: go"
check "failed item not explained by the old bug" 1 "report['results'][1]['result']='fail'; report['bugs']=[dict(bug, origin='pre-existing', originProof='base-2', itemIds=['1'])]" "item 2: failed"
check "critical item failed by an old bug" 1 "report['results'][0]['result']='fail'; report['bugs']=[dict(bug, origin='pre-existing', originProof='base-2', itemIds=['1'])]" "the change itself is not proven"
check "NO-GO with an open defect" 0 "report['verdict']='NO-GO'; report['bugs']=[bug]" "VERDICT-OK: no-go"
N="$D del dfr['owner'], dfr['fixDate'];"
check "minor deferral: neither a ticket nor owner and date" 1 "$N" "deferral B1: no ticket"
check "minor deferral with a ticket, no owner or date" 0 "$N dfr['ticket']='T-1'" "VERDICT-OK: deferrals"
check "minor deferral, the ticket is on the bug" 0 "$N bug['ticket']='T-1'" "VERDICT-OK: deferrals"
check "minor deferral with a ticket, no mitigation" 1 "$N dfr.update(ticket='T-1', mitigation='')" "no mitigation"
check "major defect can't be deferred, a complete record included" 1 "$D bug['severity']='major'; dfr['ticket']='T-1'" "only a minor defect of the PR can be deferred"
check "blocker can't be deferred" 1 "$D bug['severity']='Blocker'" "severity blocker"
check "major defect with a NO-GO" 0 "report['verdict']='NO-GO'; report['bugs']=[dict(bug, severity='major')]" "VERDICT-OK: no-go"
check "deferred defect without a severity" 1 "$D del bug['severity']" "severity not set"
check "blocked item: a ticket isn't enough" 1 "$N report['bugs']=[]; report['results'][1]=dict(q, blockedReason='unreachable'); report['deferrals']=[dict(mitigation='x', ticket='T-1', itemId='2')]" "no owner, fixDate"
check "deferral of an unknown bug" 1 "$D dfr['bugId']='B9'" "no open bug"
check "deferral of a fixed bug" 1 "$D bug['status']='fixed'" "no open bug"
check "old bug isn't a deferral" 1 "$D bug.update(origin='pre-existing', originProof='seen on base')" "a separate ticket, not a deferral"
check "regression can't be deferred" 1 "$D bug['origin']='regression'" "the PR broke behaviour that worked"
check "regression under a clean GO" 1 "report['bugs']=[dict(bug, origin='regression')]" "the PR broke behaviour that worked"
check "regression with a NO-GO" 0 "report['verdict']='NO-GO'; report['bugs']=[dict(bug, origin='regression')]" "VERDICT-OK: no-go"
check "old bug listed, clean GO" 0 "report['bugs']=[dict(bug, origin='pre-existing', originProof='base-2')]" "VERDICT-OK: go"
check "old bug without proof" 1 "report['bugs']=[dict(bug, origin='pre-existing')]" "without originProof"
check "bug without origin" 1 "del bug['origin']; report['verdict']='NO-GO'; report['bugs']=[bug]" "origin must be"
check "error of unknown origin, recorded" 0 "report['unknownErrors']=[dict(error='GET /x 500', tried='no base build')]" "errors of unknown origin 1"
check "no unknown errors, nothing extra in the line" 0 "report['unknownErrors']=[]" "corrected expectations 0"
check "error of unknown origin, never compared" 1 "report['unknownErrors']=[dict(error='GET /x 500')]" "unknown error #1: no tried"
check "release step deferred as an item" 1 "$D report['deferrals']=[dict(dfr, bugId='', itemId='2')]" "goes to releaseSteps"
check "blocked non-critical item deferred" 0 "$D report['bugs']=[]; report['results'][1]=dict(q, blockedReason='unreachable'); report['deferrals']=[dict(dfr, bugId='', itemId='2')]"
check "blocked critical item deferred" 1 "$D report['results'][0]=dict(q, itemId='1', askedUser='x'); report['deferrals']=[dict(dfr, bugId='', itemId='1')]" "is a NO-GO"
check "release steps don't lower a GO" 0 "report['releaseSteps']=[dict(step='drop the role row', owner='dev', when='after the release')]" "release steps 1"
check "release step without owner" 1 "report['releaseSteps']=[dict(step='x', when='y')]" "release step #1: no owner"
check "expectation corrected from the base build" 0 "report['expectedCorrections']=[cor]" "corrected expectations 1"
check "correction based on the PR's code" 1 "report['expectedCorrections']=[dict(cor, basis='code')]" "basis must be"
check "base build without an artifact" 1 "report['expectedCorrections']=[dict(cor, artifactRefs=[])]" "needs artifactRefs"
check "base build with an unknown artifact" 1 "report['expectedCorrections']=[dict(cor, artifactRefs=['zz'])]" "needs artifactRefs"
check "corrected by the user's answer" 0 "report['expectedCorrections']=[dict(cor, basis='user', source='user, 10:02: yes, 200', artifactRefs=[])]"
check "correction of an unknown item" 1 "report['expectedCorrections']=[dict(cor, itemId='77')]" "no such item"
check "spec question never asked" 1 "report['results'][1]=q" "without askedUser"
check "spec question asked" 0 "report['results'][1]=dict(q, askedUser='10:02: 200 or 302?')"
check "malformed list" 1 "report['deferrals']=['B1']" "must be a list of objects"
bash "$S" "$tmp/nope.json" >/dev/null; [ $? = 1 ] && { echo "ok   - missing state"; pass=$((pass+1)); } || { echo "FAIL - missing state"; fail=$((fail+1)); }
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
