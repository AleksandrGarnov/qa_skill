#!/usr/bin/env bash
# Self-contained tests for verify-stand.sh (one build from start to end; proven, living logins).
set -uo pipefail
S="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/verify-stand.sh"
pass=0; fail=0
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
# check <description> <expected rc> <python that edits stand/manifest/report/artifacts/state> [text the output must contain]
check() {
  python3 -I - "$tmp" "$3" <<'PY'
import json, sys
d, edit = sys.argv[1], sys.argv[2]
def dep(phase, at, build='aaaaaaa', status='ok', service='app', rnd='R1'):
    return dict(service=service, round=rnd, phase=phase, status=status, build=build, checkedAt=f'2026-01-01T10:{at:02d}:00Z')
def auth(at, role='customer', phase='start', status='ok', rnd='R1'):
    return dict(role=role, round=rnd, phase=phase, status=status, checkedAt=f'2026-01-01T10:{at:02d}:00Z')
def art(i, at): return dict(id=i, capturedAt=f'2026-01-01T10:{at:02d}:00Z')
def row(i, ref, code): return dict(itemId=i, result='pass', evidenceType='api-response', round='R1', httpStatus=code, artifactRefs=[ref])
stand = {'deploy': [dep('start', 0), dep('end', 30)], 'auth': [auth(1)]}
manifest = {'items': [{'id': '1', 'authRole': 'customer'}, {'id': '2', 'authRole': 'customer'}]}
report = {'results': [row('1', 'a1', 200), row('2', 'a2', 403)]}
artifacts = {'artifacts': [art('a1', 5), art('a2', 6)]}
state = {'currentRound': 'R1', 'stand': f'{d}/stand.json', 'manifestJson': f'{d}/manifest.json', 'reportJson': f'{d}/report.json', 'artifactsIndexJson': f'{d}/artifacts.json'}
exec(edit)
for n in ('stand', 'manifest', 'report', 'artifacts', 'state'):
    json.dump(globals()[n], open(f'{d}/{n}.json', 'w'))
PY
  local out rc; out="$(bash "$S" "$tmp/state.json" ${PRE:+$PRE} 2>&1)"; rc=$?
  if [ "$rc" = "$2" ] && grep -qF -- "${4:-}" <<< "$out"; then echo "ok   - $1"; pass=$((pass+1))
  else echo "FAIL - $1 (rc $rc, expected $2)"; echo "$out"; fail=$((fail+1)); fi
}
D="stand['deploy']"
check "same build, proven login -> OK" 0 "" "STAND-OK"
# build
check "no deploy check" 1 "$D=[]" "no deploy check"
check "no end check" 1 "$D.pop()" "must close with an OK end check"
check "start never OK" 1 "$D[0]['status']='mismatch'" "no OK start check"
check "waiting for the deploy before the start is fine" 0 "$D.insert(0, dep('start',0,'not aaa','mismatch'))"
check "evidence after the end check" 1 "artifacts['artifacts'].append(art('late',40))" "repeat the end check"
B="artifacts['artifacts'].append(dict(art('cmp',40),base='bbbbbbb'));"
check "base-build evidence after the end check is fine" 0 "$B report['results'][0]['artifactRefs'].append('cmp')"
check "base-build evidence before the start check is fine" 0 "stand['deploy'][0]=dep('start',3); stand['auth']=[auth(4)]; artifacts['artifacts'].append(dict(art('cmp',1),base='bbbbbbb')); report['results'][0]['artifactRefs'].append('cmp')"
check "a pass on base-build evidence alone" 1 "$B report['results'][0]['artifactRefs']=['cmp']" "item 1: passes only on base-build evidence (cmp)"
check "the tested build marked as base" 1 "artifacts['artifacts'].append(dict(art('late',40),base='aaaaaaa1234'))" "artifact late: marked as the base build"
O="artifacts['artifacts'].append(dict(art('ci',40),offStand=True,command='gh pr checks 1'));"
check "off-stand evidence after the end check is fine" 0 "$O report['results'][0]['artifactRefs'].append('ci')"
check "an anonymous item may pass on it alone" 0 "$O manifest['items'].append({'id':'3','authRole':'none'}); report['results'].append(dict(itemId='3',result='pass',evidenceType='log',round='R1',artifactRefs=['ci']))"
check "an item with a login may not" 1 "$O report['results'][0]['artifactRefs']=['ci']" "item 1: runs as customer, but passes only on evidence marked --off-stand"
check "off-stand mark on a command that goes to the stand" 1 "state['standAddress']='192.0.2.5'; artifacts['artifacts'].append(dict(art('late',40),offStand=True,command='ssh root@192.0.2.5 cat x'))" "artifact late: marked --off-stand"
check "another build at the end" 1 "$D[1].update(build='bbbbbbb')" "ended on bbbbbbb"
check "end unreachable" 1 "$D[1]['status']='unreachable'" "end/unreachable"
check "brief outage, then OK at the end" 0 "$D.insert(1, dep('end',29,'','unreachable'))"
check "mismatch, then OK without a new start" 1 "$D.insert(1, dep('end',20,'not aaaaaaa','mismatch'))" "no new start check"
CH="$D[1:]=[dep('end',10,'not aaaaaaa','mismatch'),dep('start',12),dep('end',30)];"
check "build changed, nothing accounted for" 1 "$CH" "item 1: the build changed"
check "build changed, re-run + reasoned unaffected" 0 "$CH report['buildChange']={'rerunItemIds':['1'],'unaffected':[{'itemId':'2','reason':'docs only'}]}; artifacts['artifacts'][0]=art('a1',15)"
check "re-run claimed on old evidence" 1 "$CH report['buildChange']={'rerunItemIds':['1','2']}; artifacts['artifacts'][0]=art('a1',15)" "item 2: marked re-run"
check "unaffected without a reason" 1 "$CH report['buildChange']={'unaffected':[{'itemId':'1'},{'itemId':'2','reason':'x'}]}" "item 1"
check "new commit taken mid-round" 1 "$D[1:]=[dep('start',12,'bbbbbbb'),dep('end',30,'bbbbbbb')]" "item 1: the build changed"
check "second service without an end check" 1 "$D.append(dep('start',0,'ccc',service='web'))" "service web"
check "checks of an earlier round don't count" 1 "state['currentRound']='R2'" "no deploy check recorded for round R2"
check "row carried over from an earlier round isn't re-run" 0 "$CH report['results']=[dict(row('1','a1',200),round='R0')]"
IM="$D[0]['image']='img1'; $D[1]['image']='img1';"
check "same image at both ends -> OK" 0 "$IM"
check "same commit, another image at the end" 1 "$IM $D[1]['image']='img2'" "started on image img1, ended on img2"
check "image recorded at the start only" 1 "$D[0]['image']='img1'" "repeat it with --image"
check "image changed, new start check, nothing accounted for" 1 "$IM $D[1:]=[dict(dep('start',12),image='img2'),dict(dep('end',30),image='img2')]" "item 1: the build changed"
check "image changed, reasoned unaffected" 0 "$IM $D[1:]=[dict(dep('start',12),image='img2'),dict(dep('end',30),image='img2')]; report['buildChange']={'unaffected':[{'itemId':'1','reason':'x'},{'itemId':'2','reason':'x'}]}"
# login
check "item without authRole" 1 "del manifest['items'][0]['authRole']" "no authRole"
check "role never probed" 1 "stand['auth']=[]" "no OK login probe"
check "a login only a blocked item needs isn't asked for" 0 "manifest['items'].append({'id':'3','authRole':'admin'}); report['results'].append(dict(itemId='3',result='blocked',round='R1'))"
check "… but is, when another item ran as it" 1 "manifest['items']+=[{'id':'3','authRole':'admin'},{'id':'4','authRole':'admin'}]; report['results']+=[dict(itemId='3',result='blocked',round='R1'),dict(itemId='4',result='fail',round='R1')]" "role admin: no OK login probe"
check "… and when the item has no result at all" 1 "manifest['items'].append({'id':'3','authRole':'admin'})" "role admin: no OK login probe"
check "probe failed last" 1 "stand['auth'].append(auth(2,status='fail'))" "no OK login probe"
check "anonymous-only items need no probe" 0 "stand['auth']=[]; [i.update(authRole='none') for i in manifest['items']]; report['results'][0]['httpStatus']=401"
check "every pass is 4xx -> dead login suspected" 1 "report['results'][0]['httpStatus']=[401,422]" "every passing API answer is 4xx"
check "all 4xx + login alive at the end -> OK" 0 "report['results'][0]['httpStatus']=403; stand['auth'].append(auth(31,phase='end'))"
check "end probe older than the last evidence" 1 "report['results'][0]['httpStatus']=403; stand['auth'].append(auth(3,phase='end'))" "every passing API answer"
check "one role all 4xx is caught next to a healthy one" 1 "manifest['items'][1]['authRole']='admin'; stand['auth'].append(auth(1,'admin'))" "role admin"
check "api-response pass without httpStatus" 1 "del report['results'][0]['httpStatus']" "without httpStatus for this login: 1"
check "non-API evidence needs no httpStatus" 0 "report['results'][1]={'itemId':'2','result':'pass','evidenceType':'observed-data','round':'R1'}"
check "start probe made after the evidence" 1 "stand['auth']=[auth(20)]" "role customer: evidence captured before the login was proven — re-run after the probe: 1, 2"
check "items re-run after a late probe -> OK" 0 "stand['auth']=[auth(20)]; artifacts['artifacts']=[art('a1',21),art('a2',22)]"
check "setup captured before the probe is fine" 0 "artifacts['artifacts'].append(art('setup',0))"
check "later re-login doesn't void earlier evidence" 0 "stand['auth'].append(auth(20))"
check "a failed first probe doesn't count as proof" 1 "stand['auth']=[auth(1,status='fail'),auth(20)]" "before the login was proven"
check "old output registered after the late probe" 1 "stand['auth']=[auth(20)]; artifacts['artifacts']=[dict(art('a1',21),producedAt='2026-01-01T10:05:00Z'),art('a2',22)]" "re-run after the probe: 1"
check "output saved after the checks, registered later -> OK" 0 "artifacts['artifacts'][0]=dict(art('a1',25),producedAt='2026-01-01T10:05:00Z')"
check "output from before the build change isn't a re-run" 1 "$CH report['buildChange']={'rerunItemIds':['1','2']}; artifacts['artifacts']=[dict(art('a1',15),producedAt='2026-01-01T10:05:00Z'),art('a2',15)]" "item 1: marked re-run"
check "start build check made after the evidence" 1 "$D[0]=dep('start',20)" "before the first OK start check"
TWO="manifest['items'][0]['authRole']=['customer','viewer']; stand['auth'].append(auth(1,'viewer'));"
check "item with two logins, codes per login" 0 "$TWO report['results'][0]['httpStatus']={'customer':200,'viewer':[200,403]}"
check "item with two logins, flat codes" 1 "$TWO" "role viewer: api-response pass without httpStatus for this login: 1"
check "dead login next to a healthy one in one item" 1 "$TWO report['results'][0]['httpStatus']={'customer':200,'viewer':[401,401]}" "role viewer: every passing API answer is 4xx"
check "second login of an item never probed" 1 "manifest['items'][0]['authRole']=['customer','viewer']; report['results'][0]['httpStatus']={'customer':200,'viewer':200}" "role viewer: no OK login probe"
check "empty authRole list" 1 "manifest['items'][0]['authRole']=[]" "item 1: no authRole"
# before the report
G="state['reportJson']=d+'/none.json'; artifacts['artifacts']=[art('1-R1',5),art('blind-2',6)];"
check "no report yet: the gate stays red and points to the flag" 1 "$G" "run this with --before-report"
PRE=--before-report
check "before the report: all in order" 0 "$G" "STAND-READY"
check "… late login" 1 "$G stand['auth']=[auth(20)]" "starts with the item id): 1, 2"
check "… re-run in time, also under a letter suffix" 0 "$G stand['auth']=[auth(20)]; artifacts['artifacts']+=[art('1b-R1',21),art('2-R1c',22)]" "CHECK: captured before the login was proven (customer): 1-R1, blind-2"
check "… early artifact that names no item is shown, not failed" 0 "$G stand['auth']=[auth(20)]; artifacts['artifacts']=[art('flow',5),art('1-R1',21)]" "CHECK: captured before the login was proven (customer): flow"
check "… the round mark isn't an item called R1" 0 "$G manifest['items'].append({'id':'R1','authRole':'none'}); stand['auth']=[auth(20)]; artifacts['artifacts']=[art('setup-R1',5),art('1-R1',21)]" "(customer): setup-R1"
check "… evidence after the closing check" 1 "$G artifacts['artifacts'].append(art('1-R1b',40))" "repeat the end check"
check "… no closing check" 1 "$G $D.pop()" "must close with an OK end check"
check "… login never probed" 1 "$G stand['auth']=[]" "role customer: no OK login probe"
check "… a login no artifact names an item of" 0 "$G manifest['items'].append({'id':'9','authRole':'admin'})" "CHECK: no OK login probe for admin"
check "… evidence of an earlier round isn't looked at" 0 "$G state['roundStartedAt']=1767261840; artifacts['artifacts'].append(art('2-R0',0))" "STAND-READY"
PRE=
# files
check "declared stand.json missing" 1 "state['stand']=d+'/nope.json'" "stand.json"
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
