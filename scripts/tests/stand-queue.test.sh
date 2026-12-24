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

# --- places over the limit, batches without a stand, whose batch it is ---
Q="$QA_STAND_QUEUE_DIR"; export QA_STAND_QUEUE_DIR="$tmp/q3"
eq "one run takes both places" "0 0" "$(for a in a1 a2; do call shop $a; done | xargs)"
eq "another run waits at first" "2" "$(call store b1)"
eq "after the waiting time it gets one place over the limit" "0" "$(QA_STAND_EXTRA=0 call store b1)"
eq "its second batch doesn't" "2" "$(QA_STAND_EXTRA=0 call store b2)"
run third pay-z; agent third pay-z z1; agent shop pay-a r5; agent store ord-b r6
eq "one extra place per server, not per run" "2" "$(QA_STAND_EXTRA=0 call third z1)"
eq "nor per kind of batch" "0 2" "$( (call shop r5 qa-reexecutor; QA_STAND_EXTRA=0 call store r6 qa-reexecutor) | xargs)"
eq "the run that holds the places gets no extra" "2" "$(QA_STAND_EXTRA=0 call shop a3)"
printf '{"type":"user","message":{"content":"STAND: none\\nbundle: docs/runs/ord-b/ord-b-r1"}}\n' > "$tmp/t/s-store/subagents/agent-b9.jsonl"
eq "a batch without the stand doesn't wait" "0" "$(call store b9)"
eq "… and takes no place" "0" "$(grep -c '"b9"' "$tmp/q3/shared.json")"
sed -i.bak 's/STAND: none/go\\nSTAND: none/' "$tmp/t/s-store/subagents/agent-b9.jsonl"; eq "the mark counts on any line of its own" "0" "$(call store b9)"
sed -i.bak 's/STAND: none/not STAND: none/' "$tmp/t/s-store/subagents/agent-b9.jsonl"; eq "… not inside a sentence" "2" "$(call store b9)"
export QA_STAND_QUEUE_DIR="$tmp/q4"; run mix a-old; run mix z-new
printf '{"type":"user","message":{"content":"bundle: docs/runs/z-new/z-new-r1, helper ../../a-old/a-old-r1/kit/lib.sh"}}\n' > "$tmp/t/s-shop/subagents/agent-mx.jsonl"
mkdir -p "$tmp/t/s-mix/subagents"; cp "$tmp/t/s-shop/subagents/agent-mx.jsonl" "$tmp/t/s-mix/subagents/"
call mix mx >/dev/null
eq "an older run's file in the prompt doesn't make the batch its own" "1" "$(bash "$D/stand-queue.sh" status | grep -c 'on .*z-new-r1')"
stop mix mx; printf '{"type":"user","message":{"content":"kit docs/runs/a-old/a-old-r1/kit, bundle docs/runs/z-new/z-new-r1"}}\n' > "$tmp/t/s-mix/subagents/agent-mx.jsonl"
bash "$D/qa-bundle.sh" state set "$tmp/mix/.claude/qa-runs/a-old.json" status=verdict >/dev/null; call mix mx >/dev/null
eq "a closed run named first doesn't either" "1" "$(bash "$D/stand-queue.sh" status | grep -c 'on .*z-new-r1')"
export QA_STAND_QUEUE_DIR="$Q"

# --- a run with a stand of its own ---
bash "$D/qa-bundle.sh" state set "$tmp/web/.claude/qa-runs/own-c.json" standQueue=preview-7 >/dev/null
eq "own stand: not held by the shared one" "0 0 0 0" "$(for i in 1 2 3 4; do call web c$i; done | xargs)"
eq "own stand: four at once" "2" "$(call web c5)"

# --- several servers ---
run dev k-1; run stage k-2; run dev2 k-3; run any k-4
for i in 1 2; do agent dev k-1 "k$i"; agent stage k-2 "m$i"; done; agent dev2 k-3 n1; agent any k-4 o1
addr() { bash "$D/qa-bundle.sh" state set "$tmp/$1/.claude/qa-runs/$2.json" standAddress="$3"; }
addr dev k-1 192.0.2.10 >/dev/null; addr stage k-2 192.0.2.20 >/dev/null; addr dev2 k-3 192.0.2.10 >/dev/null
Q="$QA_STAND_QUEUE_DIR"; export QA_STAND_QUEUE_DIR="$tmp/q2"
eq "two runs on two servers don't wait for each other" "0 0 0 0" "$(for c in 'dev k1' 'dev k2' 'stage m1' 'stage m2'; do call $c; done | xargs)"
eq "another project on the same server waits" "2" "$(call dev2 n1)"
eq "status names the server" "2" "$(bash "$D/stand-queue.sh" status | grep -c 'on .*192.0.2.10$')"
eq "a run with no address waits for everybody" "2" "$(call any o1)"
stop dev k1; stop dev k2; eq "the same server is free: goes on" "0" "$(call dev2 n1)"
eq "neighbours are counted per server" "192.0.2.10 1" "$(python3 -I -c 'import json,sys; r=json.loads(open(sys.argv[1]).readlines()[1]); print(r["stand"].split(":")[1], r["neighbours"])' "$tmp/q2/log.jsonl")"
stop stage m1; stop stage m2; eq "no address: one other batch leaves room for it" "0" "$(call any o1)"
eq "… and it counts against every server" "0 2" "$(for a in m1 m2; do call stage $a; done | xargs)"
eq "a name instead of an address is refused" "1" "$(addr dev k-1 dev-host 2>&1 | grep -c 'expected the server')"
export QA_STAND_QUEUE_DIR="$Q"

# --- the same server in a queue of its own name ---
export QA_STAND_QUEUE_DIR="$tmp/q5"; run own m-1; run oth m-2; for i in 1 2 3 4 5; do agent own m-1 "w$i"; done; for i in 1 2 3; do agent oth m-2 "v$i"; done
addr own m-1 192.0.2.30 >/dev/null; addr oth m-2 192.0.2.30 >/dev/null
bash "$D/qa-bundle.sh" state set "$tmp/own/.claude/qa-runs/m-1.json" standQueue=mine >/dev/null
eq "alone on its server: four at once" "0 0 0 0" "$(for i in 1 2 3 4; do call own w$i; done | xargs)"
eq "another run on that server sees them" "2" "$(call oth v1)"
eq "… and still gets its extra place" "0" "$(QA_STAND_EXTRA=0 call oth v1)"
eq "with company the named queue has the shared limit" "2" "$(stop own w1; call own w5)"
stop own w2; stop own w3; stop own w4
eq "a place given back is counted across the queues" "0 2" "$(for a in 'own w5' 'oth v2'; do call $a; done | xargs)"
eq "neighbours are counted across the queues" "4" "$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["on"]["v1"]["neighbours"])' "$tmp/q5/shared.json")"
export QA_STAND_QUEUE_DIR="$Q"

# --- a run that is alone on a shared stand ---
export QA_STAND_QUEUE_DIR="$tmp/q6"
eq "alone: three at once, not four" "0 0 0 2" "$(for a in a1 a2 a3 a4; do call shop $a; done | xargs)"
eq "alone: still one blind re-run" "0 2" "$( (call shop r7 qa-reexecutor; call shop r8 qa-reexecutor) | xargs)"
eq "another run comes: it waits" "2" "$(call store b1)"
stop shop a1; eq "… the first run goes back to two" "2" "$(call shop a4)"
stop shop a2; eq "… and the newcomer gets the next place" "0" "$(call store b1)"
export QA_STAND_QUEUE_DIR="$Q"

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
