# Test Report — <feature / branch>

**Branch:** <branch>
**Date:** <date>
**Environment:** <stage-url>
**Base branch:** <main/develop>
**Build / commit:** <build / commit-hash> — unchanged from first to last item / changed at <UTC time>, items re-run: <ids> (`verify-stand.sh`)
**Sidecars:** `report.json` mirrors this file for automation; keep the same checklist item IDs, AC IDs, and round labels in both.

> **Right-size:** fill every section that applies to this change; a ceremony section with nothing to report on a small run (Deferred / Variances, Test data & environment, Best practices, Sign-off) is marked `N/A` or omitted. **Never skipped:** Verdict, the Coverage ledger, Checklist results, and the pre-verdict evidence self-audit.

**Prior-test basis (REQUIRED — fill before any verdict):** <one of:>
- `FRESH` — first test of this task (`prior-tests.sh` = NONE, no prior findings in the Jira discussion / PR comments), **or**
- `RE-TEST` of <prior doc path / Jira QA comment> on commit <prior-commit> → delta `<prior-commit>..<HEAD>` re-verified; carried-over findings: <R1…> with current status.

> This line is a **gate**: a clean ✅ GO is **forbidden while it is empty**. You cannot fill it honestly without having run the step-1 prior-test gate (`prior-tests.sh` + Jira discussion + PR comments) — so it fails closed even if step 1 was rushed. "Didn't check" is not a valid value.

## Verdict
> Answer first (Minto: conclusion on top, justification below).

**Verdict:** ✅ GO / ⚠️ GO WITH DEFERRALS / ⛔ NO-GO
**Coverage ledger (lead with this — honesty before conclusion):** approved <N> · executed <X> · blocked <Y> · not-run <Z> · N/A <W>  → executed coverage <X/N>
**Summary:** <1-2 lines: which exit criterion decided the outcome>

> **Don't present a "clean / objectively confirmed" report while approved checks are unrun.** The coverage ledger leads the verdict; unrun work is not a footnote. A clean **✅ GO is forbidden while `not-run > 0`** or any critical item is `blocked`. An unrun **check** is not deferrable: you **execute it**, or it's `blocked` only after a documented real attempt — and a `blocked`/unrun **critical-path or AC** item is a ⛔ NO-GO, never downgraded to ⚠️ GO by writing a reason. Deferral (⚠️ GO WITH DEFERRALS) is for a **minor defect** with a mitigation and a ticket, never a way to skip running a check. `verify-report.sh` fails a clean ✅ GO that still has `not executed` rows.

Verdict selection rules:
- **✅ GO** — all exit criteria met (mandatory core + project additions), no open blocker/major defects **of this PR** (old bugs are listed with their ticket and don't stop a GO), **the Prior-test basis line above is filled** (FRESH or RE-TEST — never blank/"didn't check"), **and the pre-verdict evidence self-audit is clear** (every AC/critical-path pass backed by a quoted raw observation). Not attainable if the run is `exploratory — requirements unverified`.
- **⚠️ GO WITH DEFERRALS** — only for an open minor defect in what this PR adds, or a non-critical `blocked` item; never for a regression or a major defect of the PR (both are a NO-GO, fixed in this task); a bug that exists without the PR, a release step or a corrected expectation never lowers the verdict. Every deferral has a **mitigation**, plus a **ticket** (defect; owner and date optional, their absence is never a NO-GO) or an **owner + fix date or condition** (`blocked` item). Missing one of these → it's a NO-GO, not a "GO with deferrals".
- **⚠️ GO (exploratory)** — the cap when AC were missing and couldn't be supplied (step-1 gate): the change behaved acceptably against code/risk-derived checks, but with **no verified requirement basis**. Never report a clean ✅ GO in this case.
- **⛔ NO-GO** — any single trigger in the canonical *NO-GO triggers* list below fires (open blocker or major of this PR, critical-path coverage <100%, a `blocked` critical item, red regression, unresolved security risk, …). Don't maintain a second copy here — that list is the source of truth.

## Exit criteria (fixed at approval, BEFORE the run)
> "A verdict is not a vibe": criteria are the ones approved together with the checklist (step 7-8), not invented here; the verdict is a fact measured against them.

> **Type:** `core` = mandatory, locked (cannot be weakened/removed by QA or user); `proj` = project-specific addition on top.

| # | Exit criterion | Threshold | Type | Status |
|---|----------------|-----------|------|--------|
| 1 | Open blocker / major of this PR | 0 | core | ☐ |
| 2 | Smoke suite | all pass | core | ☐ |
| 3 | Critical-path coverage | 100% | core | ☐ |
| 4 | Every explicit AC covered & passing (failures caused only by old bugs or deferred minor defects aside) | yes (N/A if exploratory) | core | ☐ |
| 5 | This PR's security findings closed or mitigated | yes | core | ☐ |
| 6 | Regressions of any severity (worked without the PR, broken or worse with it) | 0 | core | ☐ |
| 7 | <additional project criterion> | <threshold> | proj | ☐ |

**NO-GO triggers (any single one is enough):** **Prior-test basis line empty / "didn't check"** • **money/state change with no adversarial failure-mode items (only confirmed the happy path)** • **an enumerated flow covered only by assumption/reasoning (not executed, not proven to share the same code path)** • open blocker or major of this PR • **any behaviour the PR broke or made worse, whatever the severity** • critical-path coverage <100% • uncovered explicit AC • open AC/code coverage gap on the critical path • `blocked` critical-path check • **any AC/critical-path pass without a quoted raw observation (evidence self-audit not clear)** • red regression • unresolved security risk this PR brings.

> "Of this PR" = `origin` `pr` or `regression`. What the ticket asks to fix and still doesn't work is `pr`, however old the bug is.

## Checklist results
> `Round` = which re-test round this result is from (R1 = first pass). A re-test runs the whole previous checklist again, so its rows carry the new round.

> Every row needs a full **execution record**: `How run` (verbatim command/steps), `Result`, `Evidence`, `Actual` (raw output). No cell left blank or as a `<placeholder>` — `scripts/verify-report.sh` fails the report otherwise. The adjacent `report.json` sidecar must carry the same row as structured data (`itemId`, `result`, `evidenceType`, `round`, `rawQuote` / artifact ref).
> The `#` column **reuses the item ID from the approved manifest** verbatim. `scripts/verify-coverage.sh <manifest> <this report>` set-diffs the two: a manifest item ID with no row here is a **skipped item** and fails the verdict. Every approved item must appear — run it, or record it `blocked` (never silently absent).

| # | Item | How run (verbatim command / UI steps / API call) | Result | Evidence | Round | Actual (raw output observed — quote, don't paraphrase) |
|---|------|---------------------------------------------------|--------|----------|-------|-------------------------------------------------------|
| 1 | <item> | <the exact command / UI steps / API call you ran, verbatim> | pass / fail / blocked (unreachable / spec-question / not-run) / flaky / N/A (reason) / not executed | observed-data / api-response / log / code-read / unit:mocked / unit:integration / mock-ui | R1 | <actual request/response/log/observed value> |

> `report.json` mirrors every row above as structured data keyed by the same item ID: `itemId`, `result`, `evidenceType`, `round`, and either `rawQuote` or `artifactRefs[]` — plus `httpStatus` on an `api-response` row, `blockedReason` on a `blocked` row, `controlQuote` / `controlArtifactRef` on a passing `absence` item, and `setupReadBack` / `setupReadBackRef` on a passing `setup` item. Runtime AC and critical-path corroboration are checked against that sidecar by `verify-evidence.sh`.

> `N/A` = genuinely doesn't apply (reason recorded at checklist time). An applicable check you couldn't run is **`blocked`** (a coverage gap), never `not executed`. `How run` must be the *actual* method you used — empty = the item wasn't done; a method that doesn't match the item = a proxy (not covered).
> **Evidence** = how you know. A `pass` on `code-read` or `unit:mocked` alone, for a runtime-behaviour item, is not a pass — it's a gap. "Can't write" ≠ "can't read": cite a constraint only after a read-only attempt.

**Summary:** executed <N>/<N> | pass <X> | fail <Y> | blocked <Z> | flaky <F> | not executed <W>
**Pass rate:** <X/executed = %>  •  **Coverage:** <requirement/AC items checked = %>
> Pass rate without coverage is a vanity metric. Always report both side by side.
> **A green checklist must mean GO.** If a blocker exists, the checklist is **not** green — record that blocker as a **checklist item with `fail`** (so the table itself is red), never as a footnote under a high pass-rate. "19/19 pass + a note about the money-loss blocker" is a checklist that lies: a single `fail`/blocker on the critical path makes the whole result a NO-GO, and the headline is the **verdict**, not the pass count. A scenario that only fails under concurrency/timing is a first-class `fail` item, not a "branch-green with a caveat".

## Traceability matrix (AC ↔ tests ↔ defects)
> Forward (AC → tests) finds coverage gaps; backward (test → AC) finds unfounded tests. Both directions are the audit artifact for this merge.

| AC id | Acceptance criterion | Covering checklist items | Evidence | Status (pass/fail/blocked/GAP) | Linked defects |
|-------|----------------------|--------------------------|----------|--------------------------------|----------------|
| AC1 | <criterion> | #1, #4 | observed-data | pass | — |

> In `report.json`, persist this matrix as structured rows keyed by the same AC ids and checklist item IDs used here.

> **Evidence-gate:** a runtime-behaviour AC needs ≥1 `observed-data`/`api-response`/`log`. On `code-read`, `unit:mocked` or `mock-ui` alone → status **GAP**, not pass. An AC covered only by mocked tests needs ≥1 real-data observation of the *same* behaviour (mock↔reality verified at least once).

> **Changed-code ↔ tests coverage is NOT re-tabulated here** — it's the manifest's gated `## Changed-surface coverage` map (every changed surface → ≥1 item or a reasoned N/A, enforced by `verify-gap.sh`). This report only records the *result* side below (the orphan check) and the flow-execution proof; don't maintain a second symbol→item table that drifts from the manifest.

## Flows / entry points (execution proof — did you RUN each operation, or only assume it?)
> The user-facing view of the manifest's changed-surface map: each operation that reaches the change is `executed` (you ran it live) or `equivalent` (proven to share the *exact* code path of an executed one, with evidence) — never `assumed`. An `assumed`/unswept flow is a coverage gap (NO-GO). This table adds the *executed-vs-assumed* signal that the plan-side surface map doesn't carry.

| Flow / operation | Covered by | Status |
|------------------|-----------|--------|
| <operation A — e.g. a credit> | item #3 (ran) | executed |
| <operation B — e.g. a debit> | item #4 (ran) | executed |
| <operation C> | <item # / "same code path as B — proof: …"> | executed / equivalent / **assumed (GAP)** |
| <list every operation in THIS project that reaches the changed code> | <…> | <…> |

**Orphan check (both axes, both directions):**
- **AC without tests (coverage gaps):** <AC ids, or "none">
- **Tests without an AC (unfounded/guessed):** <item #s, or "none">
- **Changed code without a covering test (code coverage gaps):** <symbols, or "none">
- **Tests referencing unchanged code (drift):** <item #s, or "none">
- **AC source:** <jira-context: KEY | manual paste | AC missing → run flagged `exploratory` — see verdict cap>

## Pre-verdict evidence self-audit (gate — fill BEFORE the verdict)
> For every AC marked pass and every critical-path item, quote the raw output that proves it. Nothing to quote → it's not a pass, downgrade to GAP. **A clean ✅ GO is forbidden while any row below is empty.** (Scope: AC + critical-path only, so it stays practical.)

| AC / critical item | Status | Evidence type | Raw output quoted (paste the actual line) |
|--------------------|--------|---------------|-------------------------------------------|
| AC1 | pass | observed-data | `<paste request/response/log/observed value>` |
| AC2 | GAP | unit:mocked | — *(no real-data observation → not a pass)* |

**Audit result:** <all AC/critical-path passes have a raw quote → gate clear | N rows empty → those become GAP, clean GO blocked>

## Independent re-execution (critical path — step 8.5)
> A blind second context re-ran the critical-path items from the frozen manifest and reported raw output, with no sight of the primary run. A critical `pass` that the re-run can't reproduce, or whose output disagrees, is a **GAP** that blocks a clean GO — investigate the discrepancy, don't average it away. (Strong corroboration, not a hard guarantee; a green acceptance test for the flow supersedes this row.)

| Item ID | Primary actual (quoted) | Independent re-run actual (quoted) | How | Agree? | Note |
|---------|-------------------------|------------------------------------|-----|--------|------|
| 1 | `<primary raw output>` | `<independent raw output>` | blind / other | yes / **NO → GAP** | <how=other: what was compared; covered by acceptance test? / discrepancy to chase> |

> In `report.json`, persist the same row under the item ID with `status=agree|GAP`, `how=blind|other` and `artifactRefs[]` (`other` = not a blind repeat: needs a `note` and an artifact the item's own pass doesn't cite); if a real acceptance test supersedes the second run, mark `acceptanceTestEquivalent=true` on that item result.

**Corroboration result:** <N blind, M another way (items …) → clear | N disagree/unreproduced → GAP, clean GO blocked>

## Found bugs
> One bug — one block. Severity (impact) and Priority (urgency) are two DIFFERENT fields.
> **One root cause — one block.** When several failing items trace to the same cause, file the cause once and list the items/symptoms it explains under *Actual*; don't file five blocks the dev will fix with one change (and don't merge two genuinely different causes to look tidy).

**Prior findings (RE-TEST only — lead with this table, before any new bug):** every finding from the prior doc / Jira QA comment, matched **by Fingerprint** and re-verified live on this build. A new failure whose Fingerprint matches a prior row **updates that row** — it is not filed again as a new bug.

| Prior bug | Fingerprint | Severity | Status before | Status now (live, this build) | Evidence |
|-----------|-------------|----------|---------------|-------------------------------|----------|
| <PAY-XXX-BUG-NN> | <component · symbol · root cause> | major | open / fixed | fixed / still open / **regressed** | <raw output> |

> **`regressed`** = it was fixed (verified in a prior round or a prior doc) and fails again — a broken fix. Order it **above** open bugs of the same severity and call it out in the verdict summary; it is a red regression (a NO-GO trigger). "Fixed but not re-verified live" is `still open`, never `fixed`. `FRESH` runs write `none — FRESH` here.

> **Severity / Priority rubric (so they aren't a gut call — ISTQB: severity = technical impact, set by QA; priority = business urgency, set by PO).** They are independent: a crash in a dead legacy feature can be high-severity/low-priority; a homepage typo can be low-severity/high-priority.
>
> | Severity | Meaning | Priority | Meaning |
> |----------|---------|----------|---------|
> | blocker | crash / data loss / core feature down, no workaround | high | fix now (before release / hotfix) |
> | major | major feature broken or awkward workaround, many users | medium | fix this cycle |
> | minor | cosmetic / incorrect-but-recoverable, easy workaround | low | backlog |

### <PAY-XXX-BUG-NN> — [<Feature>] <what breaks> <where>
- **Severity:** blocker / major / minor
- **Priority:** high / medium / low
- **Fingerprint:** `<component · symbol/endpoint · root-cause one-liner>` — **no line numbers**, so it survives code drift; it's how the next run matches this bug (`verify-report.sh` requires it)
- **Status across runs:** new / still open / **regressed** (fixed before, failing again)
- **Origin:** `pr` / `regression` (worked, or worked better, without this PR — NO-GO) / `pre-existing` — <how it was seen without the PR>
- **Found in round:** R<N>   •   **Fix verified in round:** R<N> / open
- **Build verified against:** <commit/build of the round where the fix was re-tested>
- **Impact:** <who is affected; is there a workaround>
- **Environment:** environment/URL <...>, build/commit <...>, browser+version <...>, device <...>, account <...>, feature flags <...>
- **Repro provenance:** one of — `executed` (the steps below were run **as written** this run and showed the wrong result) · `derived` (the bug was observed, but these steps were reconstructed afterwards and not re-run as written — the dev should treat them as unverified) · `script only — not reproducible by hand: <reason>` (e.g. a race that needs a parallel burst; the steps are the script). Required by `verify-report.sh`; never label derived steps `executed`.
- **Repro steps** (EXACT and copy-pasteable, from a clean start — **mandatory for every bug**):
  > Not a mechanism summary — the literal steps a developer can paste and re-run to see the bug: the exact commands (the `psql`/`repl`/`curl`/API call **with real inputs**), the precise UI clicks, and the starting state to set up. "Mechanism + observed states" is not repro; if a dev can't reproduce it from these lines alone, they're not done. A bug without exact repro steps is an **incomplete report** (`verify-report.sh` fails it).
  1. <set up the starting state — exact command/data>
  2. <the exact action that triggers it — verbatim command / request / clicks>
  3. <where to observe the wrong result — exact query/endpoint to read>
- **Expected:** <observable expected behavior>
- **Actual:** <observable actual behavior, no root-cause interpretation>
- **Evidence:** screenshot / video / console+network logs / the raw output of the steps above <links>

## Deferred / Variances
> What was not tested / deviations from the plan and why.

| What | Reason | Impact on verdict |
|------|--------|-------------------|
| <area / case> | <why skipped / blocked> | <none / risk / mitigation> |

> **`report.json` fields the verdict gate reads** (`verify-verdict.sh`; an empty list may be left out):
> ```json
> {"verdict": "GO with deferrals",
>  "bugs": [{"id": "BUG-01", "status": "new", "severity": "minor", "origin": "pr"},
>           {"id": "BUG-02", "status": "new", "severity": "major", "origin": "pre-existing", "itemIds": ["36"], "ticket": "<key, once filed>", "originProof": "<seen on the base build: artifact id>"}],
>  "deferrals": [{"bugId": "BUG-01", "mitigation": "…", "ticket": "<key, or: to file: title>"},
>                {"itemId": "21", "mitigation": "…", "owner": "…", "fixDate": "YYYY-MM-DD or a condition"}],
>  "releaseSteps": [{"step": "…", "owner": "…", "when": "…"}],
>  "expectedCorrections": [{"itemId": "14", "was": "302", "now": "200", "basis": "base-build", "source": "…", "artifactRefs": ["…"]}],
>  "unknownErrors": [{"error": "GET /search → 500", "tried": "<how a build without the PR was looked for>"}]}
> ```
> `status` starting with fixed / closed / withdrawn / rejected = not open. `itemIds` — the failed items the bug explains; under a GO every failed item needs one.

## Expected corrections
> The checklist's expected was wrong, and that was proven outside the PR (phase 2). `none` when nothing was corrected. Mirrors `expectedCorrections` in `report.json`.

| Item | Expected was | Correct expected | Basis (base-build / ticket / user) | Source |
|------|--------------|------------------|------------------------------------|--------|

## Errors of unknown origin
> Seen during the run, and no build without the PR was within reach to compare. `none` when there are none; the final message names each. A bug confirmed to exist without the PR goes to *Found bugs*, not here. Mirrors `unknownErrors`.

| Error | What was tried |
|-------|----------------|

## Release steps
> What to do at or after the rollout. Doesn't affect the verdict. Mirrors `releaseSteps`.

| Step | Owner | When |
|------|-------|------|

## Open questions for PO / discrepancies
> Where the implementation and the ticket disagree, or an AC is missing/ambiguous. Each item is a decision the QA cannot make alone — route it to the Product Owner before the verdict is final.

| # | Question / discrepancy | Jira says | Code does | Needs decision from |
|---|------------------------|-----------|-----------|---------------------|
| 1 | <what is unclear or conflicting> | <AC / description> | <actual behaviour in diff> | PO / Tech lead |

> "none" if the implementation matches the ticket and all AC are explicit.

## Code-review findings
- <file: issue, severity, status>

## Security-review findings
- <vulnerability/risk, severity, status>

## Test data & environment
- **Environment / URL:** <...>
- **Accounts:** <logins / roles>
- **Test cards / payment data:** <...>
- **Feature flags:** <flag = state>
- **Browsers / devices:** <...>
- **Other:** <configs, integrations, test data>

## Best practices (research) — what was applied
- <recommendation + what it applies to + link>  <!-- or "research skipped: <reason>" if tools were unavailable -->

## Recommendation
<What to finish before merge, what to split into a separate ticket, what is OK.>

## Sign-off
| Role | Name | Verdict confirmed | Date |
|------|------|-------------------|------|
| QA | <...> | ✅ / ⚠️ / ⛔ | <date> |
| <Tech lead / PO> | <...> | ✅ / ⚠️ / ⛔ | <date> |
