#!/usr/bin/env bash
# Self-contained tests for stand-queue.sh (one queue per stand for the batches of all runs).
set -uo pipefail
D="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; pass=0; fail=0
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT; export QA_STAND_QUEUE_DIR="$tmp/q"; unset CLAUDE_PROJECT_DIR
eq() { if [ "$2" = "$3" ]; then echo "ok   - $1"; pass=$((pass+1)); else echo "FAIL - $1"; echo "       want: [$2]"; echo "       got:  [$3]"; fail=$((fail+1)); fi; }
run() {   # <project> <task> -> a run with a bundle
  mkdir -p "$tmp/$1/.claude"; bash "$D/qa-bundle.sh" init "$tmp/$1/.claude/docs" "$2" "$2-r1" "feature/$2" >/dev/null; }
agent() {   # <project> <task> <agent id>: its transcript names the bundle
  mkdir -p "$tmp/t/s-$1/subagents"; printf '{"type":"user","message":{"content":"bundle: %s/docs/runs/%s/%s-r1, go"}}\n' "$tmp" "$2" "$2" > "$tmp/t/s-$1/subagents/agent-$3.jsonl"; }
ev() { printf '{"hook_event_name":"%s","cwd":"%s","transcript_path":"%s","session_id":"s-%s","agent_id":"%s","agent_type":"%s","tool_name":"Bash"}' "$1" "$tmp/$2" "$tmp/t/s-$2.jsonl" "$2" "$3" "$4"; }
call() { ev PreToolUse "$1" "$2" "qa-skill:${3:-qa-executor}" | QA_STAND_WAIT="${W:-0}" bash "$D/stand-queue.sh" hook 2>"$tmp/err"; echo $?; }
stop() { ev SubagentStop "$1" "$2" "qa-skill:${3:-qa-executor}" | bash "$D/stand-queue.sh" hook; }

run shop pay-a; run store ord-b; run web own-c
for i in 1 2 3 4; do agent shop pay-a "a$i"; done; agent store ord-b b1; agent store ord-b b2; for i in 1 2 3 4 5; do agent web own-c "c$i"; done

eq "nobody there -> status is empty" "NONE" "$(bash "$D/stand-queue.sh" status)"
eq "other agents aren't queued" "0" "$(call shop x1 qa-recon)"
eq "they leave no trace" "NONE" "$(bash "$D/stand-queue.sh" status)"
eq "batch 1 goes on" "0" "$(call shop a1)"
eq "batch 2 goes on" "0" "$(call shop a2)"
eq "a batch of another project waits for the same stand" "2" "$(call store b1)"
eq "says who holds it" "1" "$(grep -c 'busy (pay-a-r1)' "$tmp/err")"
eq "next calls of a working batch pass" "0" "$(call shop a1)"
eq "a blind re-run has its own place" "0" "$(call shop r1 qa-reexecutor)"
eq "but only one" "2" "$(call store r2 qa-reexecutor)"
eq "third batch of the first run waits too" "2" "$(call shop a3)"
stop shop a1
eq "a place is free: the run that holds none goes first" "2" "$(call shop a3)"
eq "… and gets it" "0" "$(call store b1)"
eq "status shows both" "1" "$(bash "$D/stand-queue.sh" status | grep -c '^STAND shared: 3 working')"
stop shop a2
( W=20 call shop a3 > "$tmp/a3.rc" ) & ( W=20 call shop a4 > "$tmp/a4.rc" ) & sleep 1
eq "one of two waiting batches got the free place" "1" "$(cat "$tmp/a3.rc" "$tmp/a4.rc" 2>/dev/null | grep -c '^0$')"
stop store b1; wait
eq "the other went on by itself when a batch ended" "0 0" "$(cat "$tmp/a3.rc" "$tmp/a4.rc" | xargs)"

# --- a run with a stand of its own ---
bash "$D/qa-bundle.sh" state set "$tmp/web/.claude/qa-runs/own-c.json" standQueue=preview-7 >/dev/null
eq "own stand: not held by the shared one" "0 0 0 0" "$(for i in 1 2 3 4; do call web c$i; done | xargs)"
eq "own stand: four at once" "2" "$(call web c5)"

# --- an agent that died without a stop event ---
python3 -I - "$QA_STAND_QUEUE_DIR/preview-7.json" <<'PY'
import json,sys; p=sys.argv[1]; d=json.load(open(p)); d['on']['c1']['seen']-=1000; json.dump(d,open(p,'w'))
PY
eq "a silent agent loses its place" "0" "$(call web c5)"
eq "the finished batches are logged" "3" "$(grep -c '"stand": "shared"' "$QA_STAND_QUEUE_DIR/log.jsonl")"
for i in 1 2 3; do call web c2 >/dev/null; done; stop web c2
eq "status shows the stand's speed" "1" "$(bash "$D/stand-queue.sh" status | grep -c '^SPEED preview-7: 3 neighbour')"

echo 'broken' > "$QA_STAND_QUEUE_DIR/shared.json"; eq "broken queue file -> the call passes" "0" "$(call store b2)"
printf '{"agent_type":"qa-executor"' | bash "$D/stand-queue.sh" hook; eq "broken event -> the call passes" "0" "$?"
bash "$D/stand-queue.sh" bogus 2>/dev/null; eq "unknown command -> 2" "2" "$?"
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
