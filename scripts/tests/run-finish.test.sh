#!/usr/bin/env bash
# Self-contained tests for run-finish.sh (Stop hook: gates once per round, then the cost row).
set -uo pipefail
D="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; pass=0; fail=0
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
has() { if grep -qF -- "$2" <<< "$3"; then echo "ok   - $1"; pass=$((pass+1)); else echo "FAIL - $1"; echo "       want: [$2]"; echo "       got:  [$3]"; fail=$((fail+1)); fi; }
eq() { if [ "$2" = "$3" ]; then echo "ok   - $1"; pass=$((pass+1)); else echo "FAIL - $1"; echo "       want: [$2]"; echo "       got:  [$3]"; fail=$((fail+1)); fi; }

p="$tmp/my proj"; mkdir -p "$p/.claude/docs"; export QA_COST_LEDGER="$tmp/ledger.md"
root="$tmp/projects"; pd="$root/$(printf '%s' "$p" | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$pd"
now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
session() {   # <file> <task named in the invocation>
  { printf '{"type":"user","timestamp":"%s","message":{"content":"<command-name>/qa-skill:test-iteration</command-name> <command-args>%s</command-args>"}}\n' "$now" "$2"
    printf '{"type":"assistant","timestamp":"%s","message":{"id":"%s","model":"claude-opus-5-6","usage":{"input_tokens":1000000,"output_tokens":0}}}\n' "$now" "$1"; } > "$pd/$1.jsonl"; }
session s1 SHOP-1; session other SHOP-2
fire() { printf '{"hook_event_name":"Stop","cwd":"%s","transcript_path":"%s/%s.jsonl","stop_hook_active":%s,"background_tasks":%s}' "$p" "$pd" "$1" "${2:-false}" "${3:-[]}" | env -u CLAUDE_PROJECT_DIR bash "$D/run-finish.sh"; }
rows() { grep -c "| shop-1 |" "$tmp/ledger.md" 2>/dev/null; }

eq "no runs -> silent" "" "$(fire s1)"
b="$(env -u CLAUDE_PROJECT_DIR bash "$D/qa-bundle.sh" init "$p/.claude/docs" SHOP-1 shop-1-r1 feature/a | sed -n 's/^BUNDLE-DIR: //p')"
eq "no report yet -> silent" "" "$(fire s1)"
sleep 1; : > "$b/report.md"
eq "empty stub report -> silent" "" "$(fire s1)"
cp "$D/../skills/test-iteration/references/test-report-template.md" "$b/report.md"; echo '{"verdict": "", "results": []}' > "$b/report.json"
eq "unfilled template and an empty verdict -> silent" "" "$(fire s1)"
eq "a stub leaves the round's reminder unused" "no" "$([ -f "$b/gates/finish.json" ] && echo yes || echo no)"
rm "$b/report.json"; printf '# Report\n**Verdict:** ✅ GO\n' > "$b/report.md"
eq "agents still working -> silent" "" "$(fire s1 false '[{"id":"1","type":"subagent","status":"running"}]')"
eq "another task's session -> silent" "" "$(fire other)"
out="$(fire s1 false '[{"id":"1","type":"shell","status":"running"}]')"
has "report without gates -> sent back" '"decision": "block"' "$out"
has "says which gate" "QA GATES RED" "$out"
has "names the run-state" ".claude/qa-runs/shop-1.json" "$out"
eq "no cost while the round isn't closed" "" "$(rows)"
out="$(fire s1 true)"
has "second stop goes through and records the cost" '"systemMessage": "COST: shop-1 shop-1-r1 · R1 ≈ $4.00' "$out"
has "verdict taken from the markdown report" "| GO |" "$(cat "$tmp/ledger.md")"
eq "later turns are silent" "" "$(fire s1)"
eq "one row" "1" "$(rows)"
env -u CLAUDE_PROJECT_DIR bash "$D/qa-bundle.sh" state set "$p/.claude/qa-runs/shop-1.json" currentRound=R2 >/dev/null
python3 -I -c 'import os,sys; os.utime(sys.argv[1],(1e9,1e9))' "$b/report.md"
eq "new round, old report -> silent" "" "$(fire s1)"
python3 -I - "$p/.claude/qa-runs/shop-1.json" <<'PY'
import json,sys; s=json.load(open(sys.argv[1])); del s['finish']; json.dump(s,open(sys.argv[1],'w'))
PY
touch "$b/report.md"; eq "a run started on an older version -> silent" "" "$(fire s1)"
printf 'not json' | bash "$D/run-finish.sh"; eq "broken input never fails the session" "0" "$?"

# --- a run whose gates are green closes without a reminder ---
sd="$tmp/scripts"; mkdir -p "$sd"; cp "$D"/*.sh "$sd/"; printf '#!/usr/bin/env bash\nexit 0\n' > "$sd/finalize-gate.sh"
session s3 SHOP-3
b3="$(env -u CLAUDE_PROJECT_DIR bash "$D/qa-bundle.sh" init "$p/.claude/docs" SHOP-3 shop-3-r1 feature/c | sed -n 's/^BUNDLE-DIR: //p')"
sleep 1; echo '{"verdict":"NO-GO"}' > "$b3/report.json"
printf '### SHOP-3-BUG-01 — [Cart] stale total\n- **Severity:** major\n- **Fingerprint:** `Cart · CartService::total · cached sum`\n' > "$b3/report.md"
out="$(D="$sd"; fire s3)"
has "green gates -> bugs remembered" '{"systemMessage": "FOUND-BUGS: 1 new' "$out"
has "green gates -> cost" 'COST: shop-3' "$out"
has "bug in the project's store" "| SHOP-3-BUG-01 |" "$(cat "$p/.claude/docs/found-bugs.md")"

# --- a run the user stopped before a verdict: its cost is recorded, nothing else ---
session s4 SHOP-4; st4="$p/.claude/qa-runs/shop-4.json"
env -u CLAUDE_PROJECT_DIR bash "$D/qa-bundle.sh" init "$p/.claude/docs" SHOP-4 shop-4-r1 feature/d >/dev/null
eq "unfinished run -> silent" "" "$(fire s4)"
bash "$D/qa-bundle.sh" state set "$st4" stopped="don't go on" >/dev/null
eq "agents still working -> not yet" "" "$(fire s4 false '[{"id":"1","type":"subagent","status":"running"}]')"
out="$(fire s4)"
has "stopped run -> cost, no reminder about gates" '{"systemMessage": "COST: shop-4 shop-4-r1 · R1 ≈ $4.00' "$out"
has "the row says stopped" "| shop-4-r1 · R1 | stopped |" "$(cat "$tmp/ledger.md")"
eq "once" "" "$(fire s4)"
bash "$D/qa-bundle.sh" state set "$st4" status=running >/dev/null
eq "resumed -> silent until it closes" "" "$(fire s4)"
bash "$D/qa-bundle.sh" state set "$st4" stopped=later >/dev/null; b4="$p/.claude/docs/runs/shop-4/shop-4-r1"
python3 -I -c 'import json,sys; s=json.load(open(sys.argv[1])); s["stoppedAt"]-=60; json.dump(s,open(sys.argv[1],"w"))' "$st4"
printf '**Verdict:** GO\n' > "$b4/report.md"
has "a verdict written after the stop still meets the gates" '"decision": "block"' "$(fire s4)"

# --- a task queued by an ordinary message in another task's session is that session's too ---
session s5 SHOP-5
b6="$(env -u CLAUDE_PROJECT_DIR CLAUDE_CODE_SESSION_ID=s5 bash "$D/qa-bundle.sh" init "$p/.claude/docs" SHOP-6 shop-6-r1 feature/f | sed -n 's/^BUNDLE-DIR: //p')"
sleep 1; printf '**Verdict:** GO\n' > "$b6/report.md"
eq "queued task: another session stays silent" "" "$(fire s4)"
has "queued task: its gates are asked for" '"decision": "block"' "$(fire s5)"
has "queued task: its cost is recorded" 'COST: shop-6' "$(fire s5 true)"
# --- a round that ended early at a NO-GO: a short report closes it ---
session s7 SHOP-7; st7="$p/.claude/qa-runs/shop-7.json"
b7="$(env -u CLAUDE_PROJECT_DIR bash "$D/qa-bundle.sh" init "$p/.claude/docs" SHOP-7 shop-7-r1 feature/g | sed -n 's/^BUNDLE-DIR: //p')"
set7() { bash "$D/qa-bundle.sh" state set "$st7" "$@" >/dev/null 2>&1; }
eq "no verdict announced -> silent" "" "$(fire s7)"
set7 status=verdict
eq "verdict without a report: another session stays silent" "" "$(fire other)"
out="$(fire s7)"
has "verdict without a report -> sent back" '"decision": "block"' "$out"; has "says what is missing" "status=verdict but no report" "$out"
eq "asked once" "" "$(fire s7)"
sleep 1; echo '{"verdict":"NO-GO"}' > "$b7/report.json"; printf '**Verdict:** NO-GO\n' > "$b7/report.md"
set7 early="red diff -> hand it back"
out="$(fire s7)"; has "early NO-GO without a bug block -> sent back" "has no bug block" "$out"
python3 -I - "$b7/gates/finish.json" <<'PY'
import json,sys; json.dump({}, open(sys.argv[1],'w'))
PY
printf '**Verdict:** NO-GO\n\n### BUG-01 — [Cart] bonus kept\n- **Severity:** major\n- **Fingerprint:** `Cart · CartBonus::expire · no recount`\n' > "$b7/report.md"
out="$(fire s7)"
has "early NO-GO with a bug -> closed without the full gates" '{"systemMessage": "FOUND-BUGS: 1 new' "$out"
has "its cost carries the verdict" "| shop-7-r1 · R1 | NO-GO |" "$(cat "$tmp/ledger.md")"
has "its bug is remembered" "shop-7:BUG-01" "$(cat "$p/.claude/docs/found-bugs.md")"
bash "$D/finalize-gate.sh" --check "$st7" </dev/null >/dev/null 2>&1; eq "the merge gate still sees an unfinished run" "2" "$?"
has "the next round opens" "shop-7-r2" "$(env -u CLAUDE_PROJECT_DIR bash "$D/qa-bundle.sh" next-round "$st7" 2>&1)"
eq "the new round isn't early" "null" "$(jq -r .early "$st7")"
session s8 SHOP-8; st8="$p/.claude/qa-runs/shop-8.json"
b8="$(env -u CLAUDE_PROJECT_DIR bash "$D/qa-bundle.sh" init "$p/.claude/docs" SHOP-8 shop-8-r1 feature/h | sed -n 's/^BUNDLE-DIR: //p')"
bash "$D/qa-bundle.sh" state set "$st8" early="ready enough" >/dev/null; sleep 1
echo '{"verdict":"GO"}' > "$b8/report.json"; cp "$b7/report.md" "$b8/report.md"
has "early never opens the way to a GO" "QA GATES RED" "$(fire s8)"
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
