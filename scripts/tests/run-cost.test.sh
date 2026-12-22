#!/usr/bin/env bash
# Self-contained tests for run-cost.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RC="$SCRIPT_DIR/run-cost.sh"
pass=0; fail=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
assert_contains() {
  local desc="$1" needle="$2" hay="$3"
  case "$hay" in *"$needle"*) echo "ok   - $desc"; pass=$((pass+1));;
    *) echo "FAIL - $desc"; echo "       expected to contain: [$needle]"; echo "       in: [$hay]"; fail=$((fail+1));; esac
}

tmp="$(mktemp -d)"
proj="$tmp/proj"; bundle="$proj/.claude/test-docs/runs/pay-1/pay-1-r1"; mkdir -p "$bundle"
echo '{"verdict":"GO"}' > "$bundle/report.json"
state="$tmp/qa-run.json"
printf '{"runId":"pay-1-r1","currentRound":"R1","bundleDir":"%s"}\n' "$bundle" > "$state"
root="$tmp/projects"; pdir="$root/$(printf '%s' "$proj" | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$pdir/s1/subagents"
ledger="$tmp/ledger.md"

# usage line: <id> <ts> <model> <input> <cache_read> <output>
line() { printf '{"type":"assistant","timestamp":"%s","message":{"id":"%s","model":"%s","usage":{"input_tokens":%s,"cache_read_input_tokens":%s,"cache_creation_input_tokens":0,"output_tokens":%s}}}\n' "$2" "$1" "$3" "$4" "$5" "$6"; }
{
  printf '{"type":"user","message":{"content":"<command-name>/qa-skill:test-iteration</command-name> <command-args>https://x/browse/PAY-1/ test it</command-args>"}}\n'
  line m1 2026-01-01T10:00:00Z claude-opus-5-5 1000000 0 0
  line m1 2026-01-01T10:00:00Z claude-opus-5-5 1000000 0 0       # same API call split in two lines -> counted once
  line m2 2026-01-01T11:00:00Z claude-opus-5-5 0 1000000 100000
} > "$pdir/s1.jsonl"
line a1 2026-01-01T10:30:00Z claude-sonnet-5-5 1000000 0 0 > "$pdir/s1/subagents/agent-a.jsonl"
printf '{"type":"user","message":{"content":"another task"}}\n' > "$pdir/s2.jsonl"
line x1 2026-01-01T10:00:00Z claude-opus-5-5 9000000 0 0 >> "$pdir/s2.jsonl"

# a parallel session on another task whose transcript mentions pay-1's dir only through the shared-tree edit log
{
  printf '{"type":"user","message":{"content":"<command-name>/qa-skill:test-iteration</command-name> <command-args>https://x/browse/PAY-12/</command-args>"}}\n'
  printf '{"type":"user","toolUseResult":{"bashEditDiff":{"files":[{"filePath":"%s/artifacts.json"}],"shared":true}}}\n' "$bundle"
  line z1 2026-01-01T10:00:00Z claude-opus-5-5 7000000 0 0
} > "$pdir/s3.jsonl"
# a resumed session (no task in the invocation) that itself wrote into pay-1's bundle counts
{
  printf '{"type":"user","message":{"content":"<command-name>/qa-skill:test-iteration</command-name> <command-args></command-args>"}}\n'
  printf '{"type":"assistant","timestamp":"2026-01-01T11:30:00Z","message":{"id":"r1","model":"claude-opus-5-5","content":[{"type":"tool_use","id":"t1","name":"Write","input":{"file_path":"%s/report.md"}}],"usage":{"input_tokens":0,"cache_read_input_tokens":0,"cache_creation_input_tokens":0,"output_tokens":0}}}\n' "$bundle"
} > "$pdir/s4.jsonl"

# --- first iteration: opus 1M in ($4) + 1M cache read ($0.20) + 0.1M out ($2) + sonnet 1M in ($2) = 8.20 ---
out="$("$RC" record "$state" --ledger "$ledger" --projects-root "$root" --now 2026-01-01T12:00:00Z)"
assert_contains "summary line priced" '≈ $8.20' "$out"
assert_contains "dedupes split API call, counts subagent, counts resumed session" "calls 3/1" "$out"
assert_contains "other task's session ignored despite shared edit log; resumed one counted" "sessions 2" "$out"
row="$(grep '| pay-1 |' "$ledger")"
assert_contains "row carries run, round and verdict" "| pay-1-r1 · R1 | GO |" "$row"
assert_contains "row carries peak main context" "| 1.0M |" "$row"
assert_contains "ledger has header" "# QA cost ledger (personal)" "$(cat "$ledger")"

assert_contains "row carries the iteration duration (10:00 -> 12:00)" "| 2h00m |" "$row"
assert_contains "summary shows the duration" "· 2h00m ·" "$out"

# --- second iteration counts only what came after the previous row ---
line m3 2026-01-02T09:00:00Z claude-opus-5-5 500000 0 0 >> "$pdir/s1.jsonl"
out="$("$RC" record "$state" --ledger "$ledger" --projects-root "$root" --now 2026-01-02T10:00:00Z)"
assert_contains "second row: only new usage" '≈ $2.00' "$out"
assert_eq "two rows for the task" "2" "$(grep -c '| pay-1 |' "$ledger")"

# --- nothing new -> NO-USAGE, exit 1, no row ---
out="$("$RC" record "$state" --ledger "$ledger" --projects-root "$root" --now 2026-01-03T10:00:00Z 2>&1)"; rc=$?
assert_eq "no activity -> exit 1" "1" "$rc"
assert_contains "no activity -> NO-USAGE" "NO-USAGE" "$out"
assert_eq "no extra row" "2" "$(grep -c '| pay-1 |' "$ledger")"

# --- unknown model is flagged, not priced silently ---
line m4 2026-01-04T09:00:00Z claude-future-9 1000 0 0 >> "$pdir/s1.jsonl"
out="$("$RC" record "$state" --ledger "$ledger" --projects-root "$root" --now 2026-01-04T10:00:00Z)"
assert_contains "unpriced model marked" "unpriced models: claude-future-9" "$out"


# --- first row of a re-test starts at THIS run's invocation, not at the task's first round ---
proj2="$tmp/proj2"; b2="$proj2/.claude/test-docs/runs/pay-7/pay-7-r2"; mkdir -p "$b2"
st2="$tmp/st2.json"; printf '{"runId":"pay-7-r2","currentRound":"R2","bundleDir":"%s"}\n' "$b2" > "$st2"
pd2="$root/$(printf '%s' "$proj2" | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$pd2"
inv() { printf '{"type":"user","timestamp":"%s","message":{"content":"<command-name>/qa-skill:test-iteration</command-name> <command-args>https://x/browse/PAY-7/</command-args>"}}\n' "$1"; }
{ inv 2026-01-01T09:00:00Z; line o1 2026-01-01T10:00:00Z claude-opus-5-5 5000000 0 0; } > "$pd2/r1.jsonl"   # R1, days earlier: $20
{ inv 2026-01-05T09:00:00Z; line o2 2026-01-05T10:00:00Z claude-opus-5-5 1000000 0 0; } > "$pd2/r2.jsonl"   # R2: $4
out="$("$RC" record "$st2" --ledger "$tmp/l2.md" --projects-root "$root" --now 2026-01-05T12:00:00Z)"
assert_contains "re-test first row counts only this run" '≈ $4.00' "$out"

# --- a verdict object in report.json is reduced to its label ---
echo '{"verdict":{"value":"GO with deferrals","label":"GO WITH DEFERRALS","reason":"x | y"}}' > "$b2/report.json"
"$RC" record "$st2" --ledger "$tmp/l3.md" --projects-root "$root" --now 2026-01-05T12:00:00Z >/dev/null
assert_contains "verdict object -> label only" "| GO WITH DEFERRALS |" "$(grep 'pay-7' "$tmp/l3.md")"

# --- list / bad input ---
assert_eq "list on missing ledger" "NONE" "$("$RC" list --ledger "$tmp/none.md")"
"$RC" record "$tmp/missing.json" --ledger "$ledger" >/dev/null 2>&1; assert_eq "missing run-state -> exit 2" "2" "$?"

rm -rf "$tmp"
echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
