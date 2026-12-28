#!/usr/bin/env bash
# PreToolUse hook: a QA agent's `rm` whose path is a variable, `$(…)` or a wildcard is refused at once.
#
# Why: Claude Code asks the user to confirm such a removal even when permission prompts are off. The main session gives
# up after two minutes, an agent waits without limit: a real adversary stood for 76 minutes on `rm -rf "$(cat …)"`, its
# very last command, with the user away. A refusal costs one turn, and the agent writes the path out or leaves the file.
#
# Only the plugin's own agents (qa-*). Text in a here-document or in single quotes (a script being written, a
# command for the stand) isn't a removal on this machine and passes.
#
# Usage: agent-rm.sh   # PreToolUse event JSON on stdin (hooks/hooks.json). Exit 0 = go on, 2 = refused.
set -uo pipefail
input="$(cat 2>/dev/null || true)"
[[ "$input" == *'"agent_type"'* && "$input" == *rm\ * ]] || exit 0
QA_HOOK_EVENT="$input" python3 -I - <<'PY'
import json, os, re, sys
try:
    e = json.loads(os.environ['QA_HOOK_EVENT'])
    agent, cmd = str(e.get('agent_type') or ''), str((e.get('tool_input') or {}).get('command') or '')
except (ValueError, AttributeError):
    sys.exit(0)
if not agent.split(':')[-1].startswith('qa-'):
    sys.exit(0)
cmd = re.sub(r"(?s)<<-?\s*(['\"]?)(\w+)\1([^\n]*)\n.*?(?:^\s*\2\s*$|\Z)", r'\3', cmd, flags=re.M)
cmd = re.sub(r"'[^']*'", "''", cmd)
for m in re.finditer(r'(?:^|[;&|({\n]|\b(?:do|then|else|sudo|command|xargs))[ \t]*rm[ \t]+([^;&|\n]*)', cmd):
    if re.search(r'[$`*?{]', m.group(1)):
        print('This command was not run: `rm` with a variable, `$(…)` or a wildcard makes Claude Code wait for the user, and nobody may be there. '
              'Files in your own temporary folder: leave them, the system clears it, and repeat the rest of the command without the `rm`. '
              'Anything else you created: write its path out in full.', file=sys.stderr)
        sys.exit(2)
PY
