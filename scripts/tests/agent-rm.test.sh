#!/usr/bin/env bash
# Self-contained tests for agent-rm.sh (no removal that makes an agent wait for the user).
set -uo pipefail
S="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/agent-rm.sh"; pass=0; fail=0
# at <description> <expected rc> <command> [agent_type]
at() {
  local rc; python3 -I -c 'import json,sys; e={"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}; e.update({"agent_type":sys.argv[2]} if sys.argv[2] else {}); print(json.dumps(e))' "$3" "${4-qa-skill:qa-adversary}" | bash "$S" 2>/dev/null; rc=$?
  if [ "$rc" = "$2" ]; then echo "ok   - $1"; pass=$((pass+1)); else echo "FAIL - $1 (rc $rc, expected $2)"; fail=$((fail+1)); fi
}
at "path from a command" 2 'ls; rm -rf "$(cat /tmp/.dir)"'
at "path from a variable" 2 'D=/tmp/x; rm -rf $D'
at "files under a variable" 2 'rm -f $D/a.php $D/b.php'
at "wildcard" 2 'cd /tmp/x && rm -f *.out 2>/dev/null'
at "in a loop" 2 'for t in a b; do rm $t; done'
at "on its own line" 2 $'echo done\nrm -rf "$D"'
at "every plugin agent, installed by symlink too" 2 'rm -rf $D' qa-executor
at "path written out" 0 'rm -rf /tmp/tmp.Ab12 2>/dev/null; echo $?'
at "variable elsewhere in the command" 0 'rm /tmp/a.txt; echo "$D"'
at "docker run --rm" 0 'docker run --rm -v "$PWD":/app $IMG ls *'
at "a method called rm" 0 'echo $rm->invoke($x)'
at "text about rm" 0 'echo "never rm $D"'
at "a script being written" 0 $'cat > a.sh <<\'EOF\'\ntrap \'x\' EXIT\nrm -rf "$tmp"\nEOF\nbash a.sh'
at "after a here-document it still counts" 2 $'cat > a.sh <<EOF\nls\nEOF\nrm -rf $D'
at "quoted command for the stand" 0 "ssh host 'cd /tmp && rm -f \$D/*'"
at "another plugin's agent" 0 'rm -rf $D' general-purpose
at "main session" 0 'rm -rf $D' ""
printf 'garbage "agent_type" rm x' | bash "$S"; [ $? = 0 ] && { echo "ok   - broken input lets the call through"; pass=$((pass+1)); } || { echo "FAIL - broken input"; fail=$((fail+1)); }
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
