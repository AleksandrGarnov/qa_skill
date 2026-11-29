#!/usr/bin/env bash
# Run-journal gate — the run's memory between sessions is usable and the stand is accounted for.
# Structural, not semantic. A QA run spans sessions (waiting on a provider, a dev fix, a re-test round);
# the only thing that survives a fresh session is what was written down. This gate fails closed if:
#   - `## Resume here` is missing / only a placeholder (a fresh session can't tell where to continue);
#   - `## Left on stand` is missing / empty, or any row's Status isn't `reverted` / `removed` /
#     `kept: <reason>` (data/flags created on staging and never cleaned up become the next run's
#     false positive). An explicit `none …` line is the empty form.
# The append-only log section is not gated — it's evidence, not a contract.
#
# Usage: verify-journal.sh <journal.md>
# Output: JOURNAL-OK (exit 0) or a list of violations (exit 1).
set -uo pipefail

j="${1:?usage: verify-journal.sh <journal.md>}"
[ -f "$j" ] || { echo "JOURNAL-MISSING: $j"; exit 1; }

msgs="$(awk '
  function trim(s){ gsub(/^[[:space:]]+|[[:space:]]+$/,"",s); return s }
  /^## / {
    h=tolower($0); sec=""
    if (h ~ /resume/) { sec="resume"; seen_resume=1 }
    else if (h ~ /left on stand/) { sec="stand"; seen_stand=1; hdr=0; sc=0 }
    next
  }
  sec=="resume" {
    l=trim($0); if (l=="" || substr(l,1,1)==">" || l ~ /^<.*>$/) next
    resume_ok=1
  }
  sec=="stand" {
    l=trim($0); if (l=="" || substr(l,1,1)==">" || l ~ /^<.*>$/) next
    if (l !~ /^\|/) { if (tolower(l) ~ /^none/) stand_ok=1; next }
    body=l; sub(/^\|/,"",body); sub(/\|[[:space:]]*$/,"",body)
    n=split(body, f, "|")
    c1=f[1]; gsub(/[[:space:]]/,"",c1)
    if (c1 ~ /^:?-+:?$/) next
    if (!hdr) { hdr=1; for (i=1;i<=n;i++) if (tolower(f[i]) ~ /status/) sc=i; if (!sc) sc=n; next }
    stand_ok=1
    st=tolower(trim(f[sc])); what=trim(f[1])
    if (st ~ /^(reverted|removed)/) next
    if (st ~ /^kept/) { r=st; sub(/^kept[[:space:]]*:?/,"",r); if (trim(r)!="") next
      print "stand row \"" what "\" is kept with no reason (kept: <why it is safe / needed>)"; next }
    print "stand row \"" what "\" has status \"" st "\" — revert/remove it, or record kept: <reason>"
  }
  END {
    if (!seen_resume) print "no ## Resume here section — a fresh session cannot tell where to continue"
    else if (!resume_ok) print "## Resume here is empty — write round, last completed step and the next step"
    if (!seen_stand) print "no ## Left on stand section — list what the run created on staging (or none)"
    else if (!stand_ok) print "## Left on stand is empty — list created data/flags with a status, or state none"
  }
' "$j")"

if [ -z "$msgs" ]; then
  echo "JOURNAL-OK: resume point recorded; everything left on the stand is reverted or kept with a reason"
  exit 0
fi
while IFS= read -r m; do echo "FAIL: $m"; done <<< "$msgs"
echo "---"
echo "$(printf '%s\n' "$msgs" | grep -c .) journal violation(s) — the run can't be resumed or the stand isn't accounted for"
exit 1
