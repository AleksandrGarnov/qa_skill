#!/usr/bin/env bash
# Self-contained tests for finalize-gate.sh (PreToolUse hook handler that blocks merge/push
# until the QA gates are green). Feeds a PreToolUse JSON on stdin + a QA_RUN_STATE file.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATE="$SCRIPT_DIR/finalize-gate.sh"
pass=0; fail=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
# rc <command> [state-file]
rc() {
  local cmd="$1" state="${2:-}"
  local json; json="$(printf '{"tool_name":"Bash","tool_input":{"command":"%s"},"cwd":"/tmp"}' "$cmd")"
  if [ -n "$state" ]; then printf '%s' "$json" | QA_RUN_STATE="$state" bash "$GATE" >/dev/null 2>&1
  else printf '%s' "$json" | QA_RUN_STATE="/nonexistent/qa-run.json" bash "$GATE" >/dev/null 2>&1; fi
  echo "$?"
}

tmp="$(mktemp -d)"

# --- fixtures: a GREEN manifest + report (all three gates pass) ---
cat > "$tmp/manifest.md" <<'MD'
# Checklist manifest
## Context
### Discussion — GitHub PR + Jira
PR #3146: reviewer flagged Redis desync. Jira: dev says repair runs on worker.
### Prior tests
FRESH — first test (prior-tests.sh = NONE)
### Research (Exa)
Octane RollbackOpenTransactions leaks tx across requests -> item 1.
### Adversarial
Landed: double-spend via concurrent /charge -> item 1 (repro test attached). Not landed: negative amount rejected.
### Scope & impact (Jira ↔ diff)
scope: match | AC1 charge debits once -> item 1
impact: [FACT] balance read by /history | evidence: app/history.py:40 -> item 1
## Journeys
| J | Actor | Action | Outcome |
|---|-------|--------|---------|
| J1 | customer | charge/refund | balance correct |
## Items
| ID | Journey | Technique | What to run | Expected | Expected source |
|----|---------|-----------|-------------|----------|-----------------|
| 1 | J1 | boundary | `curl /charge` | balance-10 | hand calc: 100-10 |
| 2 | J1 | equivalence | `curl /refund` | balance+refund | invariant: refund credits back |
## Technique coverage
| Technique | Coverage claim |
|-----------|----------------|
| boundary | 4 classes: min-1/min/max/max+1 |
MD

cat > "$tmp/report_green.md" <<'MD'
# Test Report
**Prior-test basis:** FRESH
## Checklist results
| # | Item | How run | Result | Evidence | Round | Actual |
|---|------|---------|--------|----------|-------|--------|
| 1 | charge | `curl /charge` | pass | observed-data | R1 | balance=90 |
| 2 | refund | `curl /refund` | pass | observed-data | R1 | balance=110 |
## Verdict
GO
MD

# report where item 1 was skipped (not executed)
cat > "$tmp/report_skipreq.md" <<'MD'
# Test Report
**Prior-test basis:** FRESH
## Checklist results
| # | Item | How run | Result | Evidence | Round | Actual |
|---|------|---------|--------|----------|-------|--------|
| 1 | charge | `curl /charge` | not executed | n/a | R1 | - |
| 2 | refund | `curl /refund` | pass | observed-data | R1 | balance=110 |
## Verdict
GO
MD

# report missing item 1 entirely (coverage + required both fail)
cat > "$tmp/report_missing.md" <<'MD'
# Test Report
**Prior-test basis:** FRESH
## Checklist results
| # | Item | How run | Result | Evidence | Round | Actual |
|---|------|---------|--------|----------|-------|--------|
| 2 | refund | `curl /refund` | pass | observed-data | R1 | balance=110 |
## Verdict
GO
MD

mkdir -p "$tmp/runs/feature-x/run-01"
cat > "$tmp/manifest.json" <<'JSON'
{
  "schemaVersion": 1,
  "items": [
    {"id": "1", "journeyRef": "J1", "acRefs": ["AC1"], "criticalPath": true},
    {"id": "2", "journeyRef": "J1", "acRefs": ["AC2"], "criticalPath": false}
  ],
  "acceptanceCriteria": [
    {"id": "AC1", "kind": "runtime"},
    {"id": "AC2", "kind": "runtime"}
  ]
}
JSON
cat > "$tmp/report.json" <<'JSON'
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "pass", "evidenceType": "api-response", "round": "R1", "rawQuote": "HTTP 200 balance=90", "artifactRefs": ["api-R1-1"]},
    {"itemId": "2", "result": "pass", "evidenceType": "observed-data", "round": "R1", "rawQuote": "balance=110", "artifactRefs": ["api-R1-2"]}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "pass", "coveringItemIds": ["1"]},
    {"acId": "AC2", "status": "pass", "coveringItemIds": ["2"]}
  ],
  "independentReexecution": [
    {"itemId": "1", "status": "agree", "artifactRefs": ["reexec-R1-1"]}
  ]
}
JSON
cat > "$tmp/runs/feature-x/run-01/artifacts.json" <<JSON
{
  "artifacts": [
    {"id": "api-R1-1", "path": "$tmp/api-R1-1.txt", "kind": "api"},
    {"id": "api-R1-2", "path": "$tmp/api-R1-2.txt", "kind": "observed-data"},
    {"id": "reexec-R1-1", "path": "$tmp/reexec-R1-1.txt", "kind": "independent-reexecution"}
  ]
}
JSON
printf 'HTTP 200 balance=90\n' > "$tmp/api-R1-1.txt"
printf 'balance=110\n' > "$tmp/api-R1-2.txt"
printf 'independent rerun agrees\n' > "$tmp/reexec-R1-1.txt"

state() { printf '{"manifest":"%s","report":"%s","branch":"feature/x"}' "$tmp/manifest.md" "$1" > "$tmp/state.json"; echo "$tmp/state.json"; }
state_rich() {
  printf '{"schemaVersion":1,"runId":"run-01","status":"approved","branch":"feature/x","bundleDir":"%s","manifest":"%s","manifestMd":"%s","manifestJson":"%s","report":"%s","reportMd":"%s","reportJson":"%s","artifactsIndexJson":"%s","currentRound":"R1","gates":{"context":"pending","coverage":"pending","report":"pending","evidence":"pending"}}' \
    "$tmp/runs/feature-x/run-01" "$tmp/manifest.md" "$tmp/manifest.md" "$2" "$1" "$1" "$3" "$tmp/runs/feature-x/run-01/artifacts.json" > "$tmp/state_rich.json"
  echo "$tmp/state_rich.json"
}

# Non-git command -> allow (0), even with a red run-state
assert_eq "non-git command -> allow (0)" "0" "$(rc "ls -la" "$(state "$tmp/report_skipreq.md")")"

# git merge but NO run-state -> allow (0): no QA in progress
assert_eq "git merge, no run-state -> allow (0)" "0" "$(rc "git merge feature/x")"

# git merge + GREEN run-state -> allow (0)
assert_eq "git merge, all gates green -> allow (0)" "0" "$(rc "git merge feature/x" "$(state "$tmp/report_green.md")")"

# richer sidecar-aware run-state also requires structured evidence to be green
assert_eq "git merge, richer sidecar state -> allow (0)" "0" "$(rc "git merge feature/x" "$(state_rich "$tmp/report_green.md" "$tmp/manifest.json" "$tmp/report.json")")"

cat > "$tmp/report_bad_evidence.json" <<'JSON'
{
  "schemaVersion": 1,
  "results": [
    {"itemId": "1", "result": "pass", "evidenceType": "unit:mocked", "round": "R1", "rawQuote": "mock says ok", "artifactRefs": []},
    {"itemId": "2", "result": "pass", "evidenceType": "observed-data", "round": "R1", "rawQuote": "balance=110", "artifactRefs": ["api-R1-2"]}
  ],
  "acMatrix": [
    {"acId": "AC1", "status": "pass", "coveringItemIds": ["1"]},
    {"acId": "AC2", "status": "pass", "coveringItemIds": ["2"]}
  ],
  "independentReexecution": [
    {"itemId": "1", "status": "agree", "artifactRefs": ["reexec-R1-1"]}
  ]
}
JSON
assert_eq "git merge, richer state with red evidence gate -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$(state_rich "$tmp/report_green.md" "$tmp/manifest.json" "$tmp/report_bad_evidence.json")")"

# git merge + run-state where an item was 'not executed' -> BLOCK (2)
assert_eq "git merge, item not executed -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$(state "$tmp/report_skipreq.md")")"

# git push + run-state with a dropped item (coverage fail) -> BLOCK (2)
assert_eq "git push, checklist item dropped -> BLOCK (2)" "2" "$(rc "git push origin develop" "$(state "$tmp/report_missing.md")")"

# gh pr merge + a not-executed item -> BLOCK (2)
assert_eq "gh pr merge, item not executed -> BLOCK (2)" "2" "$(rc "gh pr merge 42 --squash" "$(state "$tmp/report_skipreq.md")")"

# git merge + run-state but the report file doesn't exist yet -> BLOCK (2)
assert_eq "git merge, no report yet -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$(state "$tmp/nope_report.md")")"

# git merge + run-state but manifest missing -> BLOCK (2)
printf '{"manifest":"%s","report":"%s"}' "$tmp/nope_manifest.md" "$tmp/report_green.md" > "$tmp/state_nomani.json"
assert_eq "git merge, manifest missing -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$tmp/state_nomani.json")"

# richer state with declared manifestJson missing on disk -> BLOCK (2)
printf '{"schemaVersion":1,"runId":"run-01","status":"approved","branch":"feature/x","bundleDir":"%s","manifest":"%s","manifestMd":"%s","manifestJson":"%s","report":"%s","reportMd":"%s","reportJson":"%s","artifactsIndexJson":"%s","currentRound":"R1","gates":{"context":"pending","coverage":"pending","report":"pending","evidence":"pending"}}' \
  "$tmp/runs/feature-x/run-01" "$tmp/manifest.md" "$tmp/manifest.md" "$tmp/nope_manifest.json" "$tmp/report_green.md" "$tmp/report_green.md" "$tmp/report.json" "$tmp/runs/feature-x/run-01/artifacts.json" > "$tmp/state_missing_manifest_json.json"
assert_eq "git merge, declared manifestJson missing -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$tmp/state_missing_manifest_json.json")"

# richer state with missing artifacts index -> BLOCK (2)
printf '{"schemaVersion":1,"runId":"run-01","status":"approved","branch":"feature/x","bundleDir":"%s","manifest":"%s","manifestMd":"%s","manifestJson":"%s","report":"%s","reportMd":"%s","reportJson":"%s","artifactsIndexJson":"%s","currentRound":"R1","gates":{"context":"pending","coverage":"pending","report":"pending","evidence":"pending"}}' \
  "$tmp/runs/feature-x/run-01" "$tmp/manifest.md" "$tmp/manifest.md" "$tmp/manifest.json" "$tmp/report_green.md" "$tmp/report_green.md" "$tmp/report.json" "$tmp/nope_artifacts.json" > "$tmp/state_missing_artifacts.json"
assert_eq "git merge, richer state missing artifacts index -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$tmp/state_missing_artifacts.json")"

# BYPASS-11: a sidecar-aware run-state (schemaVersion/manifestJson set) with an EMPTY reportJson
# must not silently opt out of the evidence gate -> BLOCK (2), not allow.
printf '{"schemaVersion":1,"runId":"run-01","status":"approved","branch":"feature/x","bundleDir":"%s","manifest":"%s","manifestMd":"%s","manifestJson":"%s","report":"%s","reportMd":"%s","reportJson":"","artifactsIndexJson":"%s","currentRound":"R1","gates":{"context":"pending","coverage":"pending","report":"pending","evidence":"pending"}}' \
  "$tmp/runs/feature-x/run-01" "$tmp/manifest.md" "$tmp/manifest.md" "$tmp/manifest.json" "$tmp/report_green.md" "$tmp/report_green.md" "$tmp/runs/feature-x/run-01/artifacts.json" > "$tmp/state_empty_reportjson.json"
assert_eq "sidecar-aware but empty reportJson -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$tmp/state_empty_reportjson.json")"

# --- Test-Gap (GAP) gate: engages only when the run-state freezes a surfaces list ---
cat > "$tmp/surfaces.txt" <<'TXT'
app/Wallet.php::charge
app/Wallet.php::refund
TXT
# manifest WITH a coverage section mapping every surface -> GAP passes
cat > "$tmp/manifest_gap.md" <<'MD'
# Checklist manifest
## Context
### Discussion — GitHub PR + Jira
PR #3146: reviewer flagged Redis desync. Jira: dev says repair runs on worker.
### Prior tests
FRESH — first test (prior-tests.sh = NONE)
### Research (Exa)
Octane leaks tx across requests -> item 1.
### Adversarial
Landed: double-spend via concurrent /charge -> item 1. Not landed: negative amount rejected.
### Scope & impact (Jira ↔ diff)
scope: match | AC1 charge debits once -> item 1
impact: [FACT] balance read by /history | evidence: app/history.py:40 -> item 1
## Journeys
| J | Actor | Action | Outcome |
|---|-------|--------|---------|
| J1 | customer | charge/refund | balance correct |
## Items
| ID | Journey | Technique | What to run | Expected | Expected source |
|----|---------|-----------|-------------|----------|-----------------|
| 1 | J1 | boundary | `curl /charge` | balance-10 | hand calc: 100-10 |
| 2 | J1 | equivalence | `curl /refund` | balance+refund | invariant: refund credits back |
## Technique coverage
| Technique | Coverage claim |
|-----------|----------------|
| boundary | 4 classes: min-1/min/max/max+1 |
## Changed-surface coverage
| Changed surface | Covered by items | Notes |
|-----------------|------------------|-------|
| app/Wallet.php::charge | 1 | |
| app/Wallet.php::refund | 2 | |
MD
state_surf() { printf '{"manifest":"%s","report":"%s","surfaces":"%s","branch":"feature/x"}' "$1" "$tmp/report_green.md" "$2" > "$tmp/state_surf.json"; echo "$tmp/state_surf.json"; }

# green manifest + coverage section covering all surfaces -> allow (0)
assert_eq "git merge, GAP mapped -> allow (0)" "0" "$(rc "git merge feature/x" "$(state_surf "$tmp/manifest_gap.md" "$tmp/surfaces.txt")")"
# manifest WITHOUT a coverage section but surfaces frozen -> GAP red -> BLOCK (2)
assert_eq "git merge, surfaces frozen but no coverage section -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$(state_surf "$tmp/manifest.md" "$tmp/surfaces.txt")")"
# a run-state with a surfaces path that doesn't exist on disk -> GAP skipped (backward-compatible) -> allow (0)
assert_eq "git merge, surfaces path missing -> GAP skipped, allow (0)" "0" "$(rc "git merge feature/x" "$(printf '{"manifest":"%s","report":"%s","surfaces":"%s","branch":"feature/x"}' "$tmp/manifest_gap.md" "$tmp/report_green.md" "$tmp/nope_surfaces.txt" > "$tmp/state_nosurf.json"; echo "$tmp/state_nosurf.json")")"

# --- Run-journal (JOURNAL) gate: engages only when run-state declares a journal ---
state_jr() { printf '{"manifest":"%s","report":"%s","journal":"%s","branch":"feature/x"}' "$tmp/manifest.md" "$tmp/report_green.md" "$1" > "$tmp/state_jr.json"; echo "$tmp/state_jr.json"; }
printf '# Run journal\n## Resume here\ndone — verdict GO\n## Left on stand\n| What | Where | Created | Status |\n|---|---|---|---|\n| user | uid 1 | 8 / #1 | reverted |\n' > "$tmp/journal_ok.md"
printf '# Run journal\n## Resume here\nnext: item 2\n## Left on stand\n| What | Where | Created | Status |\n|---|---|---|---|\n| flag on | admin | 8 / #2 | open |\n' > "$tmp/journal_open.md"
assert_eq "journal declared + clean -> allow (0)" "0" "$(rc "git merge feature/x" "$(state_jr "$tmp/journal_ok.md")")"
assert_eq "journal declared + stand row open -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$(state_jr "$tmp/journal_open.md")")"
assert_eq "journal declared but file missing -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$(state_jr "$tmp/nope_journal.md")")"

# --- Stand (STAND) gate: engages only when the run-state declares stand.json ---
state_stand() { python3 -I - "$(state_rich "$tmp/report_green.md" "$tmp/manifest_roles.json" "$tmp/report_http.json")" "$1" <<'STATE'
import json, sys
s = json.load(open(sys.argv[1])); s['stand'] = sys.argv[2]
out = sys.argv[1].replace('state_rich', 'state_stand'); json.dump(s, open(out, 'w')); print(out)
STATE
}
jq '.items[].authRole = "none"' "$tmp/manifest.json" > "$tmp/manifest_roles.json"
jq '.results[0].httpStatus = 200' "$tmp/report.json" > "$tmp/report_http.json"
sb="$tmp/standb"; mkdir -p "$sb"; printf 'deadbee' > "$tmp/version.txt"
bash "$SCRIPT_DIR/verify-deploy.sh" "file://$tmp/version.txt" deadbee --bundle "$sb" --phase start --round R1 >/dev/null
assert_eq "stand declared, no end check -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$(state_stand "$sb/gates/stand.json")")"
bash "$SCRIPT_DIR/verify-deploy.sh" "file://$tmp/version.txt" deadbee --bundle "$sb" --phase end --round R1 >/dev/null
assert_eq "stand declared + same build at the end -> allow (0)" "0" "$(rc "git merge feature/x" "$(state_stand "$sb/gates/stand.json")")"
assert_eq "stand declared but file missing -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$(state_stand "$tmp/nope_stand.json")")"

# --- Learned-risk (LEARNED) gate: engages only when run-state has knowledge + surfaces ---
cat > "$tmp/kb.md" <<'MD'
# QA knowledge base
| # | Component / area | Recurring risk (category) | Required technique / check | Freq | Learned from |
|---|------------------|---------------------------|----------------------------|------|--------------|
| 1 | Wallet | concurrency / in-the-window | state-transition all-transitions | 3 | ESC-01 |
MD
state_know() { printf '{"manifest":"%s","report":"%s","surfaces":"%s","knowledge":"%s","branch":"feature/x"}' "$1" "$tmp/report_green.md" "$tmp/surfaces.txt" "$2" > "$tmp/state_know.json"; echo "$tmp/state_know.json"; }

# surfaces.txt touches app/Wallet.php -> Wallet risk in play; manifest_gap.md has no ## Learned risks -> BLOCK
assert_eq "knowledge set, Wallet risk unaddressed -> BLOCK (2)" "2" "$(rc "git merge feature/x" "$(state_know "$tmp/manifest_gap.md" "$tmp/kb.md")")"

# same manifest + a ## Learned risks row addressing Wallet -> all gates green -> allow (0)
cp "$tmp/manifest_gap.md" "$tmp/manifest_gap_learned.md"
cat >> "$tmp/manifest_gap_learned.md" <<'MD'
## Learned risks
| # | Component | Recurring risk | Addressed by (items / technique) or N/A — reason |
|---|-----------|----------------|--------------------------------------------------|
| 1 | Wallet | concurrency / in-the-window | I1 — state-transition all-transitions |
MD
assert_eq "knowledge set, Wallet risk addressed -> allow (0)" "0" "$(rc "git merge feature/x" "$(state_know "$tmp/manifest_gap_learned.md" "$tmp/kb.md")")"

# knowledge path missing on disk -> LEARNED skipped (backward-compatible) -> allow (0)
assert_eq "knowledge path missing -> LEARNED skipped, allow (0)" "0" "$(rc "git merge feature/x" "$(state_know "$tmp/manifest_gap_learned.md" "$tmp/nope_kb.md")")"

# --- branch scoping + robust command detection (bug: blocked unrelated branches / regex bypass) ---
mkrepo() { git init -q "$1"; git -C "$1" config user.email t@t.t; git -C "$1" config user.name t; git -C "$1" checkout -q -b "$2"; git -C "$1" commit -q --allow-empty -m init; }
rc_cwd() { printf '{"tool_name":"Bash","tool_input":{"command":"%s"},"cwd":"%s"}' "$1" "$3" | QA_RUN_STATE="$2" bash "$GATE" >/dev/null 2>&1; echo "$?"; }

repoA="$tmp/repoA"; mkrepo "$repoA" "feature/A"
repoB="$tmp/repoB"; mkrepo "$repoB" "feature/B"
# QA run is for feature/A, report not written yet (would block)
printf '{"manifest":"%s","report":"%s","branch":"feature/A"}' "$tmp/manifest.md" "$tmp/nope.md" > "$tmp/state_A.json"
stA="$tmp/state_A.json"

# THE BUG: pushing a different branch (HEAD=feature/B) while feature/A's QA runs -> allow (0)
assert_eq "push on a different branch than the QA run -> allow (0)" "0" "$(rc_cwd "git push origin feature/B" "$stA" "$repoB")"
# the QA branch into another one, no report -> BLOCK (2)
assert_eq "push of the QA branch into main, no report -> BLOCK (2)" "2" "$(rc_cwd "git push origin feature/A:main" "$stA" "$repoA")"
# SAFETY (no bypass): HEAD is a different branch but the command NAMES the QA branch -> still BLOCK
assert_eq "push naming the QA branch from another HEAD -> BLOCK (2)" "2" "$(rc_cwd "git push origin feature/A:main" "$stA" "$repoB")"

# regex bypass holes must be caught (same branch -> must BLOCK, not slip through as allow)
assert_eq "git -C <dir> push is detected -> BLOCK (2)" "2" "$(rc_cwd "git -C $repoA push origin HEAD:main" "$stA" "$tmp")"
assert_eq "git -c k=v push is detected -> BLOCK (2)" "2" "$(rc_cwd "git -c user.name=x push origin HEAD:main" "$stA" "$repoA")"
assert_eq "git --no-pager push is detected -> BLOCK (2)" "2" "$(rc_cwd "git --no-pager push origin HEAD:main" "$stA" "$repoA")"

# a push on the first line of a long multi-line command (grep -q used to close the pipe early -> let through)
long="git push origin HEAD:main$(printf '\\necho step %s' $(seq 1 3000))"
leaked=0; for _ in 1 2 3 4; do [ "$(rc_cwd "$long" "$stA" "$repoA")" = 2 ] || leaked=$((leaked+1)); done
assert_eq "push inside a long multi-line command is always blocked" "0" "$leaked"

# --- pushing the task branch to its own name lands nothing: allowed before the checklist and the report ---
own() { jq -n --arg c "$2" --arg d "${4:-$repoA}" '{tool_input:{command:$c},cwd:$d}' | QA_RUN_STATE="${5:-$stA}" bash "$GATE" >/dev/null 2>&1; assert_eq "own push: $1" "$3" "$?"; }
own "by name" "git push origin feature/A" 0
own "with flags and a redirection" "git push -u --force-with-lease origin feature/A 2>&1 | tail -4" 0
own "no target, the branch is checked out" "git push" 0
own "HEAD" "git push origin HEAD" 0
own "a commit to the full ref" "git push github 1a2b3c4:refs/heads/feature/A" 0
own "a computed commit, from another branch" 'P="/x y"; cd "$P"
git push github "$(git rev-parse origin/feature/A):refs/heads/feature/A" 2>&1 | tail -4
git ls-remote --heads github feature/A develop' 0 "$repoB"
own "after cd into the repo" "cd $repoA && git push origin feature/A" 0 "$tmp"
own "after cd through a variable" "R=\"$repoA\"; cd \"\$R\"; git push origin HEAD" 0 "$tmp"
own "cd into another branch's repo" "cd $repoB && git push origin HEAD" 2
own "cd somewhere unknown" 'cd "$(pick)" && git push origin feature/A' 2
own "two remotes" "git push origin feature/A && git push github feature/A" 0
own "one more push lands it" "git push origin feature/A && git push origin HEAD:main" 2
own "one more target lands it" "git push origin feature/A feature/A:main" 2
own "a merge in the same command" "git merge origin/main && git push origin feature/A" 2
own "a nested shell" "git push origin feature/A; bash -c 'git push origin HEAD:main'" 2
own "a push inside the source" 'git push origin "$(git push origin HEAD:main):feature/A"' 2
own "a target in a variable" 'git push origin feature/A:$T' 2
own "all branches" "git push --all origin" 2
own "a mirror" "git push --mirror github feature/A" 2
own "deleting the branch" "git push origin :feature/A" 2
own "another branch checked out first" "git checkout main && git push origin HEAD # feature/A" 2
own "HEAD of another branch" "git push origin HEAD feature/A" 2 "$repoB"
own "settings on the command line" "git -c push.default=upstream push origin feature/A" 2
own "gh pr merge next to it" "git push origin feature/A && gh pr merge 5" 2
git -C "$repoA" config push.default upstream
own "the server's name comes from settings" "git push origin feature/A" 2
own "the same with the target written out" "git push origin feature/A:feature/A" 0
git -C "$repoA" config --unset push.default; git -C "$repoA" config remote.origin.push refs/heads/feature/A:refs/heads/main
own "the remote maps it to main" "git push origin feature/A" 2
git -C "$repoA" config --unset remote.origin.push
for b in develop release/1.2; do
  jq --arg b "$b" '.branch=$b' "$stA" > "$tmp/state_shared.json"; own "a shared branch ($b)" "git push origin $b" 2 "$repoA" "$tmp/state_shared.json"
done
git -C "$repoA" update-ref refs/remotes/origin/feature/A HEAD
git -C "$repoA" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/feature/A
own "the remote's default branch" "git push origin feature/A" 2
git -C "$repoA" symbolic-ref -d refs/remotes/origin/HEAD
msg="$(printf '{"tool_input":{"command":"git push origin HEAD:$T"},"cwd":"%s"}' "$repoA" | QA_RUN_STATE="$stA" bash "$GATE" 2>&1)"
assert_eq "a blocked push names the way that passes" "yes" "$(grep -qF '<commit>:refs/heads/feature/A' <<< "$msg" && echo yes)"

# anti-false-positive: 'merge' as a word inside a non-merge command must NOT engage the gate
assert_eq "git commit -m 'merge main' -> allow (0, not a merge subcommand)" "0" "$(rc_cwd "git commit -m 'merge main'" "$stA" "$repoA")"
assert_eq "git status -> allow (0)" "0" "$(rc_cwd "git status" "$stA" "$repoA")"

# gh pr merge with an undeterminable branch -> fail-safe to ENFORCE (can't prove it's a different branch)
assert_eq "gh pr merge (branch undeterminable) -> BLOCK (2)" "2" "$(rc_cwd "gh pr merge 5 --squash" "$stA" "$repoA")"

# legacy state with NO branch field -> behaviour unchanged (enforce): no report -> BLOCK (2)
printf '{"manifest":"%s","report":"%s"}' "$tmp/manifest.md" "$tmp/nope.md" > "$tmp/state_nobranch.json"
assert_eq "legacy state without a branch field -> enforce (BLOCK 2)" "2" "$(rc_cwd "git push origin whatever" "$tmp/state_nobranch.json" "$repoA")"

# --- NO-GO with green gates: the branch can't land, fixes can be pushed ---
nogo() {   # <verdict json> -> run-state for feature/A with green gates
  jq --argjson v "$1" '.verdict=$v' "$tmp/report.json" > "$tmp/report_v.json"
  jq '.branch="feature/A"' "$(state_rich "$tmp/report_green.md" "$tmp/manifest.json" "$tmp/report_v.json")" > "$tmp/state_v.json"; echo "$tmp/state_v.json"; }
ng="$(nogo '"⛔ NO-GO"')"
assert_eq "NO-GO: merge of the branch -> BLOCK" "2" "$(rc_cwd "git merge feature/A" "$ng" "$repoB")"
assert_eq "NO-GO: checkout + merge in one command -> BLOCK" "2" "$(rc_cwd "git checkout main && git merge -" "$ng" "$repoA")"
assert_eq "NO-GO: gh pr merge -> BLOCK" "2" "$(rc_cwd "gh pr merge 5 --squash" "$ng" "$repoA")"
assert_eq "NO-GO: push of the branch into main -> BLOCK" "2" "$(rc_cwd "git push origin HEAD:main" "$ng" "$repoA")"
assert_eq "NO-GO: push branch:main from elsewhere -> BLOCK" "2" "$(rc_cwd "git push origin feature/A:refs/heads/main" "$ng" "$repoB")"
assert_eq "NO-GO: pushing fixes to the branch -> allow" "0" "$(rc_cwd "git push origin feature/A" "$ng" "$repoA")"
assert_eq "NO-GO: push HEAD to the same branch -> allow" "0" "$(rc_cwd "git push origin HEAD:refs/heads/feature/A" "$ng" "$repoA")"
assert_eq "NO-GO: base branch merged into it -> allow" "0" "$(rc_cwd "git merge origin/main" "$ng" "$repoA")"
bash "$GATE" --check "$ng" </dev/null >/dev/null 2>&1; assert_eq "NO-GO: --check looks at the gates only" "0" "$?"
says() { bash "$GATE" --check "$1" </dev/null 2>&1 | grep -c "$2"; }
assert_eq "NO-GO: --check doesn't say merge allowed" "0" "$(says "$ng" "merge allowed")"
assert_eq "NO-GO: --check says don't merge" "1" "$(says "$ng" "verdict is NO-GO: don't merge")"
assert_eq "GO: --check says merge allowed" "1" "$(says "$(nogo '"GO"')" "merge allowed")"
assert_eq "verdict as an object" "2" "$(rc_cwd "git merge feature/A" "$(nogo '{"value":"NO_GO"}')" "$repoB")"
assert_eq "GO with deferrals -> allow" "0" "$(rc_cwd "git merge feature/A" "$(nogo '"GO with deferrals (R1 was NO-GO)"')" "$repoB")"
jq --arg f "$tmp/finish.json" '.finish=$f' "$(nogo '"GO with deferrals"')" > "$tmp/state_vd.json"
assert_eq "verdict gate: deferrals with nothing deferred -> BLOCK" "2" "$(rc_cwd "git merge feature/A" "$tmp/state_vd.json" "$repoB")"
jq --arg f "$tmp/finish.json" '.finish=$f' "$(nogo '"GO"')" > "$tmp/state_vd.json"
assert_eq "verdict gate: supported GO -> allow" "0" "$(rc_cwd "git merge feature/A" "$tmp/state_vd.json" "$repoB")"
sed 's/^GO$/⛔ **NO-GO**/' "$tmp/report_green.md" > "$tmp/report_nogo.md"
printf '{"manifest":"%s","report":"%s","branch":"feature/A"}' "$tmp/manifest.md" "$tmp/report_nogo.md" > "$tmp/state_md.json"
sed 's/^GO$/> note: becomes GO once dates are set\n\n**Verdict:** ⛔ NO-GO/' "$tmp/report_green.md" | awk '{gsub(/\\n/,"\n")}1' > "$tmp/report_note.md"
jq --arg r "$tmp/report_note.md" '.report=$r' "$tmp/state_md.json" > "$tmp/state_note.json"
assert_eq "a note above the verdict line isn't the verdict" "2" "$(rc_cwd "git merge feature/A" "$tmp/state_note.json" "$repoB")"
assert_eq "markdown-only NO-GO -> BLOCK" "2" "$(rc_cwd "git merge feature/A" "$tmp/state_md.json" "$repoB")"

# --- parallel runs: one run-state per task under .claude/qa-runs/, each guards its own branch ---
proj="$tmp/proj"; mkdir -p "$proj/.claude/qa-runs"
rc_proj() { printf '{"tool_name":"Bash","tool_input":{"command":"%s"},"cwd":"%s"}' "$1" "$2" | env -u QA_RUN_STATE CLAUDE_PROJECT_DIR="$proj" bash "$GATE" >/dev/null 2>&1; echo "$?"; }
printf '{"manifest":"%s","report":"%s","branch":"feature/A"}' "$tmp/manifest.md" "$tmp/nope.md" > "$proj/.claude/qa-runs/task-a.json"
printf '{"manifest":"%s","report":"%s","branch":"feature/B"}' "$tmp/manifest.md" "$tmp/report_green.md" > "$proj/.claude/qa-runs/task-b.json"
assert_eq "two runs: push the green run's branch -> allow (0)" "0" "$(rc_proj "git push origin feature/B" "$repoB")"
assert_eq "two runs: land the red run's branch -> BLOCK (2)" "2" "$(rc_proj "git push origin feature/A:main" "$repoA")"
printf '{"manifest":"%s","report":"%s","branch":"feature/B"}' "$tmp/manifest.md" "$tmp/report_skipreq.md" > "$proj/.claude/qa-runs/task-b2.json"
assert_eq "two runs on one branch, one red -> BLOCK (2)" "2" "$(rc_proj "git push origin feature/B:main" "$repoB")"
rm "$proj/.claude/qa-runs/task-b2.json"
printf '{"manifest":"%s","report":"%s","branch":"feature/B"}' "$tmp/manifest.md" "$tmp/report_skipreq.md" > "$proj/.claude/qa-run.json"
assert_eq "legacy qa-run.json still counts next to qa-runs/ -> BLOCK (2)" "2" "$(rc_proj "git push origin feature/B:main" "$repoB")"
rm "$proj/.claude/qa-run.json"

rm -rf "$tmp"
# --- planning runs, --check ---
tmp="$(mktemp -d)"
printf '{"schemaVersion":1,"status":"planning","branch":"","manifestMd":"%s/none.md"}\n' "$tmp" > "$tmp/plan.json"
assert_eq "planning run with no known branch doesn't block others" "0" "$(rc 'git push origin x' "$tmp/plan.json")"
printf '{"schemaVersion":1,"status":"planning","branch":"feature/q","manifestMd":"%s/none.md"}\n' "$tmp" > "$tmp/plan.json"
assert_eq "planning run guards its own branch" "2" "$(rc 'git push origin feature/q:develop' "$tmp/plan.json")"
assert_eq "git merge-base only reads history -> allow" "0" "$(rc 'git merge-base --is-ancestor abc feature/q' "$tmp/plan.json")"
assert_eq "merge-base followed by a real merge -> BLOCK" "2" "$(rc 'git merge-base a b; git merge feature/q' "$tmp/plan.json")"
assert_eq "git merge at the end of the command -> BLOCK" "2" "$(rc 'git checkout main && git merge feature/q' "$tmp/plan.json")"
bash "$GATE" --check "$tmp/plan.json" </dev/null >/dev/null 2>&1; assert_eq "--check reports a red run whatever the branch" "2" "$?"
# --- a task that is already merged guards nothing ---
rm_="$tmp/merged"; mkrepo "$rm_" develop; mkdir -p "$rm_/.claude/qa-runs"; in_="$(git -C "$rm_" rev-parse HEAD)"
git -C "$rm_" checkout -q -b feature/z; git -C "$rm_" -c user.name=t -c user.email=t@t commit -q --allow-empty -m z; out_="$(git -C "$rm_" rev-parse HEAD)"
mstate() { printf '{"schemaVersion":1,"status":"running","branch":"develop","merged":"%s","manifestMd":"%s/none.md"}\n' "$1" "$tmp" > "$rm_/.claude/qa-runs/z.json"; }
mstate ""; assert_eq "shared branch recorded, not marked merged -> BLOCK" "2" "$(rc_cwd "git merge develop" "$rm_/.claude/qa-runs/z.json" "$rm_")"
mstate "develop@$in_"; assert_eq "merged task -> allow" "0" "$(rc_cwd "git merge develop" "$rm_/.claude/qa-runs/z.json" "$rm_")"
mstate "develop@$out_"; assert_eq "marked merged but the commit isn't there -> BLOCK" "2" "$(rc_cwd "git merge develop" "$rm_/.claude/qa-runs/z.json" "$rm_")"
mstate "develop@$in_"; bash "$GATE" --check "$rm_/.claude/qa-runs/z.json" </dev/null >/dev/null 2>&1; assert_eq "merged: --check still reports red gates" "2" "$?"
# --- a scratch merge can't land the branch without naming it ---
sr="$tmp/scratch"; mkrepo "$sr" develop; git -C "$sr" checkout -q -b feature/q; git -C "$sr" commit -q --allow-empty -m q
git -C "$sr" checkout -q develop; git -C "$sr" worktree add -q --detach "$tmp/sw" feature/q; git -C "$sr" worktree add -q --detach "$tmp/so" develop
assert_eq "push from a detached HEAD holding the QA branch -> BLOCK" "2" "$(rc_cwd "git push origin HEAD:develop" "$tmp/plan.json" "$tmp/sw")"
assert_eq "same through -C -> BLOCK" "2" "$(rc_cwd "git -C $tmp/sw push origin HEAD:develop" "$tmp/plan.json" "$sr")"
assert_eq "same through cd -> BLOCK" "2" "$(rc_cwd "cd $tmp/sw && git push origin HEAD:develop" "$tmp/plan.json" "$sr")"
assert_eq "detached HEAD without the QA branch -> allow" "0" "$(rc_cwd "git push origin HEAD:develop" "$tmp/plan.json" "$tmp/so")"
git -C "$sr" update-ref refs/remotes/origin/HEAD feature/q
assert_eq "the branch is already in the default branch -> allow" "0" "$(rc_cwd "git push origin HEAD:develop" "$tmp/plan.json" "$tmp/sw")"
assert_eq "scratch-merge isn't a git merge -> allow" "0" "$(rc_cwd "qa-bundle.sh scratch-merge . T feature/q develop" "$tmp/plan.json" "$sr")"
msg="$(printf '{"tool_input":{"command":"git merge feature/q"},"cwd":"%s"}' "$sr" | QA_RUN_STATE="$tmp/plan.json" bash "$GATE" 2>&1)"
assert_eq "a blocked merge names the test-only way" "yes" "$(grep -q 'scratch-merge <repo>' <<< "$msg" && echo yes)"
rm -rf "$tmp"

echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
