# Checklist — <feature / branch>
> **The single checklist for the run** — the frozen, approved contract (locked at step 7). Everything the QA cycle produces lives here: context, journeys, items, technique + surface coverage, and the entry/exit criteria. The report (step 9) is cross-checked against it by `scripts/verify-coverage.sh`, which fails closed if **any item ID here has no result row** or **any item doesn't trace to a journey**. Built from **user journeys, not code concerns** — define the journeys first, then hang every item off one. For how to right-size the run, which coverage lenses to sweep, the risk rubric, and result buckets, see [checklist-coverage.md](checklist-coverage.md).

**Branch:** <branch>   **Base:** <base-branch>   **Build / commit:** <commit>   **Environment:** <stage-url>   **Approved:** <date>
**What changed (1–2 lines):** <summary>
**Acceptance criteria (from jira-context):** <AC1, AC2, … one line each — or "AC missing/inferred — flagged">
**Sidecars:** `manifest.json` mirrors this file for automation; keep the same journey IDs (`J#`) and item IDs here and there, and mirror each item's `technique` field alongside its `acRefs`. An item whose expected is an **absence** ("X no longer happens", "no second charge", "no error") carries `"absence": true` — its pass then needs a control probe (see test-iteration step 8). An item whose precondition the run **creates** (a user, a bonus, a flag, an order) carries `"setup": true` — its pass then needs the created object read back.

## Context (system guidelines — gathered BEFORE approval; gate: `verify-context.sh`)
> Fill each block by running the **tool**, not from memory — the gate fails closed on an empty/placeholder block, and so does the merge-gate hook. This makes the front-loaded steps non-skippable.

### Discussion — GitHub PR + Jira comments  *(guideline 1)*
<paste the fetched `gh pr view <PR> --comments` output + the Jira ticket discussion — or `no PR` / `no ticket`>

### Prior tests  *(guideline 4)*
<`prior-tests.sh` result — one of: `FRESH — first test (NONE)` · `RE-TEST of <prior doc>@<commit> — carried findings: <R1…>`. On RE-TEST the items below are built on the old runs.>

### Research (Exa)  *(guideline 2)*
<the Exa findings turned into checks, each dispositioned — or `research skipped: <reason>` only if no search tool exists>

### Adversarial (break-it pass — step 4.5)
<the adversarial subagent's landed + not-landed attacks, each dispositioned into an item below: a landed break → a FAIL-candidate item with its reproducing test; a not-landed attack → a hardening/regression check. State `no attacks landed` only after a real pass ran — never leave this empty to skip the pass.>

### Scope & impact (Jira ↔ diff — step 5.8)
<one `scope:` line per difference between what the ticket says and what the diff does, typed — and one `impact:` line per dependent outside the diff (from `blast-radius.sh`), labelled:>
<scope: match | AC1 charge debits once>
<scope: scope-reduction | AC3 refund cap not in the diff -> item 4>  (AC not implemented)
<scope: scope-expansion | diff also changes the payout fee -> item 9>  (more than the ticket asked)
<scope: interpretation-gap | "instant" built as <5 s, AC implies <1 s -> PO question>
<scope: undocumented | diff changes rounding the ticket never mentions -> item 10 + PO question>
<impact: [FACT] /history reads wallet.balance | evidence: app/history.py:40 -> item 6>
<impact: [HYPOTHESIS] payout job may read the new column | evidence: jobs/payout.py:12 (same model) -> item 7>
<impact: [UNKNOWN] partner export may parse amount — no code link found -> PO question>
<No ticket → `no ticket`; nothing outside the diff depends on it → `impact: no dependents (<how you checked>)`. A non-`match` scope line and every impact line end with `->` an item ID or a PO question; FACT/HYPOTHESIS name their `evidence:` (file:line). `verify-context.sh` checks the types, labels and dispositions; whether a label is right is the 6.5 reviewer's call.>

### Clarifications (pre-test interview — step 4.7, `qa-interview`)
<the Q→A from the interview that shaped the checklist: the oracle each computed/money/state item was checked against, the business rules behind each decision-table, valid/forbidden transitions, real boundaries (null vs 0), out-of-scope, and the "done" bar. Each answer should trace to an item/Expected source/exit-criterion below. An unresolved CRITICAL question goes to the report's "Open questions for PO" block AND a `blocked` critical item — never guessed. Omit this block only for a trivial change with no intent to clarify.>

## Journeys (the SPINE — define these FIRST)
> Name the real user(s) — often layered: the actor who *creates* the data and the downstream *consumer* of the output. A journey is end-to-end: actor → real action → what it produces across stores → observable outcome the actor sees. If you can't name a journey, you're about to write a code-concern checklist — stop.

| J | Actor | Action (real, in order) | Observable outcome the actor sees |
|---|-------|-------------------------|-----------------------------------|
| J1 | <end-user> | <the action they take> | <what they should observe> |
| J2 | <downstream consumer> | <reads / acts on the output> | <output is correct & trustworthy> |

## Items (every item traces to a J above)
> One row per check. The **ID** is stable and is reused verbatim as the `#` in the report's Checklist results table — that's how coverage is matched. **Journey** must be one of the J ids above (an item with no journey is rejected). **AC refs** must point at the acceptance-criteria IDs carried from `jira-context`, and the same refs go into `manifest.json`. **Technique** names the test-design technique that produced the row's values/combination/sequence — one of `equivalence`, `boundary`, `decision-table`, `state-transition`, `use-case`, `pairwise`, `error-guessing`, `classification-tree`, `exploratory`, or `n/a — <reason>` for a trivial single-value smoke/regression check ([test-design-techniques.md](test-design-techniques.md)); `verify-coverage.sh` rejects a blank cell or a value outside this vocabulary (choosing the *right* technique is checked at the step-6.5 review, not by the gate). **Expected + Expected source**: the expected result and where it was derived — a source that is **not the implementation under test** (spec/formula, hand calc, invariant, reference impl, trusted historical), or a **metamorphic invariant** for an oracle-hard item ([test-oracle.md](test-oracle.md)); an expected of "whatever the code returns" is not a valid oracle. **Once approved, every item is non-skippable** — there is no "important vs optional" tier; if it's in the contract it must be executed. Smoke + Regression are never dropped; right-size the rest (`N/A — <reason>` at checklist time instead of adding it).

| ID | Journey | AC refs | Technique | What to run (exact command / UI steps / API call) | Expected | Expected source (independent of the impl) |
|----|---------|---------|-----------|----------------------------------------------------|----------|-------------------------------------------|
| 1 | J1 | AC1 | boundary | <exact method> | <expected value> | <spec §/hand calc/invariant/reference — or metamorphic rule> |
| 2 | J1 | AC2 | decision-table | <exact method> | <expected value> | <…> |
| 3 | J2 | AC3 | state-transition | <exact method> | <expected value> | <…> |

> After approval this file is the contract. `verify-coverage.sh <this-file> <report.md>` → `COVERAGE-OK` requires the step-9 report to carry a result row for **every** ID above **and** that none is `not executed`/absent (run it, or `blocked` with a documented attempt — never silently skipped), all journey-rooted, each declaring a recognized `Technique` and an independent `Expected source`.

## Technique coverage (quantify each enumerable technique — a complex space can't collapse to one check)
> **Advisory** (not gated — a digit-presence check is trivially gamed): one row per **enumerable** technique you used (`decision-table`, `state-transition`, `pairwise`, `boundary`) with a **numeric** coverage claim, so the step-6.5 review can check the number is real (e.g. `decision-table: 8 rules` with only 3 items is a gap the reviewer catches). The per-item `Technique` tag in `## Items` *is* gated; this section just makes its coverage auditable. Non-enumerable techniques need no row.

| Technique | Coverage claim (state the numbers) |
|-----------|------------------------------------|
| decision-table | <N feasible rules, N covered (dropped M infeasible, merged K don't-cares)> |
| state-transition | <criterion, V valid + I invalid transitions> |
| pairwise | <N cases, all 2-way pairs; t=3 on {…}> |
| boundary | <N classes / min−1·min·max·max+1 per ordered field {…}> |

## Changed-surface coverage (Test-Gap — every changed behaviour maps to a check, so the checklist scales to the diff)
> **Frozen from `changed-surfaces.sh <branch> [base]` at approval.** This is what stops a big change ("2000 lines") from being "covered" by a handful of items: each changed behaviour-surface (a changed non-noise file, or `file::function` where git names the hunk) must map to **≥1 item ID from ## Items**, or an explicit **`N/A — <reason>`** (pure refactor/rename, dead code, generated). Migrations are surfaces like any code; `@runtime::cold-start` (printed when the diff touches what the app boots from) maps to a cold-start smoke item — see checklist-coverage → Smoke. `verify-gap.sh <this-file> <surfaces-file>` fails closed on any surface with **no row** (unmapped) or a row with **no covering item and no reasoned N/A**. Structural only — that the named items *truly exercise* the surface is checked at the step-6.5 review. Paste the `changed-surfaces.sh` output as the rows; do **not** trim it to make the gate pass (the frozen surfaces file is the source of truth the merge-gate re-checks).

| Changed surface | Covered by items | Notes |
|-----------------|------------------|-------|
| <path/to/File.ext::function or method> | I1, I8 | <how these items exercise it> |
| <path/to/Other.ext> | I3 | <…> |
| <database/migrations/…_add_status.php> | I4, I9 | <old rows through new code; backfill counts — see the data-migrations pack> |
| @runtime::cold-start | I0 | <cold-start smoke: boots, no pending migrations, workers up, new env keys present, first request on a fresh subject> |
| <path/to/pure_rename.ext> | N/A | <pure rename, no behaviour change> |

> Every surface emitted by `changed-surfaces.sh` must appear here. A surface tested on multiple journeys lists all covering IDs. An `N/A` needs a real reason — a bare `N/A` is rejected. The blast-radius of the change (callers of the changed code) should surface as **Regression** items above, not be dropped here.

## Learned risks (from qa-knowledge — recurring risks for the changed components; gate: `verify-learned.sh`)
> Recalled at step 5 via `qa-knowledge.sh match <changed-components>`. One row per **known recurring risk** of a component this change touches (distilled from prior docs by `qa-learn`). Each must be **addressed** — point at the covering item(s) / technique — or dismissed as **`N/A — <reason>`**. `verify-learned.sh` fails closed if a changed component with a known risk has no addressing row here, so a class of bug the corpus already taught us can't silently re-ship. Omit the section only when no changed component has a knowledge-base entry.

| # | Component | Recurring risk (category) | Addressed by (items / technique) or `N/A — <reason>` |
|---|-----------|---------------------------|------------------------------------------------------|
| 1 | <component> | <e.g. concurrency / in-the-window> | <I3, I4 — state-transition all-transitions> |

## Entry criteria (check before the run starts)
- [ ] Environment is available and responding (`<stage-url>`)
- [ ] The required build/commit is deployed to it (`<commit>` — `verify-deploy.sh` confirms)
- [ ] Every login the items use is proven: refused without credentials, allowed with them (`auth-probe.sh`, one per `authRole`)
- [ ] Test data and accounts are ready (see the table below)

> Start only after all entry criteria are met. If not met — the run is blocked.

## Test-data preconditions & teardown (per item — plan BEFORE the run) — [test-data-management.md](test-data-management.md)
> Most `blocked` results are really "the data wasn't ready". List what each non-trivial check needs so it's set up in advance, not discovered mid-run. **Provision a fresh, isolated subject per scenario** (synthetic / newly-created — never a raw production copy; a masked non-prod subset only if production-shape is required) and **plan its teardown in the same row** — creation and cleanup are one decision.

| For item(s) | Account / role | Feature flag | Seed data / fixture (fresh & isolated) | Env | Read back by (how the created state is re-read before the check) | Teardown (how created data is removed, or why safe to leave) |
|-------------|----------------|--------------|----------------------------------------|-----|-------------------------------------------------------------------|-------------------------------------------------------------|
| <#…> | <new user/role> | <flag=state> | <created via real entry point> | <…> | <GET /bonus/{id} / admin card / profile page> | <API delete / rollback / snapshot reset / retire> |

## Exit criteria (go/no-go thresholds — locked BEFORE testing)
> Define the verdict in advance, measured against fixed thresholds rather than judged after the fact. After the freeze a line here, or a critical item, changes only by the user's word: `changed after freeze: <item id | exit criteria> — user: "<their words>"`. Approved together with the items. Any unmet criterion → NO-GO.

**Mandatory core — locked (neither QA nor the user may weaken or remove these):**
- [ ] 0 open blocker/major bugs **of this PR** (introduced by it, or what the ticket asks to fix)
- [ ] 0 regressions of any severity: nothing that worked without the PR is broken or worse with it
- [ ] All Smoke (critical path) items pass
- [ ] Critical-path coverage = 100% (no critical item left blocked / not executed)
- [ ] Every explicit AC covered & passing on a live observation; a failure caused only by a bug that exists without the PR doesn't count *(N/A only if the run is flagged `exploratory — no AC`; verdict then capped at ⚠️ GO (exploratory))*
- [ ] Security findings of this PR closed or explicitly mitigated

**Project-specific — stricter lines on top (never replacing the core):**
- [ ] Regression is green
- [ ] <feature-specific threshold, e.g. `p95 API latency ≤ 300ms`, `0 console errors`>
