#!/usr/bin/env bash
# QA knowledge base — per-component failure-mode profiles distilled from prior docs by `qa-learn`.
# The richer sibling of learned-checks.sh: where learned-checks holds concrete checks, this holds the
# STANDING RISK PROFILE of a component — the failure category that keeps recurring there and the
# technique/check a future run must therefore apply. Read at step 1 (recall) + step 5 (technique bias),
# and enforced by verify-learned.sh (a known recurring risk for a changed component must be addressed).
# Plain markdown + grep/awk — no model; the intelligence is `qa-learn`'s curation, not retrieval.
#
# Usage:
#   qa-knowledge.sh add   <file> "<component>" "<recurring-risk>" "<required technique/check>" [freq] [source] [date] [--paths "<pattern>, <pattern>"]
#   qa-knowledge.sh list  <file>
#   qa-knowledge.sh match <file> <keyword> [keyword...]     # rows whose component matches any keyword (or NONE)
#   qa-knowledge.sh match-surfaces <file> <surfaces.txt>   # rows whose Code paths pattern matches a changed surface (or NONE)
#
# `--paths` is the component's code-path patterns: comma-separated, each a case-insensitive regex over file
# paths / class names (e.g. 'CascadeSwitcher, AutoCascading, WithdrawalService'); commas, not '|', since
# '|' is the table's column separator. It is what ties a human-named component ("Withdrawal
# cascade") to the files a change touches; verify-learned.sh and match-surfaces use it. A file without the
# column (older base) still works through the component name.
set -uo pipefail

cmd="${1:-}"; file="${2:-}"
[ -n "$cmd" ] && [ -n "$file" ] || { echo "usage: qa-knowledge.sh add|list|match <file> ..." >&2; exit 2; }

header() {
  cat <<'MD'
# QA knowledge base
> Per-component failure-mode profiles distilled from prior QA docs by `qa-learn`. Each row: a component's
> recurring risk (the "why not caught" category / repeated bug class) and the technique or check a future
> run touching that component must apply. Step 1 recalls it; step 5 biases technique selection; and
> `verify-learned.sh` fails closed if a changed component's known recurring risk isn't addressed.
> Append-only; `qa-learn` dedupes and re-ranks. One row per component × recurring-risk.

| # | Component / area | Recurring risk (category) | Required technique / check | Freq | Learned from | Code paths |
|---|------------------|---------------------------|----------------------------|------|--------------|--------------------|
MD
}

datarows() {
  if [ -f "$file" ]; then grep -cE '^\|[[:space:]]*[0-9]+[[:space:]]*\|' "$file" 2>/dev/null || true; else echo 0; fi
}

case "$cmd" in
  add)
    paths=""; args=()
    for a in "${@:3}"; do
      if [ "${want_paths:-0}" = 1 ]; then paths="$a"; want_paths=0; continue; fi
      [ "$a" = "--paths" ] && { want_paths=1; continue; }
      args+=("$a")
    done
    set -- "$1" "$2" "${args[@]}"
    comp="${3:-}"; risk="${4:-}"; req="${5:-}"; freq="${6:-1}"; src="${7:-}"; date="${8:-$(date +%F)}"
    [ -n "$comp" ] && [ -n "$risk" ] && [ -n "$req" ] || { echo 'usage: qa-knowledge.sh add <file> "<component>" "<recurring-risk>" "<required technique/check>" [freq] [source] [date]' >&2; exit 2; }
    for v in comp risk req freq src paths; do printf -v "$v" '%s' "$(printf '%s' "${!v}" | tr '|' '/' | tr '\n' ' ')"; done
    [ -n "$src" ] || src="-"
    [ -f "$file" ] || header > "$file"
    n=$(( $(datarows) + 1 ))
    if head -20 "$file" | grep -qi 'code paths'; then
      printf '| %s | %s | %s | %s | %s | %s | %s |\n' "$n" "$comp" "$risk" "$req" "$freq" "$src" "$paths" >> "$file"
    else
      printf '| %s | %s | %s | %s | %s | %s |\n' "$n" "$comp" "$risk" "$req" "$freq" "$src" >> "$file"
    fi
    echo "KNOWLEDGE-ADDED: #$n ($comp: $risk -> $req)"
    ;;
  list)
    if [ ! -f "$file" ] || [ "$(datarows)" -eq 0 ]; then echo "NONE"; exit 0; fi
    grep -E '^\|[[:space:]]*[0-9]+[[:space:]]*\|' "$file"
    ;;
  match)
    shift 2
    [ "$#" -ge 1 ] || { echo "usage: qa-knowledge.sh match <file> <keyword> [keyword...]" >&2; exit 2; }
    if [ ! -f "$file" ] || [ "$(datarows)" -eq 0 ]; then echo "NONE"; exit 0; fi
    # match on the Component column (col 2) only — so a keyword doesn't match a risk/technique by accident
    pat="$(printf '%s|' "$@")"; pat="${pat%|}"
    out="$(awk -F'|' -v pat="$pat" '
      /^\|[[:space:]]*[0-9]+[[:space:]]*\|/ {
        c=$3; gsub(/^[[:space:]]+|[[:space:]]+$/,"",c)
        if (tolower(c) ~ tolower(pat)) print
      }' "$file")"
    [ -n "$out" ] && printf '%s\n' "$out" || echo "NONE"
    ;;
  match-surfaces)
    surf="${3:-}"
    [ -n "$surf" ] || { echo "usage: qa-knowledge.sh match-surfaces <file> <surfaces.txt>" >&2; exit 2; }
    [ -f "$surf" ] || { echo "SURFACES-MISSING: $surf"; exit 1; }
    if [ ! -f "$file" ] || [ "$(datarows)" -eq 0 ]; then echo "NONE"; exit 0; fi
    python3 - "$file" "$surf" <<'PY'
import re, sys
kb, surf = sys.argv[1], sys.argv[2]
surfaces = open(surf, encoding="utf-8", errors="replace").read().lower()
lines = open(kb, encoding="utf-8").read().splitlines()
pcol = None
for l in lines:
    if l.startswith("|") and "component" in l.lower():
        cells = [c.strip().lower() for c in l.strip().strip("|").split("|")]
        pcol = next((i for i, c in enumerate(cells) if "path" in c), None)
        break
out = []
for l in lines:
    if not re.match(r"^\|\s*\d+\s*\|", l):
        continue
    cells = [c.strip() for c in l.strip().strip("|").split("|")]
    comp = cells[1].lower() if len(cells) > 1 else ""
    rx = cells[pcol] if pcol is not None and pcol < len(cells) else ""
    pats = [x.strip() for x in rx.split(",") if x.strip()]
    hit = False
    if pats:
        for pat in pats:
            try:
                if re.search(pat, surfaces, re.I):
                    hit = True
            except re.error:
                pass
    elif comp:
        hit = comp in surfaces
    if hit:
        out.append(l)
print("\n".join(out) if out else "NONE")
PY
    ;;
  *)
    echo "unknown command: $cmd (use add|list|match|match-surfaces)" >&2; exit 2;;
esac
