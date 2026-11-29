#!/usr/bin/env bash
# Context gate — enforces the system's non-skippable INPUT guidelines before a manifest is trusted.
# Structural (presence + substance of fetched artifacts), not semantic. The skill populates the
# manifest's `## Context` section by running TOOLS (gh pr view --comments, Jira fetch, prior-tests.sh,
# qa-research/Exa) — this gate fails closed if any required block is missing or empty, so the
# front-loaded steps the agent keeps skipping cannot be skipped.
#
# Required `## Context` sub-blocks (### headings, matched by keyword):
#   - Discussion  (GitHub PR + Jira comments)  -> guideline 1   (fetched content, or "no PR"/"no ticket")
#   - Prior tests                              -> guideline 4   (must state FRESH or RE-TEST)
#   - Research (Exa)                           -> guideline 2   (findings, or "research skipped: <reason>")
#   - Adversarial (break-it pass, step 4.5)                     (attacks dispositioned, or "no attacks landed")
#   - Scope & impact (step 5.8)   typed Jira↔diff `scope:` lines + labelled `impact:` lines (FACT/HYPOTHESIS/UNKNOWN)
# (Guideline 2's "user-flow first" journey-rooting is enforced by verify-coverage.sh;
#  guideline 3 "never skip an item" by verify-coverage.)
#
# Usage: verify-context.sh <manifest.md>
# Output: CONTEXT-OK (exit 0) or a list of missing/empty blocks (exit 1).
set -uo pipefail

man="${1:?usage: verify-context.sh <manifest.md>}"
[ -f "$man" ] || { echo "MANIFEST-MISSING: $man"; exit 1; }

viol=0
fail() { echo "FAIL: $*"; viol=$((viol+1)); }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# Emit, per ### block inside ## Context:  <lc-heading> \t <has-substance 0/1> \t <body text>
awk '
  /^## Context/ {inctx=1; next}
  inctx && /^## / {inctx=0}
  inctx && /^### / {
    if (hdr!="") emit()
    hdr=tolower($0); sub(/^###[[:space:]]*/,"",hdr); body=""; has=0; next
  }
  inctx && hdr!="" {
    line=$0; gsub(/^[[:space:]]+|[[:space:]]+$/,"",line)
    if (line=="") next
    if (substr(line,1,1)==">") next            # template guidance lines dont count as content
    if (line ~ /^<.*>$/) next                  # an unfilled <placeholder> doesnt count
    has=1; body=body" "line
  }
  END { if (hdr!="") emit() }
  function emit() { gsub(/\t/," ",body); print hdr "\t" has "\t" body }
' "$man" > "$tmp/blocks"

[ -s "$tmp/blocks" ] || fail "no '## Context' section with filled blocks — gather PR+Jira comments, prior-tests, and Exa research before approving the manifest"

# helper: find first block whose heading matches a keyword; echoes "<has>\t<body>"
block() { awk -F'\t' -v k="$1" 'tolower($1) ~ k {print $2"\t"$3; exit}' "$tmp/blocks"; }

# Guideline 1 — Discussion (GitHub PR + Jira comments)
d="$(block 'discussion|comment')"
if [ -z "$d" ]; then fail "guideline 1: no Discussion block (GitHub PR + Jira comments not fetched)"
elif [ "${d%%$'\t'*}" != "1" ]; then fail "guideline 1: Discussion block is empty — fetch the PR/Jira comments (or state 'no PR'/'no ticket')"; fi

# Guideline 4 — Prior tests (FRESH / RE-TEST)
p="$(block 'prior')"
if [ -z "$p" ]; then fail "guideline 4: no Prior tests block — run prior-tests.sh and record FRESH or RE-TEST"
else
  phas="${p%%$'\t'*}"; pbody="${p#*$'\t'}"
  if [ "$phas" != "1" ]; then fail "guideline 4: Prior tests block is empty"
  elif ! printf '%s' "$pbody" | grep -qiE 'FRESH|RE-TEST'; then fail "guideline 4: Prior tests block must state FRESH or RE-TEST (run prior-tests.sh; a re-test builds on the old docs)"; fi
fi

# Guideline 2 — Research (Exa) present (findings, or an explicit skip)
r="$(block 'research')"
if [ -z "$r" ]; then fail "guideline 2: no Research block — always run Exa for the checklist (or state 'research skipped: <reason>')"
elif [ "${r%%$'\t'*}" != "1" ]; then fail "guideline 2: Research block is empty — run Exa (or state 'research skipped: <reason>')"; fi

# Step 4.5 — Adversarial break-it pass present (attacks dispositioned, or an explicit "no attacks landed")
a="$(block 'adversarial')"
if [ -z "$a" ]; then fail "step 4.5: no Adversarial block — run the break-it subagent and disposition its attacks (or state 'no attacks landed')"
elif [ "${a%%$'\t'*}" != "1" ]; then fail "step 4.5: Adversarial block is empty — run the break-it subagent (or state 'no attacks landed' after a real pass)"; fi

# Step 5.8 — Scope & impact: typed Jira<->diff lines and labelled impact (dependency) lines.
# Structural only: the type/label is from a closed set, a non-match / an impact line says where it went
# (an item or a PO question), a FACT/HYPOTHESIS names its evidence. Whether the label is RIGHT is 6.5's job.
awk '
  /^## Context/ {inctx=1; next}
  inctx && /^## / {inctx=0}
  inctx && /^### / {insc=(tolower($0) ~ /scope/); next}
  inctx && insc {
    line=$0; gsub(/^[[:space:]]+|[[:space:]]+$/,"",line)
    if (line=="" || substr(line,1,1)==">" || line ~ /^<.*>$/) next
    sub(/^[-*][[:space:]]*/,"",line); print line
  }
' "$man" > "$tmp/scope"
if ! awk '/^## Context/{c=1;next} c&&/^## /{c=0} c&&/^### /&&tolower($0)~/scope/{f=1} END{exit !f}' "$man"; then
  fail "step 5.8: no Scope & impact block — type each Jira↔diff difference (scope: <type> | … -> item/PO question) and label each dependent (impact: [FACT|HYPOTHESIS|UNKNOWN] …)"
elif [ ! -s "$tmp/scope" ]; then
  fail "step 5.8: Scope & impact block is empty"
else
  scope_msgs="$(awk '
    function lc(s){ return tolower(s) }
    function disp(s){ return (index(s,"->") || index(s,"→")) }
    {
      l=lc($0)
      if (l ~ /^scope:/) {
        ns++; t=l; sub(/^scope:[[:space:]]*/,"",t); sub(/[[:space:]|].*$/,"",t)
        if (t !~ /^(match|scope-expansion|scope-reduction|interpretation-gap|undocumented)$/)
          print "scope line has unknown type \"" t "\" (match/scope-expansion/scope-reduction/interpretation-gap/undocumented): " $0
        else if (t != "match" && !disp($0))
          print "scope line \"" t "\" has no disposition (-> item #N or -> PO question): " $0
      } else if (l ~ /^impact:/) {
        if (l ~ /no dependents/) { ni++; next }
        ni++; lab=toupper($0); sub(/^[^:]*:[[:space:]]*/,"",lab)
        if (lab !~ /^\[(FACT|HYPOTHESIS|UNKNOWN)\]/)
          print "impact line needs a [FACT]/[HYPOTHESIS]/[UNKNOWN] label: " $0
        else if (lab ~ /^\[(FACT|HYPOTHESIS)\]/ && l !~ /evidence:/)
          print "impact line labelled FACT/HYPOTHESIS names no evidence (evidence: file:line): " $0
        else if (!disp($0))
          print "impact line has no disposition (-> item #N or -> PO question): " $0
      } else if (l ~ /no ticket/) noticket=1
    }
    END {
      if (!ns && !noticket) print "no scope: lines — type the Jira↔diff comparison (or state no ticket)"
      if (!ni) print "no impact: lines — label each dependent from blast-radius (or state impact: no dependents)"
    }
  ' "$tmp/scope")"
  if [ -n "$scope_msgs" ]; then
    while IFS= read -r m; do fail "step 5.8: $m"; done <<< "$scope_msgs"
  fi
fi

if [ "$viol" -eq 0 ]; then
  echo "CONTEXT-OK: discussion + prior-tests + research + adversarial + scope & impact gathered before approval"
  exit 0
fi
echo "---"
echo "$viol context guideline(s) not satisfied — the manifest cannot be approved until the inputs are gathered"
exit 1
