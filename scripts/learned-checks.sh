#!/usr/bin/env bash
# Learned-checks store — the feedback loop that makes QA smarter over time WITHOUT training a model.
# A growing, project-level table of checks distilled from real outcomes (escaped defects, recurring
# killer items). Step 12 appends to it; step 5 reads the rows matching the change so a check that
# caught a bug before re-enters every relevant future checklist. Plain markdown + grep — no embeddings.
#
# Usage:
#   learned-checks.sh add   <file> "<component>" "<check>" "<why>" [date]   # append a learned check
#   learned-checks.sh list  <file>                                         # print all rows (or NONE)
#   learned-checks.sh match <file> <keyword> [keyword...]                  # rows whose component/check
#                                                                          #   matches any keyword (or NONE)
#   learned-checks.sh scan  <docs-dir>                                     # BACKFILL: mine existing
#                                                                          #   reports for bug candidates
#   learned-checks.sh harvest <found-bugs.md> <report.md> [surfaces.txt]   # save the report's bugs (no duplicates)
#   learned-checks.sh match-surfaces <found-bugs.md> <surfaces.txt> [max]  # past bugs in the files this change
#                                                                          #   touches: worst, then newest first
#
# Two files: learned-checks.md is curated by hand (checks worth repeating); found-bugs.md is filled by the Stop
# hook after every round, so a bug found in an ordinary NO-GO run is remembered without anyone deciding to.
set -uo pipefail

cmd="${1:-}"; file="${2:-}"
[ -n "$cmd" ] && [ -n "$file" ] || { echo "usage: learned-checks.sh add|list|match <file> ..." >&2; exit 2; }

header() {
  cat <<'MD'
# Learned checks
> Checks distilled from real outcomes — escaped defects (after a GO) and recurring killer items.
> Step 5 pulls the rows matching the changed components into the checklist, so a check that caught a
> bug before cannot quietly drop out of future runs. Append-only; one row per learned check.

| # | Component / area | Check (what to verify) | Why (the escape/recurrence that taught it) | Added |
|---|------------------|------------------------|--------------------------------------------|-------|
MD
}

# count existing data rows (lines starting with `| <number>`); always one clean integer on stdout
datarows() {
  if [ -f "$file" ]; then
    grep -cE '^\|[[:space:]]*[0-9]+[[:space:]]*\|' "$file" 2>/dev/null || true
  else
    echo 0
  fi
}

case "$cmd" in
  add)
    comp="${3:-}"; check="${4:-}"; why="${5:-}"; date="${6:-$(date +%F)}"
    [ -n "$comp" ] && [ -n "$check" ] && [ -n "$why" ] || { echo 'usage: learned-checks.sh add <file> "<component>" "<check>" "<why>" [date]' >&2; exit 2; }
    # sanitize pipes so the row stays a valid single table row
    for v in comp check why; do printf -v "$v" '%s' "$(printf '%s' "${!v}" | tr '|' '/' | tr '\n' ' ')"; done
    [ -f "$file" ] || header > "$file"
    n=$(( $(datarows) + 1 ))
    printf '| %s | %s | %s | %s | %s |\n' "$n" "$comp" "$check" "$why" "$date" >> "$file"
    echo "LEARNED-CHECK-ADDED: #$n ($comp)"
    ;;
  list)
    if [ ! -f "$file" ] || [ "$(datarows)" -eq 0 ]; then echo "NONE"; exit 0; fi
    grep -E '^\|[[:space:]]*[0-9]+[[:space:]]*\|' "$file"
    ;;
  match)
    shift 2
    [ "$#" -ge 1 ] || { echo "usage: learned-checks.sh match <file> <keyword> [keyword...]" >&2; exit 2; }
    if [ ! -f "$file" ] || [ "$(datarows)" -eq 0 ]; then echo "NONE"; exit 0; fi
    pat="$(printf '%s|' "$@")"; pat="${pat%|}"     # keyword1|keyword2|...
    out="$(grep -E '^\|[[:space:]]*[0-9]+[[:space:]]*\|' "$file" | grep -iE "$pat" || true)"
    [ -n "$out" ] && printf '%s\n' "$out" || echo "NONE"
    ;;
  scan)
    # Backfill helper: mine the EXISTING reports in a docs dir for bug candidates, so the store can be
    # seeded from history (not only from new runs). Mechanical extraction; an agent/human then curates
    # which candidates become learned checks (recurring / high-value) and runs `add` for each.
    # Here the 2nd arg ($file) is a DOCS DIRECTORY.  Output: <report-file>\t<bug heading>  (or NONE).
    dir="$file"
    [ -d "$dir" ] || { echo "DOCS-DIR-MISSING: $dir"; exit 1; }
    out="$(bash "$(dirname "${BASH_SOURCE[0]}")/doc-files.sh" "$dir" | xargs -0 grep -lE '^## Found bugs|^# Test Report' /dev/null 2>/dev/null | while IFS= read -r rep; do
      awk -v f="$rep" '
        /^## Found bugs/ {insec=1; next}
        insec && /^## / {insec=0}
        insec && /^### / { h=$0; sub(/^###[[:space:]]*/,"",h); if (h !~ /^<.*>$/) print f "\t" h }
      ' "$rep"
    done)"
    [ -n "$out" ] && printf '%s\n' "$out" || echo "NONE"
    ;;
  harvest|match-surfaces)
    [ -n "${3:-}" ] || { echo "usage: learned-checks.sh harvest <found-bugs.md> <report.md> [surfaces.txt] | match-surfaces <found-bugs.md> <surfaces.txt> [max]" >&2; exit 2; }
    [ -f "$3" ] || { echo "FILE-MISSING: $3"; exit 1; }
    python3 -I - "$@" <<'PY'
import datetime, fcntl, os, re, sys
cmd, store, src = sys.argv[1:4]
extra = sys.argv[4] if len(sys.argv) > 4 else ''
HEAD = """# Found bugs
> Filled automatically after every QA round (`learned-checks.sh harvest`, run by the Stop hook): one row per bug.
> Step 5 reads the rows whose code paths match the changed files. The row says what broke then, not whether it is
> fixed now. Delete a row that turned out not to be a bug.

| # | Component | What broke | Severity | Bug | Code paths | Found |
|---|-----------|------------|----------|-----|------------|-------|
"""
RANK = {'blocker': 0, 'critical': 0, 'major': 1, 'medium': 2, 'minor': 3}

def read(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        return f.read()

def rows(text):
    out = []
    for l in text.splitlines():
        if re.match(r'^\|\s*\d+\s*\|', l):
            c = [x.strip() for x in l.strip().strip('|').split('|')]
            if len(c) >= 7:
                out.append((c, l))
    return out

def norm(s):
    return re.sub(r'\W+', ' ', s.lower()).strip()

def cell(s, limit=0):
    s = re.sub(r'\s+', ' ', s.replace('|', '/').replace('`', '')).strip()
    return s[:limit - 1].rstrip() + '…' if limit and len(s) > limit else s

if cmd == 'match-surfaces':
    surfaces = read(src)
    m = re.search(r'/runs/([^/]+)/[^/]+/[^/]+$', os.path.abspath(src))
    own = m.group(1).lower() if m else None     # this task's own bugs come in as prior findings
    hits = []
    for i, (c, line) in enumerate(rows(read(store)) if os.path.isfile(store) else []):
        if own and re.match(re.escape(own) + r'(\W|$)', c[4].lower()):
            continue
        for pat in (x.strip() for x in c[5].split(',')):
            try:
                if pat and re.search(pat, surfaces, re.I):
                    hits.append((RANK.get(c[3].lower(), 2), -i, line))
                    break
            except re.error:
                pass
    top = int(extra or 12)
    print('\n'.join(h[2] for h in sorted(hits)[:top]) or 'NONE')
    if len(hits) > top:
        print(f'MORE: {len(hits) - top} further row(s) match; see {store}')
    sys.exit(0)

# --- harvest ---
report = read(src)
surf = extra or os.path.join(os.path.dirname(src), 'surfaces.txt')
files = []
for l in read(surf).splitlines() if os.path.isfile(surf) else []:
    f = l.split('::')[0].strip()
    if f and not f.startswith('@') and f not in files:
        files.append(f)
code = [f for f in files if not re.search(r'(^|/)(tests?|spec|docs)/|\.(md|lock)$', f, re.I)]
task = os.path.basename(os.path.dirname(os.path.dirname(os.path.abspath(src))))
day = datetime.date.fromtimestamp(os.path.getmtime(src))     # the report's day: old reports can be loaded later

def esc(path):
    return re.sub(r'([.+()\[\]$^*?{}\\])', r'\\\1', path)

def paths_for(text, rest):
    """Where the bug lives: the changed files it names plus the classes in its fingerprint."""
    def named(t):
        return [f for f in files if re.search(r'(?<!\w)' + re.escape(os.path.basename(f).split('.')[0]) + r'(?!\w)', t)]
    pats = [esc(f) for f in named(text)]
    for n in re.findall(r'\b[A-Z][a-z0-9]+(?:[A-Z][a-z0-9]*)+\b', text):
        if n not in pats and not any(n in p for p in pats):
            pats.append(n)
    return pats or [esc(f) for f in (named(rest) or code)[:5]]

found = []
for b in re.split(r'(?m)^(?=#{1,3} )', report):
    h = re.match(r'### +(\S+) +[—–-]+ +(.+)', b)
    fp = re.search(r'\*\*Fingerprint:?\*\*:?[ \t]*(.+)', b)
    if not h or not fp or '<' in h.group(1):
        continue
    status = re.search(r'\*\*Status[^*]*\*\*:?[ \t]*(.+)', b)
    if status and re.match(r'\W*(not a bug|rejected|withdrawn|duplicate|false positive|invalid)', status.group(1), re.I):
        continue
    sev = re.search(r'\*\*Severity:?\*\*:?[ \t]*(\w+)', b)
    bug = h.group(1).strip('`*:')
    if not re.match(r'[A-Za-z][A-Za-z0-9]*-\d+(?!\d).', bug):
        bug = f'{task}:{bug}'      # "BUG-01" alone repeats in every task
    print_fp = cell(fp.group(1))
    parts = [x.strip() for x in print_fp.split('·')]
    found.append({'bug': bug, 'comp': cell(parts[0], 60), 'fp': print_fp, 'sev': sev.group(1).lower() if sev and len(sev.group(1)) > 2 else 'unknown',
                  'what': cell(h.group(2) + ' · ' + ' · '.join(parts[1:]), 320), 'paths': paths_for(h.group(2) + ' ' + fp.group(1), b)})

if not found:
    print('FOUND-BUGS: 0 new'); sys.exit(0)
os.makedirs(os.path.dirname(os.path.abspath(store)), exist_ok=True)
with open(store, 'a+', encoding='utf-8') as f:
    fcntl.flock(f, fcntl.LOCK_EX)      # parallel runs of one project share this file
    f.seek(0); text = f.read()
    have = rows(text)
    ids = {c[4].lower() for c, _ in have}
    causes = {norm(c[1] + ' ' + c[2].split(' · ', 1)[-1]) for c, _ in have}
    n = max([int(c[0]) for c, _ in have] or [0])
    if not text:
        f.write(HEAD)
    elif not text.endswith('\n'):
        f.write('\n')
    added = 0
    for x in found:
        cause = norm(x['comp'] + ' ' + x['what'].split(' · ', 1)[-1])
        if x['bug'].lower() in ids or cause in causes:
            continue
        ids.add(x['bug'].lower()); causes.add(cause); n += 1; added += 1
        f.write(f"| {n} | {x['comp']} | {x['what']} | {x['sev']} | {x['bug']} | {', '.join(x['paths'])} | {day} |\n")
print(f'FOUND-BUGS: {added} new' + (f' -> {store}' if added else ''))
PY
    ;;
  *)
    echo "unknown command: $cmd (use add|list|match|scan|harvest|match-surfaces)" >&2; exit 2;;
esac
