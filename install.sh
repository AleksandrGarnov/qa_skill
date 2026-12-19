#!/usr/bin/env bash
# Symlinks all skills from ./skills into ~/.claude/skills and all agents from ./agents into
# ~/.claude/agents (globally, into every project). Safe to re-run; a git pull updates them automatically.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/skills"
DEST="$HOME/.claude/skills"
mkdir -p "$DEST"

for skill in "$SRC"/*/; do
  name="$(basename "$skill")"
  target="$DEST/$name"
  rm -rf "$target"
  ln -s "$skill" "$target"
  echo "linked: $name -> $target"
done

# Bounded subagents (turn cap, model, tool set) used by test-iteration and branch-review.
AGENTS_DEST="$HOME/.claude/agents"
mkdir -p "$AGENTS_DEST"
for agent in "$ROOT"/agents/*.md; do
  target="$AGENTS_DEST/$(basename "$agent")"
  if [ -e "$target" ] && [ ! -L "$target" ]; then echo "skip (not our symlink): $target"; continue; fi
  rm -f "$target"
  ln -s "$agent" "$target"
  echo "linked: agent $(basename "$agent" .md) -> $target"
done

echo "Done. Restart Claude Code."
