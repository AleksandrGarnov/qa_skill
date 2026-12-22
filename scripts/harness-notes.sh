#!/usr/bin/env bash
# Harness notes — what a QA run had to find out to drive the project's stand, kept for the next run.
#
# Executor batches report `prompt-gap: <what was missing>` when their prompt lacked something they had to
# dig out themselves (how to build a request, which container runs what, a required field). Without a
# store, the next task in the same project pays for the same digging. The main session appends every gap
# here; every batch prompt then carries the file, so the knowledge accumulates run over run.
#
# Plain markdown, append-only, de-duplicated on the note text (case- and space-insensitive).
#
# Usage:
#   harness-notes.sh add  <file> <task> "<note>"   # append one note (ADDED / DUPLICATE)
#   harness-notes.sh show <file>                   # print the notes (or NONE)
set -uo pipefail

cmd="${1:-}"; file="${2:-}"
[ -n "$cmd" ] && [ -n "$file" ] || { echo "usage: harness-notes.sh add <file> <task> \"<note>\" | show <file>" >&2; exit 2; }

norm() { printf '%s' "$1" | tr '\n|' '  ' | tr -s '[:space:]' ' ' | sed -E 's/^ //; s/ $//'; }

case "$cmd" in
  add)
    task="$(norm "${3:-}")"; note="$(norm "${4:-}")"
    note="$(printf '%s' "$note" | sed -E 's/^prompt-gaps?:[[:space:]]*//I')"
    [ -n "$task" ] && [ -n "$note" ] || { echo "usage: harness-notes.sh add <file> <task> \"<note>\"" >&2; exit 2; }
    if [ ! -f "$file" ]; then
      mkdir -p "$(dirname "$file")" || exit 1
      printf '# QA harness notes\n> How to drive this project'"'"'s stand — what past runs had to find out themselves (`prompt-gap:` from executor batches).\n> Every executor batch prompt carries this file. Append-only; one note per line.\n\n' > "$file"
    fi
    key="$(printf '%s' "$note" | tr '[:upper:]' '[:lower:]')"
    if K="$key" awk 'BEGIN{k=ENVIRON["K"]} /^- /{ l=tolower($0); sub(/^- \[[^]]*\] /,"",l); if (l==k) f=1 } END{exit !f}' "$file"; then
      echo "DUPLICATE"; exit 0
    fi
    printf -- '- [%s %s] %s\n' "$(date -u +%Y-%m-%d)" "$task" "$note" >> "$file"
    echo "ADDED"
    ;;
  show)
    if [ -f "$file" ] && grep -q '^- ' "$file"; then cat "$file"; else echo "NONE"; fi
    ;;
  *)
    echo "unknown command: $cmd (use add|show)" >&2; exit 2
    ;;
esac
