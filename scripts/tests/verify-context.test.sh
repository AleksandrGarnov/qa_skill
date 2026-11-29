#!/usr/bin/env bash
# Self-contained tests for verify-context.sh (system input-guideline gate: discussion / prior / research).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VC="$SCRIPT_DIR/verify-context.sh"
pass=0; fail=0
assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
rc() { "$VC" "$1" >/dev/null 2>&1; echo "$?"; }
tmp="$(mktemp -d)"

# Full, valid context -> CONTEXT-OK (0)
cat > "$tmp/full.md" <<'MD'
# Checklist manifest
## Context
> guidance line that should not count as content
### Discussion — GitHub PR + Jira
PR #3146: reviewer flagged Redis desync window. Jira QA-9735: dev says repair runs on worker.
### Prior tests
RE-TEST of QA-9735-2026-06-04.md@92e314ad8 — carried R1 findings: BUG-01 balance drift (open).
### Research (Exa)
Octane RollbackOpenTransactions leaks tx across requests -> item 3; Sanctum token visibility -> item 5.
### Adversarial
Landed: double-spend via concurrent /charge in the window -> item 7 (repro test attached). Not landed: negative amount rejected -> hardening item 8.
### Scope & impact (Jira ↔ diff)
scope: match | AC1 charge debits once -> item 1
impact: [FACT] balance read by /history | evidence: app/history.py:40 -> item 1
## Items
| ID | Must | Journey | What to run | Expected |
|----|------|---------|-------------|----------|
| 1 | yes | J1 | `curl /charge` | ok |
MD
assert_eq "full context -> exit 0" "0" "$(rc "$tmp/full.md")"

# Research as an explicit skip -> still OK
cat > "$tmp/skip.md" <<'MD'
# Checklist manifest
## Context
### Discussion
PR: no PR for this branch. Jira QA-1: no comments.
### Prior tests
FRESH — first test (prior-tests.sh = NONE)
### Research (Exa)
research skipped: no search tool on this install
### Adversarial
no attacks landed — ran boundary/concurrency/isolation probes, none broke the service
### Scope & impact (Jira ↔ diff)
scope: match | AC1 charge debits once -> item 1
impact: [FACT] balance read by /history | evidence: app/history.py:40 -> item 1
## Items
| ID | Must | Journey | What to run | Expected |
|----|------|---------|-------------|----------|
| 1 | — | J1 | `x` | ok |
MD
assert_eq "research skipped (explicit) -> exit 0" "0" "$(rc "$tmp/skip.md")"

# Missing Discussion block -> FAIL
cat > "$tmp/no_disc.md" <<'MD'
# Checklist manifest
## Context
### Prior tests
FRESH
### Research (Exa)
findings here
### Adversarial
no attacks landed
### Scope & impact (Jira ↔ diff)
scope: match | AC1 charge debits once -> item 1
impact: [FACT] balance read by /history | evidence: app/history.py:40 -> item 1
## Items
| ID | Must | Journey | What | Exp |
MD
assert_eq "missing discussion -> exit 1" "1" "$(rc "$tmp/no_disc.md")"

# Discussion block present but empty (only a placeholder) -> FAIL
cat > "$tmp/empty_disc.md" <<'MD'
# Checklist manifest
## Context
### Discussion
<fetched comments here>
### Prior tests
FRESH
### Research (Exa)
findings
### Adversarial
no attacks landed
### Scope & impact (Jira ↔ diff)
scope: match | AC1 charge debits once -> item 1
impact: [FACT] balance read by /history | evidence: app/history.py:40 -> item 1
## Items
| ID | Must | Journey | What | Exp |
MD
assert_eq "empty discussion (placeholder) -> exit 1" "1" "$(rc "$tmp/empty_disc.md")"

# Prior block without FRESH/RE-TEST -> FAIL
cat > "$tmp/bad_prior.md" <<'MD'
# Checklist manifest
## Context
### Discussion
PR comments fetched here.
### Prior tests
checked, looks fine
### Research (Exa)
findings
### Adversarial
no attacks landed
### Scope & impact (Jira ↔ diff)
scope: match | AC1 charge debits once -> item 1
impact: [FACT] balance read by /history | evidence: app/history.py:40 -> item 1
## Items
| ID | Must | Journey | What | Exp |
MD
assert_eq "prior without FRESH/RE-TEST -> exit 1" "1" "$(rc "$tmp/bad_prior.md")"

# Missing Research block -> FAIL
cat > "$tmp/no_research.md" <<'MD'
# Checklist manifest
## Context
### Discussion
PR comments here.
### Prior tests
FRESH
### Adversarial
no attacks landed
### Scope & impact (Jira ↔ diff)
scope: match | AC1 charge debits once -> item 1
impact: [FACT] balance read by /history | evidence: app/history.py:40 -> item 1
## Items
| ID | Must | Journey | What | Exp |
MD
assert_eq "missing research -> exit 1" "1" "$(rc "$tmp/no_research.md")"

# Missing Adversarial block -> FAIL
cat > "$tmp/no_adversarial.md" <<'MD'
# Checklist manifest
## Context
### Discussion
PR comments here.
### Prior tests
FRESH
### Research (Exa)
findings
### Scope & impact (Jira ↔ diff)
scope: match | AC1 charge debits once -> item 1
impact: [FACT] balance read by /history | evidence: app/history.py:40 -> item 1
## Items
| ID | Must | Journey | What | Exp |
MD
assert_eq "missing adversarial -> exit 1" "1" "$(rc "$tmp/no_adversarial.md")"

# Adversarial block present but empty (only a placeholder) -> FAIL
cat > "$tmp/empty_adversarial.md" <<'MD'
# Checklist manifest
## Context
### Discussion
PR comments here.
### Prior tests
FRESH
### Research (Exa)
findings
### Adversarial
<the break-it pass results here>
### Scope & impact (Jira ↔ diff)
scope: match | AC1 charge debits once -> item 1
impact: [FACT] balance read by /history | evidence: app/history.py:40 -> item 1
## Items
| ID | Must | Journey | What | Exp |
MD
assert_eq "empty adversarial (placeholder) -> exit 1" "1" "$(rc "$tmp/empty_adversarial.md")"

# No ## Context section at all -> FAIL
cat > "$tmp/none.md" <<'MD'
# Checklist manifest
## Items
| ID | Must | Journey | What | Exp |
| 1 | yes | J1 | x | ok |
MD
assert_eq "no Context section -> exit 1" "1" "$(rc "$tmp/none.md")"

# --- Scope & impact block (step 5.8): typed Jira<->diff lines + labelled impact lines ---
mk_scope() {  # $1 = file, $2 = body of the Scope & impact block
  { printf '# Checklist manifest\n## Context\n### Discussion\nPR #1: none.\n### Prior tests\nFRESH\n### Research (Exa)\nfinding -> item 1\n### Adversarial\nno attacks landed\n'
    printf '### Scope & impact (Jira ↔ diff)\n%s\n' "$2"
    printf '## Items\n| ID | Journey | What | Exp |\n| 1 | J1 | x | ok |\n'; } > "$1"
}
mk_scope "$tmp/sc_ok.md" $'scope: scope-reduction | AC3 refund cap not implemented -> item 4\nscope: undocumented | diff also changes fee rounding -> PO question\nimpact: [HYPOTHESIS] payout job reads the same column | evidence: jobs/payout.py:12 -> item 5\nimpact: [UNKNOWN] partner export may parse amount -> PO question'
assert_eq "typed scope + labelled impact -> exit 0" "0" "$(rc "$tmp/sc_ok.md")"
mk_scope "$tmp/sc_noticket.md" $'no ticket — scope check n/a\nimpact: no dependents (blast-radius.sh: 0 callers)'
assert_eq "no ticket + no dependents -> exit 0" "0" "$(rc "$tmp/sc_noticket.md")"
mk_scope "$tmp/sc_nolines.md" $'looked at it, all fine'
assert_eq "free text without scope/impact lines -> exit 1" "1" "$(rc "$tmp/sc_nolines.md")"
mk_scope "$tmp/sc_badtype.md" $'scope: partial | half done -> item 2\nimpact: no dependents'
assert_eq "unknown scope type -> exit 1" "1" "$(rc "$tmp/sc_badtype.md")"
mk_scope "$tmp/sc_nodisp.md" $'scope: scope-reduction | AC3 not implemented\nimpact: no dependents'
assert_eq "non-match scope line without disposition -> exit 1" "1" "$(rc "$tmp/sc_nodisp.md")"
mk_scope "$tmp/sc_badlabel.md" $'scope: match | AC1\nimpact: [PROBABLY] job reads it | evidence: a.py:1 -> item 1'
assert_eq "unknown impact label -> exit 1" "1" "$(rc "$tmp/sc_badlabel.md")"
mk_scope "$tmp/sc_noevid.md" $'scope: match | AC1\nimpact: [HYPOTHESIS] job reads it -> item 1'
assert_eq "HYPOTHESIS without evidence -> exit 1" "1" "$(rc "$tmp/sc_noevid.md")"
mk_scope "$tmp/sc_unk_nodisp.md" $'scope: match | AC1\nimpact: [UNKNOWN] export may parse amount'
assert_eq "UNKNOWN without disposition -> exit 1" "1" "$(rc "$tmp/sc_unk_nodisp.md")"
mk_scope "$tmp/sc_noimpact.md" $'scope: match | AC1 -> item 1'
assert_eq "scope lines but no impact line -> exit 1" "1" "$(rc "$tmp/sc_noimpact.md")"
mk_scope "$tmp/sc_bullets.md" $'- scope: Interpretation-Gap | "instant" read as <1s -> PO question\n- impact: [FACT] /history reads balance | evidence: app/h.py:4 → item 1'
assert_eq "bulleted, mixed case, unicode arrow -> exit 0" "0" "$(rc "$tmp/sc_bullets.md")"
{ printf '# Checklist manifest\n## Context\n### Discussion\nPR #1\n### Prior tests\nFRESH\n### Research (Exa)\nf\n### Adversarial\nno attacks landed\n## Items\n'; } > "$tmp/sc_missing.md"
assert_eq "missing Scope & impact block -> exit 1" "1" "$(rc "$tmp/sc_missing.md")"

# Missing file -> exit 1
assert_eq "missing file -> exit 1" "1" "$(rc "$tmp/nope.md")"

rm -rf "$tmp"
echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
