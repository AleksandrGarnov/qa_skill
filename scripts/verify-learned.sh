#!/usr/bin/env bash
# Learned-risk gate — a component's KNOWN recurring risk (from qa-knowledge.md, distilled from prior
# docs) must be addressed when this change touches that component. Closes the loop: the system can't
# re-ship a class of bug it already learned about. Fails closed if an in-play recurring risk has no
# addressing row in the manifest's `## Learned risks` section.
#
# STRUCTURAL only (like the Test-Gap / technique gates): it checks each in-play component has an
# addressed-or-reasoned-N/A row; whether the chosen technique TRULY mitigates the risk is semantic,
# verified at the step-6.5 review. "In play" = the KB component keyword appears in the frozen changed
# surfaces for this run.
#
# Usage: verify-learned.sh <manifest.md> <knowledge-file> <surfaces-file>
# Output: LEARNED-OK (exit 0) or violations (exit 1).
set -uo pipefail

man="${1:?usage: verify-learned.sh <manifest.md> <knowledge-file> <surfaces-file>}"
kb="${2:?usage: verify-learned.sh <manifest.md> <knowledge-file> <surfaces-file>}"
surf="${3:?usage: verify-learned.sh <manifest.md> <knowledge-file> <surfaces-file>}"
[ -f "$man" ]  || { echo "MANIFEST-MISSING: $man"; exit 1; }
[ -f "$surf" ] || { echo "SURFACES-MISSING: $surf"; exit 1; }
# No KB yet (first-ever run / none distilled) -> nothing to enforce.
[ -f "$kb" ] || { echo "LEARNED-OK: no knowledge base yet (nothing learned to enforce)"; exit 0; }

SECT_RE="${QA_RE_LEARNED:-Learned risks|Learned-risk|Known risks}"
viol=0; fail() { echo "FAIL: $*"; viol=$((viol+1)); }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# changed surfaces as a single lowercased blob to test component keywords against
surfblob="$(tr 'A-Z' 'a-z' < "$surf")"

# KB rows -> in-play components. A row is in play when one of its "Code paths" patterns (comma-separated,
# each a case-insensitive regex) matches a changed surface; a row without that column/cell falls back to its component name appearing
# in the surfaces. The name alone rarely matches a path ("withdrawal cascade" vs CascadeSwitcher.php), which
# left this gate silent on every real run until the paths column existed.
python3 - "$kb" "$surf" > "$tmp/inplay" <<'PY'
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
for l in lines:
    if not re.match(r"^\|\s*\d+\s*\|", l):
        continue
    cells = [c.strip() for c in l.strip().strip("|").split("|")]
    if len(cells) < 3 or not cells[1]:
        continue
    comp, risk = cells[1], cells[2]
    rx = cells[pcol] if pcol is not None and pcol < len(cells) else ""
    pats = [x.strip() for x in rx.split(",") if x.strip()]
    if pats:
        hit, bad = False, None
        for pat in pats:
            try:
                hit = hit or re.search(pat, surfaces, re.I) is not None
            except re.error:
                bad = pat
        if bad:
            print(f"BADRX\t{comp}\t{bad}")
            continue
    else:
        hit = comp.lower() in surfaces
    if hit:
        print(f"{comp}\t{risk}")
PY
if grep -q '^BADRX' "$tmp/inplay"; then
  grep '^BADRX' "$tmp/inplay" | while IFS=$'\t' read -r _ comp rx; do echo "FAIL: knowledge row '$comp' has an invalid Code paths regex: $rx"; done
  echo "---"; echo "knowledge base has invalid regex(es) — fix qa-knowledge.md"; exit 1
fi
[ -f "$tmp/inplay" ] || : > "$tmp/inplay"

if [ ! -s "$tmp/inplay" ]; then
  echo "LEARNED-OK: no changed surface matches a known-risk component"
  exit 0
fi

# the manifest must carry a ## Learned risks section addressing each in-play component
has_sect=0
awk -v R="$SECT_RE" '$0 ~ ("^## +(" R ")"){f=1} END{exit !f}' "$man" && has_sect=1
if [ "$has_sect" -ne 1 ]; then
  comps="$(cut -f1 "$tmp/inplay" | sort -u | paste -sd, -)"
  fail "manifest has no '## Learned risks' section, but the change touches component(s) with known recurring risks [$comps] — recall qa-knowledge and address each (an item/technique) or state 'N/A — <reason>'. See qa-knowledge.md"
  echo "---"; echo "$viol learned-risk violation(s)"; exit 1
fi

# parse ## Learned risks rows: component(col after #) + addressed cell
awk -v R="$SECT_RE" '
  $0 ~ ("^## +(" R ")"){ins=1;seen=0;next} ins&&/^## /{ins=0}
  ins&&/^\|/{
    body=$0; sub(/^\|/,"",body); sub(/\|[[:space:]]*$/,"",body); n=split(body,f,"|")
    c1=f[1]; gsub(/[[:space:]]/,"",c1); if(c1 ~ /^:?-+:?$/)next
    if(!seen){seen=1;next}
    # columns: # | Component | Recurring risk | Addressed by / N-A
    comp=f[2]; addr=f[n]
    gsub(/^[[:space:]]+|[[:space:]]+$/,"",comp); gsub(/\t/," ",comp)
    gsub(/^[[:space:]]+|[[:space:]]+$/,"",addr); gsub(/\t/," ",addr)
    if(comp!="") print comp "\t" addr
  }
' "$man" > "$tmp/addressed"

na_re='n/?a|not applicable|does ?n.t (touch|apply)|out of scope|no longer'
# each in-play component must have an addressing row that is non-empty (items/technique) or reasoned N/A
cut -f1 "$tmp/inplay" | sort -u | while IFS= read -r comp; do
  [ -n "$comp" ] || continue
  key="$(printf '%s' "$comp" | tr 'A-Z' 'a-z')"
  row="$(K="$key" awk -F'\t' 'index(tolower($1), ENVIRON["K"]) {print; exit}' "$tmp/addressed")"
  if [ -z "$row" ]; then
    echo "MISS	$comp"; continue
  fi
  addr="$(printf '%s' "$row" | cut -f2)"
  real="$(printf '%s' "$addr" | sed -E 's/(n\/?a|not applicable)//ig; s/[[:space:]]+/ /g; s/^ //; s/ $//')"
  if [ -z "$real" ]; then echo "EMPTY	$comp"; fi
done > "$tmp/bad"

while IFS=$'\t' read -r kind comp; do
  case "$kind" in
    MISS)  fail "changed component '$comp' has a known recurring risk but no row in ## Learned risks — address it (item/technique) or 'N/A — <reason>'";;
    EMPTY) fail "changed component '$comp' has a ## Learned risks row with no addressing item/technique and no N/A reason";;
  esac
done < "$tmp/bad"

if [ "$viol" -eq 0 ]; then
  echo "LEARNED-OK: every changed component with a known recurring risk is addressed (mitigation adequacy verified at step 6.5)"
  exit 0
fi
echo "---"
echo "$viol learned-risk violation(s) — a class of bug the corpus already taught us is unaddressed"
exit 1
