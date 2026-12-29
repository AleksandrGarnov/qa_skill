#!/usr/bin/env bash
# Self-contained tests for qa-bundle.sh — canonical bundle paths and run-state validation.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
QB="$SCRIPT_DIR/qa-bundle.sh"
pass=0; fail=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    echo "ok   - $desc"; pass=$((pass+1))
  else
    echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1))
  fi
}

assert_match() {
  local desc="$1" pattern="$2" actual="$3"
  if grep -Eq "$pattern" <<< "$actual"; then
    echo "ok   - $desc"; pass=$((pass+1))
  else
    echo "FAIL - $desc"; echo "       pattern:  [$pattern]"; echo "       actual:   [$actual]"; fail=$((fail+1))
  fi
}

tmp="$(mktemp -d)"

after() { rm -rf "$tmp"; }
trap after EXIT

bundle_out="$(bash "$QB" init "$tmp/docs" "Feature/PROJ-123 Login" "Run 01" 2>/dev/null)"
bundle_dir="$(printf '%s\n' "$bundle_out" | sed -n 's/^BUNDLE-DIR: //p')"
manifest_md="$(printf '%s\n' "$bundle_out" | sed -n 's/^MANIFEST-MD: //p')"
manifest_json="$(printf '%s\n' "$bundle_out" | sed -n 's/^MANIFEST-JSON: //p')"
report_md="$(printf '%s\n' "$bundle_out" | sed -n 's/^REPORT-MD: //p')"
report_json="$(printf '%s\n' "$bundle_out" | sed -n 's/^REPORT-JSON: //p')"
artifacts_json="$(printf '%s\n' "$bundle_out" | sed -n 's/^ARTIFACTS-JSON: //p')"
gates_dir="$(printf '%s\n' "$bundle_out" | sed -n 's/^GATES-DIR: //p')"
artifacts_dir="$(printf '%s\n' "$bundle_out" | sed -n 's/^ARTIFACTS-DIR: //p')"

assert_match "init prints sanitized bundle dir" '.*/docs/runs/feature-proj-123-login/run-01$' "$bundle_dir"
assert_eq "init creates bundle dir" "yes" "$(test -d "$bundle_dir" && echo yes || echo no)"
assert_eq "init creates gates dir" "yes" "$(test -d "$gates_dir" && echo yes || echo no)"
assert_eq "init creates artifacts dir" "yes" "$(test -d "$artifacts_dir" && echo yes || echo no)"
journal_md="$(printf '%s\n' "$bundle_out" | sed -n 's/^JOURNAL-MD: //p')"
assert_eq "init seeds the run journal" "yes" "$(grep -q '^## Resume here' "$journal_md" 2>/dev/null && grep -q '^## Left on stand' "$journal_md" && echo yes || echo no)"
printf 'my notes\n' >> "$journal_md"
bash "$QB" init "$tmp/docs" "Feature/PROJ-123 Login" "Run 01" >/dev/null 2>&1
assert_eq "re-init never overwrites the journal" "yes" "$(grep -q 'my notes' "$journal_md" && echo yes || echo no)"
assert_eq "init prints the stand record path" "$gates_dir/stand.json" "$(printf '%s\n' "$bundle_out" | sed -n 's/^STAND-JSON: //p')"
assert_eq "init creates artifacts index" "yes" "$(test -f "$artifacts_json" && echo yes || echo no)"
assert_eq "init pre-creates manifest.md path parent" "yes" "$(test -d "$(dirname "$manifest_md")" && echo yes || echo no)"
assert_match "manifest json path uses bundle dir" '^.*/manifest\.json$' "$manifest_json"
assert_match "report md path uses bundle dir" '^.*/report\.md$' "$report_md"
assert_match "report json path uses bundle dir" '^.*/report\.json$' "$report_json"

paths_out="$(bash "$QB" paths "$tmp/docs" "Feature/PROJ-123 Login" "Run 01" 2>/dev/null)"
assert_eq "paths reuses canonical bundle dir" "$bundle_dir" "$(printf '%s\n' "$paths_out" | sed -n 's/^BUNDLE-DIR: //p')"
assert_eq "paths does not require pre-existing files" "$manifest_md" "$(printf '%s\n' "$paths_out" | sed -n 's/^MANIFEST-MD: //p')"

# --- init creates the run-state ---
pr="$tmp/proj7"; mkdir -p "$pr/.claude/docs"; git -C "$pr" init -q; git -C "$pr" -c user.name=t -c user.email=t@t commit -q --allow-empty -m x
get() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2]))' "$st" "$1"; }
git -C "$pr" branch feature/SHOP-7-login; git -C "$pr" branch feature/SHOP-77-other
st="$pr/.claude/qa-runs/shop-7.json"
out="$(bash "$QB" init "$pr/.claude/docs" SHOP-7 shop-7-r2 2>&1)"
assert_match "init prints the run-state" "^RUN-STATE: .*/proj7/.claude/qa-runs/shop-7.json$" "$out"
assert_eq "it starts as planning, in the run's round" "planning R2" "$(get status) $(get currentRound)"
assert_eq "the branch is the one carrying the key" "feature/SHOP-7-login" "$(get branch)"
assert_eq "a fresh state is complete" "STATE-OK: active run-state is complete" "$(bash "$QB" state validate "$st")"
assert_eq "no resume reminder while planning" "" "$(bash "$QB" state set "$st" branch=feature/x 2>&1 | grep RESUME-EMPTY)"
assert_match "an empty resume point is pointed out once the run starts" "RESUME-EMPTY: write" "$(bash "$QB" state set "$st" status=approved branch=feature/x gates.context=green 2>&1)"
sed -i.bak 's/^<round .*/R2 - checklist frozen - next: step 8/' "$(get journal)"
assert_eq "no reminder when it is written" "" "$(bash "$QB" state set "$st" status=approved 2>&1 | grep RESUME-EMPTY)"
bash "$QB" init "$pr/.claude/docs" SHOP-7 shop-7-r2 >/dev/null 2>&1
assert_eq "re-init keeps the recorded state" "approved feature/x" "$(get status) $(get branch)"
bash "$QB" init "$pr/.claude/docs" SHOP-7 shop-7-r3 >/dev/null 2>&1
assert_eq "a new run of the task takes over, same branch" "shop-7-r3 planning R3 feature/x" "$(get runId) $(get status) $(get currentRound) $(get branch)"
out="$(bash "$QB" init "$pr/.claude/docs" SHOP-7 shop-7-r2 2>&1)"
assert_eq "an old bundle opened again doesn't take the state back" "shop-7-r3" "$(get runId)"
assert_match "and says so" "^STATE-KEPT:" "$out"
python3 -I - "$st" <<'PY'
import json,sys; s=json.load(open(sys.argv[1])); s['roundStartedAt']=1; json.dump(s,open(sys.argv[1],'w'))
PY
bash "$QB" state set "$st" status=running >/dev/null; assert_eq "status alone keeps the round's clock" "1" "$(get roundStartedAt)"
bash "$QB" state set "$st" currentRound=R4 >/dev/null; assert_eq "a new round restarts it" "yes" "$([ "$(get roundStartedAt)" -gt 1 ] && echo yes)"
bash "$QB" state set "$st" stopped="wait for the fix" >/dev/null
assert_eq "stopping keeps the status" "running wait for the fix" "$(get status) $(get stopped)"
assert_match "resume says who stopped it and why" "STOPPED BY THE USER: wait for the fix" "$(bash "$QB" resume "$st")"
bash "$QB" state set "$st" status=running >/dev/null; assert_eq "going on clears the mark" "None None" "$(get stopped) $(get stoppedAt)"
bash "$QB" state set "$st" early="red diff, back to the developer" >/dev/null
assert_match "resume says the round ended early" "ENDED EARLY: red diff, back to the developer" "$(bash "$QB" resume "$st")"
bash "$QB" state set "$st" status=running >/dev/null; assert_eq "running again clears it" "None" "$(get early)"
bash "$QB" state set "$st" bundleDir=/x >/dev/null 2>&1; assert_eq "paths can't be edited" "2" "$?"
base="$(git -C "$pr" rev-parse --abbrev-ref HEAD)"; c0="$(git -C "$pr" rev-parse HEAD)"
bash "$QB" state set "$st" merged="$base@$c0" >/dev/null; assert_eq "merged is recorded when the commit is in the branch" "$base@$c0" "$(get merged)"
bash "$QB" state set "$st" currentRound=R5 >/dev/null; assert_eq "a new round clears merged" "None" "$(get merged)"
bash "$QB" state set "$st" merged="$base@$c0" >/dev/null; bash "$QB" state set "$st" branch=feature/fix >/dev/null; assert_eq "another branch clears merged" "None" "$(get merged)"
c1="$(git -C "$pr" -c user.name=t -c user.email=t@t commit-tree -p HEAD -m x "HEAD^{tree}")"
bash "$QB" state set "$st" merged="$base@$c1" >/dev/null 2>&1; assert_eq "a commit outside the branch is refused" "1" "$?"
bash "$QB" state set "$st" merged=yes >/dev/null 2>&1; assert_eq "merged needs branch@commit" "1" "$?"
git -C "$pr" branch feature/SHOP-8-a; git -C "$pr" branch feature/SHOP-8-b; st="$pr/.claude/qa-runs/shop-8.json"
bash "$QB" init "$pr/.claude/docs" SHOP-8 shop-8-r1 >/dev/null 2>&1; assert_eq "several candidate branches -> left empty" "" "$(get branch)"
bash "$QB" init "$pr/.claude/docs" SHOP-8 shop-8-r1 feature/SHOP-8-b >/dev/null 2>&1; assert_eq "filled in when given later" "feature/SHOP-8-b" "$(get branch)"

# --- next-round: a new round gets its own bundle ---
nr() { env -u CLAUDE_PROJECT_DIR bash "$QB" next-round "$st" 2>&1; }
st="$pr/.claude/qa-runs/shop-9.json"
b1="$(bash "$QB" init "$pr/.claude/docs" SHOP-9 r1-20260101 feature/SHOP-9 2>/dev/null | sed -n 's/^BUNDLE-DIR: //p')"
assert_match "no report yet -> refused" "^NEXT-ROUND-FAIL: r1-20260101 has no report yet" "$(nr)"
printf '## Items\n| 1 | a |\nchanged after freeze: 1 — user: "ok"\nre-test scope: reduced by user — "only 1"\n## Exit criteria\n- [x] 0 blockers\n' > "$b1/manifest.md"
echo '{"items":[{"id":"1"}]}' > "$b1/manifest.json"; echo '{"verdict":"NO-GO"}' > "$b1/report.json"; mkdir "$b1/prompts"; echo go > "$b1/prompts/a.md"
printf '# j\n## Resume here\nR1 done\n## Left on stand\n| What | Where | Created | Status |\n|---|---|---|---|\n| user A | db | 1 | kept: for R2 |\n| flag B | cfg | 2 | reverted |\n## Log\n- x\n' > "$b1/journal.md"
python3 -I - "$st" <<'PY'
import json,sys; s=json.load(open(sys.argv[1])); del s['freeze']; s.update(status='verdict',standAddress='192.0.2.5'); json.dump(s,open(sys.argv[1],'w'))
PY
assert_match "a finished bundle can't be given another round" "STATE-FAIL: r1-20260101 already has .*next-round" "$(bash "$QB" state set "$st" status=running currentRound=R2 2>&1)"
assert_eq "and stays as it was" "verdict R1" "$(get status) $(get currentRound)"
out="$(nr)"; b2="$(get bundleDir)"
assert_eq "the run-state moves to the new round" "shop-9-r2 planning R2 feature/SHOP-9 192.0.2.5" "$(get runId) $(get status) $(get currentRound) $(get branch) $(get standAddress)"
assert_eq "this version's gates apply to it" "$b2/gates/freeze.json" "$(get freeze)"
assert_match "says what came along" "^CARRIED: manifest.md, manifest.json, prompts, 1 row" "$out"
assert_eq "the old round's changes, cuts and ticks don't" "0 1" "$(grep -cE 'after freeze|re-test scope|\[x\]' "$b2/manifest.md") $(grep -c '^- \[ \] 0 blockers' "$b2/manifest.md")"
assert_eq "what is still on the stand does" "1 0" "$(grep -c '^| user A' "$b2/journal.md") $(grep -c 'flag B' "$b2/journal.md")"
assert_eq "no report in the new round, the old one untouched" "no NO-GO" "$([ -e "$b2/report.json" ] && echo yes || echo no) $(jq -r .verdict "$b1/report.json")"
echo '{"verdict":"NO-GO"}' > "$b2/report.json"; nr >/dev/null; assert_eq "and the round after it" "shop-9-r3 R3" "$(get runId) $(get currentRound)"

cat > "$tmp/state_good.json" <<JSON
{
  "schemaVersion": 1,
  "runId": "run-01",
  "status": "approved",
  "branch": "feature/PROJ-123-login",
  "bundleDir": "$bundle_dir",
  "manifest": "$manifest_md",
  "manifestMd": "$manifest_md",
  "manifestJson": "$manifest_json",
  "report": "$report_md",
  "reportMd": "$report_md",
  "reportJson": "$report_json",
  "artifactsIndexJson": "$artifacts_json",
  "currentRound": "R1",
  "gates": {
    "context": "pending",
    "coverage": "pending",
    "report": "pending",
    "evidence": "pending"
  }
}
JSON

validate_good="$(bash "$QB" state validate "$tmp/state_good.json" 2>/dev/null)"
assert_eq "state validate passes for richer state" "STATE-OK: active run-state is complete" "$validate_good"

cat > "$tmp/state_bad.json" <<JSON
{
  "schemaVersion": 1,
  "runId": "run-01",
  "status": "approved",
  "branch": "feature/PROJ-123-login",
  "manifest": "$manifest_md",
  "report": "$report_md"
}
JSON

bash "$QB" state validate "$tmp/state_bad.json" >/dev/null 2>&1
assert_eq "state validate fails on missing required fields" "1" "$?"

bash "$QB" mystery >/dev/null 2>&1
assert_eq "unknown command exits 2" "2" "$?"

# resume — the restart packet for a fresh session: state + paths + Resume here / Left on stand, never the log
journal_md="$bundle_dir/journal.md"
printf '# Run journal — PROJ-123 / run-01\n## Resume here\nR1 · last done: item 4 · next: step 8 item 5\n## Left on stand\n| What | Where / id | Created (step / item) | Status |\n|---|---|---|---|\n| test user | uid 7 | 8 / #2 | open |\n## Log (append-only, UTC)\n- 10:14 UTC · dev: "SECRET-LOG-LINE"\n' > "$journal_md"
python3 - "$tmp/state_good.json" "$journal_md" "$tmp/state_resume.json" <<'PY'
import json, sys
s = json.load(open(sys.argv[1])); s["journal"] = sys.argv[2]
json.dump(s, open(sys.argv[3], "w"))
PY
resume_out="$(bash "$QB" resume "$tmp/state_resume.json" 2>/dev/null)"; resume_rc=$?
assert_eq "resume exits 0 for a run-state with a journal" "0" "$resume_rc"
assert_match "resume prints run, branch and round" '^RUN: run-01 · branch feature/PROJ-123-login · round R1' "$resume_out"
assert_match "resume prints the manifest path" "MANIFEST-MD: $manifest_md" "$resume_out"
assert_match "resume prints the Resume here body" 'next: step 8 item 5' "$resume_out"
assert_match "resume prints open stand rows" '\| test user \| uid 7 \| 8 / #2 \| open \|' "$resume_out"
if grep -q 'SECRET-LOG-LINE' <<< "$resume_out"; then
  echo "FAIL - resume leaves the append-only log out"; fail=$((fail+1))
else echo "ok   - resume leaves the append-only log out"; pass=$((pass+1)); fi

bash "$QB" resume "$tmp/nope.json" >/dev/null 2>&1
assert_eq "resume with no run-state exits 1 (fresh run)" "1" "$?"
bash "$QB" resume "$tmp/state_good.json" >/dev/null 2>&1
assert_eq "resume with no journal declared exits 1" "1" "$?"
bash "$QB" resume >/dev/null 2>&1
assert_eq "resume without args exits 2" "2" "$?"

# --- state-path / runs: one run-state per task ---
assert_eq "state-path slugs the task" "/p/.claude/qa-runs/shop-1748.json" "$(bash "$QB" state-path /p/ SHOP-1748)"
proj="$tmp/proj"; mkdir -p "$proj/.claude/qa-runs"
assert_eq "runs on an empty project -> RUNS-NONE" "RUNS-NONE" "$(bash "$QB" runs "$proj")"
printf '{"runId":"pay-1-r1","branch":"develop","currentRound":"R1","status":"approved"}' > "$proj/.claude/qa-runs/pay-1.json"
printf '{"runId":"pay-2-r2","branch":"develop","currentRound":"R2","status":"verdict"}' > "$proj/.claude/qa-run.json"
runs_out="$(bash "$QB" runs "$proj")"
case "$runs_out" in *"pay-1-r1 · branch develop · round R1 · status approved"*"pay-2-r2"*) echo "ok   - runs lists per-task and legacy run-states"; pass=$((pass+1));;
  *) echo "FAIL - runs lists per-task and legacy run-states"; echo "       got: [$runs_out]"; fail=$((fail+1));; esac

assert_eq "state-path: a legacy run of THIS task keeps its file" "$proj/.claude/qa-run.json" "$(bash "$QB" state-path "$proj" PAY-2)"
assert_eq "state-path: a legacy run of ANOTHER task is not taken" "$proj/.claude/qa-runs/pay-3.json" "$(bash "$QB" state-path "$proj" PAY-3)"


# --- init keeps QA files out of git (local exclude, not .gitignore) ---
gr="$tmp/gitrepo"; git init -q "$gr"
bash "$QB" init "$gr/.claude/test-docs" PAY-9 pay-9-r1 >/dev/null
( cd "$gr" && git check-ignore -q .claude/test-docs ) && r=ignored || r=tracked
assert_eq "init excludes the docs dir from git" "ignored" "$r"
mkdir -p "$gr/.claude/qa-runs"; ( cd "$gr" && git check-ignore -q .claude/qa-runs ) && r=ignored || r=tracked
assert_eq "init excludes qa-runs from git" "ignored" "$r"
assert_eq "no .gitignore written into the project" "no" "$([ -f "$gr/.gitignore" ] && echo yes || echo no)"
bash "$QB" init "$gr/.claude/test-docs" PAY-9 pay-9-r1 >/dev/null
assert_eq "exclude entries not duplicated" "1" "$(grep -c '^.claude/qa-runs/$' "$gr/.git/info/exclude")"

# --- worktree: a private detached checkout per task, reused and moved, then removed ---
repo="$tmp/repo"; git init -q "$repo"; git -C "$repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m one
c1="$(git -C "$repo" rev-parse HEAD)"; git -C "$repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m two
c2="$(git -C "$repo" rev-parse HEAD)"
wt_out="$(QA_WORKTREES="$tmp/wts" bash "$QB" worktree "$repo" PAY-1 "$c1")"
wt="${wt_out#WORKTREE: }"
assert_eq "worktree checks out the task commit" "$c1" "$(git -C "$wt" rev-parse HEAD)"
QA_WORKTREES="$tmp/wts" bash "$QB" worktree "$repo" PAY-1 "$c2" >/dev/null
assert_eq "worktree is reused and moved to a new commit" "$c2" "$(git -C "$wt" rev-parse HEAD)"
assert_eq "main working copy untouched" "$c2" "$(git -C "$repo" rev-parse HEAD)"
QA_WORKTREES="$tmp/wts" bash "$QB" worktree-remove "$repo" PAY-1 >/dev/null
[ -d "$wt" ] && r=present || r=gone
assert_eq "worktree-remove deletes it" "gone" "$r"

# --- scratch-merge: the task together with other branches, nothing moves in the repo ---
g() { git -C "$repo" -c user.email=t@t -c user.name=t "$@"; }
base_br="$(git -C "$repo" rev-parse --abbrev-ref HEAD)"
g checkout -q -b fa; echo a > "$repo/a"; g add a; g commit -qm a
g checkout -q -b fb "$base_br"; echo b > "$repo/b"; g add b; g commit -qm b
g checkout -q -b fc "$base_br"; echo c > "$repo/a"; g add a; g commit -qm c; g checkout -q "$base_br"
sm() { QA_WORKTREES="$tmp/wts" bash "$QB" scratch-merge "$repo" PAY-1 "$@" 2>/dev/null; }
out="$(sm fa fb)"; rc=$?; mw="$(sed -n 's/^WORKTREE: //p' <<< "$out")"
assert_eq "scratch-merge -> both branches' files" "0 a b" "$rc $(cat "$mw/a") $(cat "$mw/b")"
assert_eq "scratch-merge leaves HEAD detached" "HEAD" "$(git -C "$mw" rev-parse --abbrev-ref HEAD)"
assert_eq "scratch-merge moves no branch" "$(git -C "$repo" rev-parse fa^)" "$(git -C "$repo" rev-parse "$base_br")"
out="$(sm fa fc)"; rc=$?
assert_eq "conflict -> exit 1, file named" "1 yes" "$rc $(grep -q 'conflicts in: a' <<< "$out" && echo yes)"
assert_eq "conflict leaves the worktree clean" "" "$(git -C "$mw" status --porcelain)"
sm fa >/dev/null; assert_eq "scratch-merge without another branch -> usage" "2" "$?"
QA_WORKTREES="$tmp/wts" bash "$QB" worktree-remove "$repo" PAY-1 >/dev/null
assert_eq "worktree-remove takes the merged one too" "gone" "$([ -d "$mw" ] && echo present || echo gone)"

# --- log: a journal line with the real time ---
mkdir -p "$tmp/lp/.claude"; bash "$QB" init "$tmp/lp/.claude/test-docs" L-1 l-1-r1 b >/dev/null
ls_="$(bash "$QB" state-path "$tmp/lp" L-1)"; lj="$tmp/lp/.claude/test-docs/runs/l-1/l-1-r1/journal.md"
before="$(date -u +%Y-%m-%dT%H:%MZ)"; printf 'no newline at the end' >> "$lj"
bash "$QB" log "$ls_" "NOISE: 10:00-10:05 | app.log" "$(printf 'two\nlines')" >/dev/null; line="$(tail -n 1 "$lj")"; after="$(date -u +%Y-%m-%dT%H:%MZ)"
assert_eq "log appends one line of its own" "NOISE: 10:00-10:05 | app.log two lines" "${line#- * }"
stamp="$(cut -d' ' -f2 <<< "$line")"
assert_eq "… stamped with the current UTC time" "yes" "$([[ ! "$stamp" < "$before" && ! "$stamp" > "$after" ]] && echo yes || echo "$stamp")"
bash "$QB" log "$ls_" >/dev/null 2>&1; assert_eq "log without text -> usage" "2" "$?"
bash "$QB" log "$tmp/none.json" x >/dev/null 2>&1; assert_eq "log without a journal -> 1" "1" "$?"

# --- the sessions that work on the run ---
as() { CLAUDE_CODE_SESSION_ID="$1" bash "$QB" "${@:2}" >/dev/null; }
who() { jq -r '.sessions | join(" ")' "$(bash "$QB" state-path "$tmp/lp" L-2)"; }
as one init "$tmp/lp/.claude/test-docs" L-2 l-2-r1 b; assert_eq "init writes the session down" "one" "$(who)"
as one init "$tmp/lp/.claude/test-docs" L-2 l-2-r1 b; assert_eq "once" "one" "$(who)"
as two state set "$(bash "$QB" state-path "$tmp/lp" L-2)" status=running; assert_eq "a session that resumes the run is added" "one two" "$(who)"
as three state set "$(bash "$QB" state-path "$tmp/lp" L-2)" gates.report=pending; assert_eq "one that only touches a field isn't" "one two" "$(who)"
as four init "$tmp/lp/.claude/test-docs" L-2 l-2-r2 b; assert_eq "a new round keeps them" "one two four" "$(who)"

echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
