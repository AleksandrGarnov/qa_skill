#!/usr/bin/env bash
# Removes the symlinks that install.sh created in ~/.claude/skills and ~/.claude/agents.
# Safe: only removes a skill entry when it is a SYMLINK pointing back into THIS repo's ./skills —
# a real directory or a symlink to somewhere else (a differently-sourced skill of the same name)
# is left untouched.
set -euo pipefail

SRC="$(cd "$(dirname "$0")/skills" && pwd)"
DEST="$HOME/.claude/skills"

removed=0
for skill in "$SRC"/*/; do
  name="$(basename "$skill")"
  target="$DEST/$name"
  [ -L "$target" ] || { [ -e "$target" ] && echo "skip (not our symlink): $target"; continue; }
  # resolve the link target and compare against this repo's skill dir
  link="$(readlink "$target")"
  case "$link" in
    "$skill"|"${skill%/}") rm -f "$target"; echo "unlinked: $name"; removed=$((removed+1));;
    *) echo "skip (symlink points elsewhere): $target -> $link";;
  esac
done

# agents linked by install.sh — only symlinks pointing back into THIS repo's ./agents
AGENTS_SRC="$(cd "$(dirname "$0")/agents" 2>/dev/null && pwd)" || AGENTS_SRC=""
if [ -n "$AGENTS_SRC" ]; then
  for agent in "$AGENTS_SRC"/*.md; do
    target="$HOME/.claude/agents/$(basename "$agent")"
    [ -L "$target" ] || continue
    if [ "$(readlink "$target")" = "$agent" ]; then rm -f "$target"; echo "unlinked: agent $(basename "$agent" .md)"; removed=$((removed+1)); fi
  done
fi

echo "Done. Removed $removed symlink(s). Restart Claude Code."
