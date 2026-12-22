# test-iteration — phase 1: plan (steps 1–7)

Loaded by [SKILL.md](../SKILL.md) for a fresh run, up to the step-7 freeze. The principles, subagent table and context hygiene in SKILL.md apply throughout. Ends at **checkpoint (a)**.

> **Open the reference at the start of the step that needs it — a link you didn't `Read` is guidance you didn't get:**
> - [test-oracle.md](test-oracle.md) → step 5.7 (oracle per check).
> - [test-design-techniques.md](test-design-techniques.md) → step 5.5 (EP/BVA, decision table, state-transition, use-case, pairwise, error-guessing — the per-item tag is gated by `verify-coverage.sh`).
> - [verifier-reliability.md](verifier-reliability.md) → before spawning the 4.5 / 6.5 agents.
> - [concurrency-techniques.md](concurrency-techniques.md) → into the 4.5 brief (and step 5) when the change has a check-then-act path.
> - [test-data-management.md](test-data-management.md) → step 6 preconditions/teardown.
> - the matching [domain pack](domain-packs/) → step 5 when the diff touches its domain.
> - [checklist-coverage.md](checklist-coverage.md) → before step 6 (right-sizing, coverage lenses, risk rubric).
> - [checklist-manifest-template.md](checklist-manifest-template.md) → when you build the manifest; [example-cycle.md](example-cycle.md) shows the filled shape.

### 1–2 run in the `qa-skill:qa-recon` agent
The reading — ticket, discussion, prior tests, diff, the code paths to the change, blast radius, learned checks, the project's own QA docs, the staging state — is the most expensive part of a run when the main session does it: every line read stays in the context of every later call (a real run reached 270k before the checklist). So spawn **`qa-skill:qa-recon`** (SKILL.md → Subagent economy) with: the task key/URL, the user's run request **verbatim** (it carries grants such as `prod-read`), the branch, the base if CLAUDE.md names it, the test-docs path, the plugin root and the staging target if known. It follows steps 1–2 below, creates the bundle and the task's worktree, writes the full brief to `<bundle>/recon.md` and replies with `BUNDLE-DIR` · `RUN-ID` · `HEAD` · `BASE` · `MODE` · `WORKTREE` and the condensed brief. `branch-review` and `qa-research` (3–4) need only the branch — start them in the same turn; the adversary (4.5) waits for the brief's AC and staging facts.

**In the main session, work from the brief:** don't re-read the ticket, the comments, the project's QA docs or whole source files the brief already digested. When a decision needs code, open only the `file:line` range the brief cites (≤ ~60 lines), in the task's `WORKTREE` — never check out the branch in the shared working copy (SKILL.md → *Start*). `BASE: UNKNOWN` → ask the user; a brief marked `not gathered: …` (or a cap hit — the partial brief is already in `recon.md`) → spawn the agent again on what's missing, don't gather it yourself. The steps below stay the contract the agent follows and the facts the checklist must account for.

### 1. Context + prior-test history
Fresh vs continuing run is decided in SKILL.md → *Start*; this step runs only for a fresh run (or to refresh context a resumed run lacks).

Read `CLAUDE.md`: stack, **base branch**, **staging target** (+ any version/commit endpoint), the **test-docs path**, and how testing is done here (adapt if it differs — e.g. CI-only). Invoke **`jira-context`** for the ticket's summary, AC (tagged explicit/inferred and runtime/static), repro, status, and **discussion** comments. The AC — not the diff — are the primary source of what to verify.

**AC-missing gate:** if AC are missing and the user can't supply them, flag the run `exploratory — requirements unverified`, cap the verdict at `⚠️ GO (exploratory)` (never a clean GO), and run a structured exploratory pass ([exploratory-charter.md](exploratory-charter.md)).

**Prior-test gate — run it, don't recall it.** Gather the task's history from three sources:
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/prior-tests.sh" <test-docs-path> <KEY> [branch]   # PRIOR-DOCS / NONE / DOCS-PATH-MISSING
```
plus the **Jira discussion** and **PR comments** (`gh pr view <PR> --comments`, skim bots). A status like *Awaiting / Returned testing* = a re-test: prior findings become **priority re-checks** (re-verified **live** on the current build; "fixed but not re-verified" = open) **matched by their `Fingerprint`** (component · symbol · root cause — stable across code drift), their components become hotspots, and you diff tested-commit↔HEAD. Continue that history (step 10), don't restart.
**Confidence check (presence advice — never auto-acts).** Read this task class's track record to inform how much human presence step 7 needs:
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/confidence.sh" suggest <test-docs-path>/qa-confidence.md "<changed-component>"
```
`READY-FOR-PRESENCE-REDUCTION` = a long streak of clean GOs that never escaped → **offer** the user a lower-presence/auto-approve run at step 7 (the merge-gate still enforces the gates). `KEEP-PRESENCE` = manual approval as usual. This only *surfaces an option*; lowering presence is always the user's explicit opt-in.
**Done when:** you know stack/base/staging, the AC/repro (or that they're missing), whether this is fresh or a re-test — `prior-tests.sh` run, discussion + PR comments read — and you've read the component's confidence streak.

### 2. Branch + diff (deterministic)
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/branch-diff.sh" "$ARGUMENTS" [base]
```
Fallback to inline git if no plugin root. Use the base from `CLAUDE.md`; if `base: UNKNOWN` and CLAUDE.md is silent, **ask — don't guess**. Note the **head commit** (needed at step 8). Read the **`scale:` line** it prints (files, ±lines, **behaviour-surfaces**) — that surface count is the **floor** the checklist must clear: ~N surfaces each need ≥1 covering item (verify-gap enforces it), so a big number here forbids a tiny checklist.
**Done when:** head commit, confirmed base, changed-files list.

### 3-4. Review + research (in parallel)
Invoke **`branch-review`** (deduplicated, risk-ranked code + security findings — each labelled `confirmed` or `suspected`, confirmed defects with an ISTQB severity, high-risk areas tagged `hotspot:`, plus the project's own linter/type-check/isolated-test signals) and **`qa-research`** (sourced, **evidence-checkable** best-practice checks). Both degrade gracefully on a bare install. A `suspected` review finding is a **lead, not a result**: it becomes a runtime checklist item (step 5) that staging confirms or refutes — it never closes or fails an AC on its own.

### 4.5. Adversarial break-it pass (subagent — sole goal: prove the service breaks)
**Agent:** `qa-skill:qa-adversary` (60 turns, reply ≤ ~4 KB — SKILL.md → Subagent economy). **Right-size:** skip this pass only for a change with **no runtime/behaviour path** (copy/CSS/docs/comment/pure-rename) — record `adversarial — N/A: no runtime path`. **Any money/state/logic/data change always runs it**, no matter how small the diff. Otherwise: spawn the **`qa-adversary` agent** whose single objective is to **break the running service on staging** — not to confirm it works. Give it only the diff, the AC, the changed-files list, and the staging target (**not** your happy-path expectations, so it stays adversarial). Its brief: attack the whole service the change touches — data loss/corruption, concurrent action *in the window* between two steps, stale-cache-as-truth, negative/boundary/zero, compensation/retry mid-run, out-of-order/duplicate/partial-failure, auth/tenant-isolation bypass, resource exhaustion (concurrency/duplicate/retry attacks are run with the techniques in [concurrency-techniques.md](concurrency-techniques.md) — sequential benchmark, parallel burst, idempotency replays, timeout-retry — asserted on resulting state, never status codes; a race that lands even once is a `fail` with its observed rate) — and for **every attack that lands, reproduce it as a runnable black-box test** against staging (green/red by code, not judgement), on a **freshly-created subject** (new user/data per attack), never production. **API-first: any attack reachable through the API is scripted and observed through the API; Tinker/REPL or the browser/UI only when the break genuinely can't be exercised or verified via the API** — and even then it drives the real entry point, never a file on the server. **Fix nothing** — a landed attack is a finding to *record*, not to repair (repair is the dev's job on the next build). It returns, per attack: scenario · exact repro from a clean start · the reproducing test · observed break — plus the attacks it *couldn't* land.

**Every returned attack scenario feeds the checklist** (folded into step 5.1's failure-modes and carried into the manifest's `### Adversarial` block, step 6): a **landed** break enters as a high-priority FAIL-candidate item **with its reproducing test attached**; a **not-landed** attack enters as a hardening/regression check so it can't silently start working later. None is dropped or self-triaged away.
**Filter over-reporting through execution** ([verifier-reliability.md](verifier-reliability.md)): an adversarial prompt over-reports — a claimed break the subagent **can't reproduce with a test that actually goes red is a hallucination; discard it**, don't file it. Only a red reproducing run makes a break a finding.
**Done when:** the adversarial subagent has run; every landed attack has a **reproducing test that actually went red** and is recorded (unfixed); unreproducible claims were discarded; and all scenarios (landed + not-landed) are queued for the checklist.

### 4.7. Pre-test interview (extract the intent the ticket/code can't give)
Answers settled on earlier tasks live in `<test-docs-path>/qa-settled.md` ([settled-answers.md](settled-answers.md)); `qa-interview` reads it and doesn't re-ask them.

**Right-size first:** run the **`qa-interview`** skill only when the change earns it — money/state logic, ambiguous or missing ACs, a new feature/flow, or ≥3 interacting parameters. For a trivial change (copy/CSS, a localized refactor, a well-specified one-liner) **skip it with a one-line note** ("qa-interview — N/A: copy-only, no intent to clarify") and go straight to step 5. When it does run, it interrogates the author / PO / dev for the knowledge that only lives in their head and that the gates downstream need: the **exact oracle** (what "correct" means + where the number comes from), the **business rules**, the **valid/forbidden state transitions**, the **real boundaries** (is null ≠ 0?), the **worst-case failure**, what's **out of scope**, and what **"done"** means. Reuse the context already gathered (steps 1–4.5) as its recon; it asks ≤5 consequence-framed questions per round with a recommended default, and folds each answer into the manifest — oracle → `Expected source`, rules/states/boundaries → tagged items + `## Technique coverage`, danger → adversarial items, out-of-scope → `N/A` surfaces, "done" → exit criteria, and a `### Clarifications` block under `## Context`. **A critical question left unanswered is parked as a `blocked` critical item + a PO question — which makes a clean GO impossible** (never guess an oracle/rule the verdict depends on). Skipping this step means the step-5 checklist is built from guesses — the step-6.5 review flags a manifest whose oracles/rules trace to no clarification.
**Done when:** either the interview ran and its answers are folded into the manifest (oracle/items/techniques/exit-criteria + `### Clarifications`) with any unresolved critical ambiguity parked as a `blocked` critical item — **or** it was skipped as `N/A` with a recorded one-line reason for a trivial change.

### 5. Triage → drive the checklist
Build the candidate checks in this order, then consolidate:
1. **Failure modes first (adversarial).** Fold in **every landed attack from the step-4.5 pass** (each a mandatory item carrying its reproducing test), plus failure modes from the discussion, Exa (`qa-research`), and the code — **before** any happy-path item. For a money/state change this is **mandatory** (none = coverage gap = NO-GO). The canonical dangerous-conditions list is owned by step 4.5 — don't re-derive it from memory here.
2. **Every flow / entry point.** Take *all* operations that reach the changed code from the brief's `## Flows to the change` (don't assume a fixed set; a chain the brief left `[UNKNOWN]` is a question for the agent or an item, never dropped). Each is covered by **running it live**, or proven to share the exact code path of one already run (with evidence) — never assumed. The flow list is the *executed-vs-assumed* view in the report; the changed-code↔item accounting itself lives **once** in the Changed-surface map (step 8) — don't keep a parallel table.
3. **User journeys (the spine).** Name the user(s) — often layered (the actor who *creates* the data **and** the downstream *consumer*). Each journey end-to-end: *actor → action → what it produces across every store → run the feature → observable outcome*; code-branch checks fold in **under** the journey they validate. A **live** journey (you perform the action) ≠ validating against existing data (that covers only the consuming half). Provision a **fresh, isolated subject per scenario** — not a reused fixture — per [test-data-management.md](test-data-management.md).
4. **Code-derived checks.** One per changed branch (`if/else`/switch incl. default), flag/state, code-visible edge case (falsy, race, async ordering), and persistence path (save/restore/clear); shared-component call-sites.
5. **Input, combination & sequence design (don't drown in the space).** Pick the test-design technique from the **shape of the change**, not habit — EP/BVA for valued inputs, decision-table for condition combinations, state-transition for lifecycles, use-case for flows, pairwise for ≥3 interacting params, error-guessing for likely mistakes; they compose. **Tag each manifest item with its technique** (`verify-coverage.sh` blocks a blank/unknown tag), and give every **enumerable** technique (decision-table/state-transition/pairwise/boundary) a **numeric** claim in `## Technique coverage` (advisory — the step-6.5 review checks the number is real; only the per-item tag is gated). Selection table, per-technique coverage-claim formats, and worked examples: **[test-design-techniques.md](test-design-techniques.md)**. A silent "tested the main combinations" — or an untagged item — is a coverage gap.
6. **Domain packs + hotspots + blast radius + learned checks.** Pull the matching [domain pack](domain-packs/); up-weight hotspots (escaped-defects log / memory / `branch-review` `hotspot:` tags, the brief's `## Project QA rules`); the brief carries the `blast-radius.sh` and learned-check matches — run them yourself only if it doesn't. `blast-radius.sh <branch> [base]` — it lists the **callers of each changed symbol** (reverse-deps = regression candidates), so a change to widely-used code earns proportional regression items instead of a token one:
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/blast-radius.sh" "$ARGUMENTS" [base]   # changed symbol -> its callers elsewhere
``` **Pull the project's learned checks** — distilled from past real outcomes — for the changed components, and fold every matching one in (this is how the system gets smarter run-over-run, not a blank slate each time):
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/learned-checks.sh" match <test-docs-path>/learned-checks.md <changed-component-keywords…>
"${CLAUDE_PLUGIN_ROOT}/scripts/qa-knowledge.sh"   match <test-docs-path>/qa-knowledge.md   <changed-component-keywords…>
```
A matching learned check that you *don't* fold in is a coverage gap the step-6.5 review flags. For each **qa-knowledge** hit (a component's known recurring risk — built by the `qa-learn` skill from prior docs), **bias technique selection toward the required technique** and record a row in the manifest's `## Learned risks` section (covering item/technique, or a reasoned `N/A`) — `verify-learned.sh` blocks the merge if a changed component's known risk is left unaddressed.
7. **Define the oracle per check — expected result, sourced independently.** For every item (above all computed/money/aggregated/state) write the *expected* value **and its source**, where the source is **anything but the implementation under test** (hand calc, spec formula, invariant, reference impl, trusted historical) — "whatever the code returns" is a mock one level up, not an oracle. When the answer can't be pre-computed, use a **metamorphic / property invariant** instead. Invariant patterns + full guidance: **[test-oracle.md](test-oracle.md)**. Carry expected + source into the manifest so step-9 checks the observation *against it*, not against plausibility.
8. **Reconcile + map — every changed surface gets a check (Test-Gap).** Anchor each AC to ≥1 check (an AC with none is a gap). **Compare the ticket with the diff and type every difference** (the brief's `## Ticket vs diff` lists them as facts) in the manifest's `### Scope & impact` block: `match` · `scope-reduction` (an AC the diff doesn't implement — a FAIL candidate, not a footnote) · `scope-expansion` (the diff does more than asked — it still needs items) · `interpretation-gap` (built differently from what the AC most plausibly means) · `undocumented` (behaviour the ticket never mentions). Every non-`match` line goes to an item or a PO question. **Label each dependent outside the diff** (`blast-radius.sh` callers, readers of a changed table/field/event): `[FACT]` (a code link you read, `evidence: file:line`) · `[HYPOTHESIS]` (a plausible link, with the evidence that suggests it — still gets an item) · `[UNKNOWN]` (no link found either way — a PO/dev question, never silently dropped). `verify-context.sh` fails the manifest without this block. Then enumerate the **changed behaviour-surfaces** deterministically and map each to ≥1 item — this is what stops a large diff from collapsing into a handful of checks:
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/changed-surfaces.sh" <branch> [base]   # -> file / file::function per changed non-noise hunk
```
Every surface it prints must map to **≥1 item ID**, or an explicit **`N/A — <reason>`** (pure refactor/rename, dead code, generated). Migration files are surfaces (pull the `data-migrations` pack); a **`@runtime::cold-start`** line means the diff touched what the app boots from — map it to a **cold-start smoke** item run first ([checklist-coverage.md](checklist-coverage.md) → Smoke). A surface with no covering item is a Test-Gap — add a check (don't trim the list). This is the same `changed-code → item` map step 9's code-orphan check uses.
**Done when:** one risk-ranked list — AC-anchored, journey-organized, with failure-modes/flows/code/packs folded in, each check carrying an **independently-sourced expected (or a metamorphic invariant)**, blast-radius callers as regression items, and **every changed surface from `changed-surfaces.sh` mapped to ≥1 item or a reasoned N/A**.

### 6. Checklist + exit criteria
Build the **single checklist — the frozen manifest** ([checklist-manifest-template.md](checklist-manifest-template.md)): one row per check in its `## Items` table, prescribed not vague ("run `<cmd>`, expect `<X>`, read `<field>` == `<Y>`" can only be *done* or `blocked`; "check it reconciles" is skippable/proxyable). **Right-size the run and sweep the coverage lenses** per [checklist-coverage.md](checklist-coverage.md) (skip a lens only as a recorded `N/A — <reason>`; Smoke + Regression are never skipped). The same manifest carries the **per-item test-data preconditions + teardown** and the **entry/exit criteria** as its own sections ([test-data-management.md](test-data-management.md)) — most `blocked` results are unready data; provision a **fresh, isolated subject per scenario** and plan cleanup in the same row.

Write **exit criteria** — measurable/binary, with a validation command where machine-checkable. **Mandatory core (non-overridable — neither you nor the user weakens it):** `0 open blocker/major` · `smoke all pass` · `critical-path coverage 100%` · `every explicit AC covered & passing — a runtime/user-facing AC closed on a live observation (observed-data/api/log), never on code-read/unit:mocked or repl alone` · `security findings closed/mitigated`. Add stricter project lines on top. Green unit/repl/code checks are *supporting* — they never by themselves grant GO for a user-facing change.
The manifest opens with a **`## Context` block you fill by running the tools** (the system's non-skippable input guidelines), then **journeys first** (named actor → action → observable outcome), then **items each carrying a stable ID and a journey ref**:
- **`### Discussion`** — paste the *fetched* `gh pr view <PR> --comments` + the Jira ticket discussion (guideline 1: read the comments — real content, not "I read them").
- **`### Prior tests`** — the `prior-tests.sh` result, `FRESH` or `RE-TEST of <doc>@<commit>`; on RE-TEST the items are built on the old runs (guideline 4).
- **`### Research (Exa)`** — the Exa findings turned into checks (guideline 2: always research; the journey-rooting enforces "user-flow first, code-branches under it").
- **`### Adversarial`** — the step-4.5 break-it pass: each attack scenario dispositioned into an item (landed → FAIL-candidate item + reproducing test; not-landed → hardening/regression check), so "prove-it-breaks" is a non-skippable input, not an optional afterthought.

It also carries a **`## Technique coverage`** table (a numeric claim per enumerable technique used — decision-table/state-transition/pairwise/boundary) and a **`## Changed-surface coverage`** table — freeze the `changed-surfaces.sh` output (step 6.8) as its rows and map each surface to its covering item ID(s) or a reasoned `N/A`. Together these are the coverage-scaling contract: a big change cannot be "covered" by a handful of items, and a complex technique cannot be claimed without stating how much of its space it covered.

Then gate the manifest **before showing it for approval** (freeze the surfaces list to a file first, so the gate and the merge-hook re-check against it):
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/changed-surfaces.sh" <branch> [base] > <bundle>/surfaces.txt   # freeze the surface set
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-context.sh"  <manifest.md>                # must print CONTEXT-OK
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-coverage.sh" <manifest.md> <report.md>    # journey-rooting + technique + oracle (report may be a stub here)
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-gap.sh"      <manifest.md> <bundle>/surfaces.txt   # must print GAP-OK — every changed surface mapped
```
Each gate prints exactly what's missing — fix the manifest, not the gate, and never a frozen input (`surfaces.txt`, the manifest after freeze) to make a gate pass. If a gate is itself wrong — a failure you can show is false — log `GATE-BUG: <gate> — <evidence>` in the journal, tell the user in one line, and leave the gate red; the fix belongs in the plugin. Record the frozen `surfaces.txt` path as `surfaces` in the task's run-state (`.claude/qa-runs/<task>.json`) so the **merge-gate hook re-checks `GAP-OK` at merge**, not just at approval.
**Done when:** a journey-rooted manifest with a filled `## Context` (CONTEXT-OK) + items (ID + journey ref) + a `## Changed-surface coverage` map (GAP-OK) + exit criteria including the mandatory core.

### 6.5. Independent completeness review
Have the **`qa-skill:qa-completeness-reviewer` agent** (cap + reply contract live in the agent — SKILL.md → Subagent economy) — given only the inputs (diff, AC, the changed-surface map, the matching **learned checks**, the checklist, the exit criteria), **not** your reasoning — judge **the semantics the gates can't** (surface-mapping existence, technique-tag presence, and no-skipped-items are already gated — don't re-check those). Focus, in priority order:
1. **Oracle soundness** — is each computed/money/state item's `Expected source` *genuinely* independent of the impl? A `spec §4` citing no real spec, a "hand calc" with no arithmetic, or an "invariant" that just restates the code are failures — and a metamorphic invariant must not stand in where a real expected was computable.
2. **Mapped-but-not-exercised** — a changed surface whose covering item tests something *else* (the GAP gate checks the mapping exists, not that it bites); a technique whose numeric claim is hand-wavy (`decision-table: 8 rules` but 3 items).
3. **Silent omissions** — an AC, a `qa-research` finding, a matching learned check, or a blast-radius caller that became *neither an item nor a recorded reject*; an item with no AC/code basis.
4. **Weak thresholds** — an `N/A` whose reason doesn't hold; an exit criterion weaker than the mandatory core; a checklist implausibly small for the `scale:` surface count.

Fold real findings back; re-run once if material; cap at 2 rounds. No subagent → a cold self-review in a separate, explicit pass, and say so.
**Probe the reviewer** (silent omission is hard to catch — [verifier-reliability.md](verifier-reliability.md)): hand it a checklist with **one planted, known gap** (an uncovered AC / a changed symbol with no item). If the review doesn't surface it, it isn't sensitive enough to trust — strengthen the prompt and re-run before believing "nothing missing". Record the probe was caught.
**Done when:** the reviewer caught the planted probe; the checklist passed an independent (or explicit self-) completeness review; gaps closed or recorded.

### 7. Approval — PAUSE (user required)
Show the user the **manifest** (journeys + items) + exit criteria (post-6.5) and **wait for "ok" or edits before testing**. They approve scope and thresholds but **cannot weaken the mandatory core**. Don't proceed without explicit confirmation.

**Approval waived in the run request.** If the user's run request says the checklist needs no approval (e.g. "чек-лист можно не согласовывать", "don't wait for checklist approval"), that sentence is the "ok": don't stop. Log `approval: waived by user — "<their words>"` in the journal, freeze the manifest once 6.5 passed, and go straight on. Show the frozen manifest in one short line (item count, journeys, exit criteria) so the user sees what was locked. The mandatory core stays as is. No such sentence in the request → wait, as above. On "ok" the manifest is **frozen** — it's the contract; the step-9 report must account for every item ID in it.

On freeze, **create the canonical QA bundle + record the run-state** so the merge-gate hook can enforce the gates without depending on you remembering to run them:
```bash
bundle="$("${CLAUDE_PLUGIN_ROOT}/scripts/qa-bundle.sh" init "<test-docs-path>" "<task-id-or-branch>" "<run-id>")"   # same task + RUN-ID the recon agent used — init is idempotent
manifest_md="$(printf '%s\n' "$bundle" | sed -n 's/^MANIFEST-MD: //p')"
manifest_json="$(printf '%s\n' "$bundle" | sed -n 's/^MANIFEST-JSON: //p')"
report_md="$(printf '%s\n' "$bundle" | sed -n 's/^REPORT-MD: //p')"
report_json="$(printf '%s\n' "$bundle" | sed -n 's/^REPORT-JSON: //p')"
artifacts_json="$(printf '%s\n' "$bundle" | sed -n 's/^ARTIFACTS-JSON: //p')"
surfaces_txt="$(printf '%s\n' "$bundle" | sed -n 's/^SURFACES: //p')"
journal_md="$(printf '%s\n' "$bundle" | sed -n 's/^JOURNAL-MD: //p')"
bundle_dir="$(printf '%s\n' "$bundle" | sed -n 's/^BUNDLE-DIR: //p')"
# freeze the changed-surface set into the bundle so the Test-Gap gate re-checks it at merge
"${CLAUDE_PLUGIN_ROOT}/scripts/changed-surfaces.sh" "$ARGUMENTS" > "$surfaces_txt"

state="$("${CLAUDE_PLUGIN_ROOT}/scripts/qa-bundle.sh" state-path "${CLAUDE_PROJECT_DIR:-.}" "<task-id-or-branch>")"
mkdir -p "$(dirname "$state")"
printf '{"schemaVersion":1,"runId":"%s","status":"approved","branch":"%s","bundleDir":"%s","manifest":"%s","manifestMd":"%s","manifestJson":"%s","report":"%s","reportMd":"%s","reportJson":"%s","artifactsIndexJson":"%s","surfaces":"%s","knowledge":"%s","journal":"%s","currentRound":"R1","gates":{"context":"pending","coverage":"pending","report":"pending","evidence":"pending","gap":"pending","learned":"pending"}}\n' \
  "<run-id>" "$ARGUMENTS" "$bundle_dir" "$manifest_md" "$manifest_md" "$manifest_json" "$report_md" "$report_md" "$report_json" "$artifacts_json" "$surfaces_txt" "<test-docs-path>/qa-knowledge.md" "$journal_md" \
  > "$state"
```
Write the frozen manifest to **both** `manifest.md` and the adjacent `manifest.json` sidecar. The markdown stays the approval/report surface for humans; the JSON sidecar is the canonical machine-readable contract for automation. Keep the item IDs and journey refs identical across both.

The bundled **PreToolUse hook** (`finalize-gate.sh`) reads this file and blocks `git merge`/`git push`/`gh pr merge` until `CONTEXT-OK` + `REPORT-OK` + `COVERAGE-OK` pass (plus `GAP-OK` when `surfaces` is set, `LEARNED-OK` when `knowledge` is set, and the journal gate) — whatever the agent does. Every path declared in the run-state must exist on disk. (Merging via PR/CI instead? Point the hook's matcher at that action — see the hook comment.)

**Checkpoint (a):** the frozen manifest + run-state are on disk — write `## Resume here` (`R1 · manifest frozen · next: step 8 entry criteria`) and go straight on to step 8 ([phase-2-run.md](phase-2-run.md)) in the same turn — no stop, no instructions to the user (SKILL.md → *Context hygiene*).
