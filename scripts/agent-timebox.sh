#!/usr/bin/env bash
# PreToolUse hook: keeps the qa-adversary agent inside its 10 minutes.
#
# Why: the agent had only a call budget. In a real run it attacked for 25 minutes on a slow stand while the
# checklist waited for it. An agent doesn't watch the clock, and a budget written only in its prompt gets ignored.
#
# The clock starts at the agent's first Bash call. Past 10 minutes one call is refused with the instruction to
# stop, clean up and reply; the next calls pass, so cleanup isn't blocked. Repeated every 3 minutes.
# 12 minutes without a call = the agent was resumed later: the clock starts again.
#
# Usage: agent-timebox.sh   # PreToolUse event JSON on stdin (hooks/hooks.json). Exit 0 = go on, 2 = refused.
#   QA_TIMEBOX_NOW=<epoch> fixes the clock in tests.
set -uo pipefail
input="$(cat 2>/dev/null || true)"
[[ "$input" == *qa-adversary* ]] || exit 0
IFS=$'\t' read -r type id < <(jq -r '[.agent_type // "-", .agent_id // "-"] | @tsv' <<< "$input" 2>/dev/null) || exit 0
[ "${type##*:}" = "qa-adversary" ] && [[ "$id" =~ ^[A-Za-z0-9_-]{2,}$ ]] || exit 0

limit=600; again=180; idle=720
now="${QA_TIMEBOX_NOW:-$(date +%s)}"
dir="${TMPDIR:-/tmp}/qa-timebox-$(id -u)"; f="$dir/$id"
mkdir -p "$dir" 2>/dev/null || exit 0
start=""; last=""; told=""
[ -f "$f" ] && read -r start last told < "$f"
[[ "$start $last $told" =~ ^[0-9]+\ [0-9]+\ [0-9]+$ ]] && [ $((now - last)) -le "$idle" ] || { start="$now"; told=0; }
refuse=0
[ $((now - start)) -ge "$limit" ] && [ $((now - told)) -ge "$again" ] && { refuse=1; told="$now"; }
printf '%s %s %s\n' "$start" "$now" "$told" > "$f" 2>/dev/null || exit 0
[ "$refuse" = 1 ] || exit 0
echo "⏱ $(( (now - start) / 60 )) min of your 10 are used: this call was not run. Start no new attack. If the call was cleanup or reads the result of an attack already made, repeat it — it will pass. Then stop your background processes on the stand, remove the data you created and reply with what is done plus \`budget exhausted: <attacks left>\`." >&2
exit 2
