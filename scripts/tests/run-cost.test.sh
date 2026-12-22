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
  printf '{"type":"user","message":{"content":"run %s"}}\n' "$bundle"
  line m1 2026-01-01T10:00:00Z claude-opus-5-5 1000000 0 0
  line m1 2026-01-01T10:00:00Z claude-opus-5-5 1000000 0 0       # same API call split in two lines -> counted once
  line m2 2026-01-01T11:00:00Z claude-opus-5-5 0 1000000 100000
} > "$pdir/s1.jsonl"
line a1 2026-01-01T10:30:00Z claude-sonnet-5-5 1000000 0 0 > "$pdir/s1/subagents/agent-a.jsonl"
printf '{"type":"user","message":{"content":"another task"}}\n' > "$pdir/s2.jsonl"
line x1 2026-01-01T10:00:00Z claude-opus-5-5 9000000 0 0 >> "$pdir/s2.jsonl"

# --- first iteration: opus 1M in ($4) + 1M cache read ($0.20) + 0.1M out ($2) + sonnet 1M in ($2) = 8.20 ---
out="$("$RC" record "$state" --ledger "$ledger" --projects-root "$root" --now 2026-01-01T12:00:00Z)"
assert_contains "summary line priced" '≈ $8.20' "$out"
assert_contains "dedupes split API call, counts subagent" "calls 2/1" "$out"
assert_contains "unrelated session ignored" "sessions 1" "$out"
row="$(grep '| pay-1 |' "$ledger")"
assert_contains "row carries run, round and verdict" "| pay-1-r1 · R1 | GO |" "$row"
assert_contains "row carries peak main context" "| 1.0M |" "$row"
assert_contains "ledger has header" "# QA cost ledger (personal)" "$(cat "$ledger")"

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

# --- list / bad input ---
assert_eq "list on missing ledger" "NONE" "$("$RC" list --ledger "$tmp/none.md")"
"$RC" record "$tmp/missing.json" --ledger "$ledger" >/dev/null 2>&1; assert_eq "missing run-state -> exit 2" "2" "$?"

rm -rf "$tmp"
echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
