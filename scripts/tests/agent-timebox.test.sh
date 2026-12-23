#!/usr/bin/env bash
# Self-contained tests for agent-timebox.sh (the adversary's 10 minutes).
set -uo pipefail
S="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/agent-timebox.sh"; pass=0; fail=0
TMPDIR="$(mktemp -d)"; export TMPDIR; trap 'rm -rf "$TMPDIR"' EXIT
# at <description> <expected rc> <epoch> [agent_type] [agent_id]
at() {
  local rc; printf '{"tool_name":"Bash","agent_type":"%s","agent_id":"%s","tool_input":{"command":"ls"}}' "${4-qa-skill:qa-adversary}" "${5-a1}" | QA_TIMEBOX_NOW="$3" bash "$S" 2>"$TMPDIR/err"; rc=$?
  if [ "$rc" = "$2" ]; then echo "ok   - $1"; pass=$((pass+1)); else echo "FAIL - $1 (rc $rc, expected $2)"; cat "$TMPDIR/err"; fail=$((fail+1)); fi
}
at "first call starts the clock" 0 1000
at "9 minutes in" 0 1540
at "10 minutes: refused" 2 1600
grep -q 'budget exhausted' "$TMPDIR/err" && { echo "ok   - says what to do"; pass=$((pass+1)); } || { echo "FAIL - says what to do"; fail=$((fail+1)); }
at "the repeated call passes (cleanup)" 0 1605
at "still passes within 3 minutes" 0 1779
at "reminded again after 3 minutes" 2 1780
at "another adversary has its own clock" 0 1780 qa-skill:qa-adversary a2
at "manual install, no prefix" 0 1000 qa-adversary a3
at "manual install is limited too" 2 1610 qa-adversary a3
at "resumed later: the clock starts again" 0 9000
at "other agents aren't limited" 0 1000 qa-skill:qa-executor b1
at "other agents aren't limited, later" 0 5000 qa-skill:qa-executor b1
at "no agent (main session)" 0 5000 "" ""
at "an id that isn't a plain name is ignored" 0 5000 qa-skill:qa-adversary ../x
printf 'garbage qa-adversary' | bash "$S"; [ $? = 0 ] && { echo "ok   - broken input lets the call through"; pass=$((pass+1)); } || { echo "FAIL - broken input"; fail=$((fail+1)); }
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
