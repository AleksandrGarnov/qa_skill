# test-iteration — phase 3: verdict and follow-up (steps 9–12)

Loaded by [SKILL.md](../SKILL.md) after step 8.6. Ends at **checkpoint (b)**; steps 11–12 run when asked or when a defect escapes.

**Step 9 runs in a fresh context.** Spawn `qa-skill:qa-reporter` (SKILL.md → Subagent economy) with the run-state path, the bundle dir, the plugin root and the round; it reads this file and the template itself, writes the report, runs the gates until they pass and returns the verdict. Then, in the main session: re-run the gates once (their last lines must match the reply — a mismatch means the report isn't done), update the run-state, record a clean GO to the confidence ledger for the `COMPONENTS` it lists, record the iteration's cost, and go on to step 10:
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/run-cost.sh" record "$state" --once   # the task's run-state, .claude/qa-runs/<task>.json
```
Set the run-state with `qa-bundle.sh state set "$state" status=verdict verdict="<GO|GO with deferrals|NO-GO>"`. The plugin's `SubagentStop` hook already records the cost when the reporter finishes with a verdict; run the line anyway — `--once` adds no second row while the report is unchanged, and it covers installs without hooks. It sums the API usage of this task's sessions and their subagents since the previous ledger row and appends one row (date · run · verdict · calls · peak context · tokens · ≈ $) to the personal ledger (`~/.qa-skill/cost-ledger.md`, or `$QA_COST_LEDGER`). **Every message that announces the verdict starts with two lines: the verdict, then the cost** — `Cost: ≈ $20.68 · 46m`, in the user's language, taken from the `COST:` line; the rest follows. At the end of a long message the user doesn't see it (a real user didn't). The message also names every `unknownErrors` entry ("not known whether it's ours"), every secret that was shown and every critical item or exit criterion changed after the freeze. **The verdict or the report changed after that** (a re-check, the user's decision) → update the run-state's `verdict`, run the line again (it adds a row for the extra work) and announce the new verdict the same way, with the round's total: `Cost: ≈ $25.12 (run $20.68 + follow-up $4.44)`. Show cost **only** in messages to the user: it is for the operator, never for the report, the ticket comment (step 11) or a PR. `NO-USAGE` (transcripts not found) is not an error; say so in one line and go on. A reply with `budget exhausted` or a red gate is not a verdict — spawn it again on what's left.

> **Open before you start:** [test-report-template.md](test-report-template.md) · [escaped-defects.md](escaped-defects.md) (step 12 only).

### 9. Report + fail-closed verdict
Write the report ([test-report-template.md](test-report-template.md)). It **leads with a coverage ledger** (`approved N · executed X · blocked Y · not-run Z`) — never a "clean/objective" narrative over an incomplete run. Every bug carries **exact, copy-pasteable repro steps from a clean start** (literal commands, not a mechanism summary), a **`Fingerprint`** (component · symbol · root cause, no line numbers) and a **`Repro provenance`** — `executed` / `derived` / `script only — not reproducible by hand: <reason>` — so the dev knows whether the steps were actually run as written. One root cause → one bug block listing its symptoms. On a RE-TEST the report **opens** with the *Prior findings* table: each prior finding matched by Fingerprint and marked fixed / still open / **`regressed`** (fixed before, failing again — a broken fix, ranked above same-severity open bugs, and a red regression).

Run **two-axis orphan detection**: **AC ↔ tests** and **changed-code ↔ tests** (from the step-5 map) — surface any uncovered AC, uncovered changed symbol, or unfounded/drift item. **Evidence-gate the AC matrix:** a runtime-behaviour AC on `code-read`/`unit:mocked` evidence alone is a **GAP** (needs ≥1 `observed-data`/`api`/`log`); an AC covered only by mocked tests needs ≥1 real-data corroboration of the same behaviour (the mock↔reality match — a contract test). Encode the same AC matrix in `report.json` with stable `acId` + `coveringItemIds`, because `verify-evidence.sh` reads the sidecar rather than prose. Fill the **Open questions for PO** block from step-5 Jira↔code discrepancies.

**Pre-verdict self-audit:** for every AC-pass and critical-path item, quote the raw output that proves **its own claim** **and name the independently-derived expected it was checked against** (or the metamorphic invariant that held) — nothing to quote, or nothing independent to check it against, ⇒ GAP. Then run the **mechanical gates**:
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-context.sh"  <manifest.md>               # must print CONTEXT-OK
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-report.sh"   <report.md>                 # must print REPORT-OK
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-coverage.sh" <manifest.md> <report.md>   # must print COVERAGE-OK
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-gap.sh"      <manifest.md> <bundle>/surfaces.txt   # must print GAP-OK
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-stand.sh"    <run-state.json>            # must print STAND-OK — when the run-state declares `stand`
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-verdict.sh"  <run-state.json>            # must print VERDICT-OK
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-history.sh"  <run-state.json>            # must print HISTORY-OK — when the run-state declares `history`
"${CLAUDE_PLUGIN_ROOT}/scripts/verify-freeze.sh"   <run-state.json>            # must print FREEZE-OK — when the run-state declares `freeze`
```
Each gate prints what failed (incomplete execution record, missing repro/`Fingerprint`/`Repro provenance`, a skipped or unrooted item, an oracle that names the implementation, an unmapped surface, a build that changed mid-run, a login never proven, a verdict lowered by something that isn't this PR's, a critical item changed after the freeze) — fix the report or manifest, never the gate. When `manifest.json` + `report.json` + `artifacts.json` exist, also run `verify-sidecars.sh` (md↔json item IDs agree) then `verify-evidence.sh` (runtime AC evidence, raw quotes/artifact refs, corroboration, control probes, read-backs, typed `blocked`).

Write the report into **both** `report.md` (human audit artifact) and `report.json` (same item IDs / AC matrix / verdict, machine-readable), then update the task's run-state (`.claude/qa-runs/<task>.json`). Running the gates here is early feedback; a `Stop` hook (`run-finish.sh`) checks them again when the turn ends with a report on disk and sends you back once per round if they're red; the binding enforcement is the merge-gate hook, which also blocks landing a branch whose verdict is NO-GO — never change a verdict or the run-state to get past it.

**Verdict — fail-closed:** GO only if `CONTEXT-OK` **and** `REPORT-OK` **and** `COVERAGE-OK` **and** `STAND-OK` **and** `VERDICT-OK` **and** every critical-path `pass` is corroborated by the step-8.5 independent re-run (or guaranteed by a green acceptance test) **and** every exit criterion (core + project) is met against the fixed thresholds, not a fresh judgement at report time. Any open blocker/major of this PR or regression, critical-path coverage <100%, a blocked/unrun critical item, an AC passing on sub-gate evidence, or a red regression → not a clean GO. `exploratory` caps at ⚠️ GO (exploratory); "GO with deferrals" only with a complete record per deferral (next paragraph).

**What lowers a verdict, and what doesn't.** Only this PR's unfinished business does: an open defect in what it adds, or a non-critical item that stayed `blocked` after a documented attempt. Record each in `report.json` → `deferrals` (`bugId` or `itemId`, `mitigation`, plus the fields below); none → the verdict isn't "with deferrals".
- **Minor defect** → `ticket`. Owner and date are optional: tickets go to a board and the team picks them up when it can, so the user usually can't know either. **Never ask for them and never write NO-GO because they're missing**; the report says "date not set". No ticket yet → put its ready text in the report, write `ticket: "to file: <title>"`, and offer to file it in the final message; the verdict doesn't wait.
- **Major defect of the PR** → never deferred: what we built doesn't work, so it's a NO-GO, fixed in the same task.
- **Rate it by what the user can still do.** If the change is usable only under a ban ("don't enable X until it's fixed"), the defect is major, however rare it looks. If everything works and the defect needs an artificial stall to appear, it's minor: don't attach a ban to its deferral. The mitigation says why it's harmless now, not what people must avoid.
- **`blocked` item** → `owner` + `fixDate`; a condition is a valid date.
- An AC or a non-critical item that fails only because of a deferred minor defect doesn't stop "GO with deferrals". A failed critical-path item still does.

**Breaking what worked is a NO-GO, whatever the severity** — `origin: regression`: behaviour that worked, or worked better, without the PR; never deferred. A change the ticket asks for is not a regression. These don't lower it:
- **A bug that exists without the PR** — `bugs[].origin: pre-existing` + `originProof` (how it was seen without the PR). **A confirmed old bug always goes into `bugs` with its own block, never only into the notes**: the project's bug memory reads the bug blocks, so one left in the notes is never brought back. Seen only in the code, not reproduced → a note marked "by code only". Propose a separate ticket, whatever its severity, and link it in the report. The PR makes it worse → `regression`. The ticket asks to fix it and it still happens → `pr`, however old it is. An AC or a non-critical item that fails only because of an old bug doesn't stop a GO either (`itemIds` on the bug); a critical-path item that fails does — the change itself isn't proven. Don't take the critical mark off it to get there: ask the user (step 7). This holds for a manifest frozen with the older wording "0 open blocker/major" too: don't ask the user to "accept the risk" of a bug that ships or not regardless of this PR.
- **An error whose origin couldn't be established** — `unknownErrors` (`error`, `tried`: how you looked for a build without the PR; phase 2). An error nobody compared is not one of these: compare it first, before the verdict.
- **A release step** (delete a row after the rollout, set a variable) — `releaseSteps` (`step`, `owner`, `when`). If the PR breaks something when the step is skipped or late, that is a defect, not a step.
- **A wrong expectation in the checklist** — `expectedCorrections` (phase 2). A question still open here means nobody asked the user during the run: ask now, before the verdict.

A real run with no defect from its PR stayed at "GO with deferrals" for three rounds over two wrong expectations and a release step; another got a NO-GO only for a major bug in a vendor package that production already had.

**NO-GO on a task that is already merged** (`merged` in the run-state): nothing blocks it any more, so the first lines of your message and the report's summary say it outright — the code is already in `<branch>`; fix it or revert it before the next release.

**On a clean ✅ GO**, record it to the confidence ledger — one row per changed component — so the trust streak that step 1 reads grows run-over-run (a clean GO is the positive signal; an escape later resets it at step 12):
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/confidence.sh" record <test-docs-path>/qa-confidence.md "<component>" go "<adw/run id>"
```
Record GO **only** for a clean GO — never for `GO with deferrals`, `exploratory`, or NO-GO (those aren't the reliability signal).
**Every bug found is remembered, whatever the verdict.** The `Stop` hook adds the report's bugs to `<test-docs-path>/found-bugs.md` (component, what broke, code paths from the `Fingerprint` and the changed files), and step 5 of any later task on those files reads them back. So put the class or file name in each `Fingerprint`. No hooks (manual install) → run it yourself:
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/learned-checks.sh" harvest <test-docs-path>/found-bugs.md <bundle>/report.md <bundle>/surfaces.txt
```
**Done when:** ledger + both orphan axes + Evidence column + self-audit + `CONTEXT-OK` + `REPORT-OK` + `COVERAGE-OK` + `GAP-OK` + `STAND-OK` + `VERDICT-OK`; verdict justified against the fixed criteria; a clean GO recorded to the confidence ledger.

### 10. Re-test loop (if not GO)
**Checkpoint (b)** after the verdict: update the journal and carry on — no stop, no instructions to the user. Waiting for the dev's fixes is a checkpoint (c) wait: say in one line what the run waits on. On new fixes, don't restart — start from the journal (`qa-bundle.sh resume`: resume point, what's still on the stand; grep the log for the answers already given), then run the **whole checklist** again — the failed/blocked items first — plus items for what the fix could touch, against the **bumped build** (re-testing the failed build proves nothing). Set the round first — `qa-bundle.sh state set "$state" status=running currentRound=R<N>` (a new bundle: `init` does it): each round has its own build and login checks. Record each defect's `found in round` / `fix verified in round`; the AC matrix is the source of truth across rounds. A defect marked fixed in an earlier round that fails again is **`regressed`**, not re-filed — same block, same Fingerprint, status flipped. Repeat until GO (or the user calls it). When the run ends, remove the task's worktree: `qa-bundle.sh worktree-remove <repo> <task>`; a new round re-creates it at the bumped build's commit.

**Offer automation after a verdict.** Once the run has passing items (GO, or the passing part of a NO-GO), offer the **`autotest-bridge`** skill in one line — it turns this bundle's stable checks into acceptance tests in a separate repo, each proven green and red on staging. Offer only; never start it on your own.

### 11. Close the loop to Jira (optional — explicit confirmation)
Offer to post a concise QA summary as a ticket comment (verdict, executed/pass/fail counts, open blockers, report link). **Its first line is the verdict, exactly as in the report** — `QA R<n>: ⛔ NO-GO — <one-line why>` / `⚠️ GO with deferrals — …` / `✅ GO` — never a status like "done" (a real comment's first line said "QA R1: done…" and the reader had to dig for the verdict). It's an **outward-facing write**: show the exact text, post only on explicit "yes", via the Atlassian MCP to the `jira-context` key. Skip silently if declined or the MCP is unavailable.

### 12. Learn from escapes (lite — only if a defect later escapes a GO build)
If a defect surfaces after GO, capture it ([escaped-defects.md](escaped-defects.md)) with its **"why not caught"** category (missing edge case / no real-data observation / thin regression / mocked-only / no AC), add a regression check, flag the component as a future hotspot, and if a category repeats, fix that step of the process — not just the bug. Then **distil it into a learned check** so it re-enters every future checklist for that component (the feedback loop, not just a one-off log):
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/learned-checks.sh" add <test-docs-path>/learned-checks.md "<component>" "<the check that would have caught it>" "<the escape that taught it>"
```
If the **"why not caught" category recurs for that component** (≥2 escapes), also record it as a failure-mode profile so future runs on that component are forced to address it (the Learned-risk gate):
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/qa-knowledge.sh" add <test-docs-path>/qa-knowledge.md "<component>" "<recurring risk/category>" "<required technique/check>" "<freq>" "<escape id>"
```
A recurring killer item that proved its worth (caught bugs across runs) is also worth adding, not only post-GO escapes. Step 5 pulls both stores back in automatically. Lightweight: a log line + the store rows + a memory note. Run the **`qa-learn`** skill once to seed both stores from the project's whole history, then periodically to re-rank.

Also **record the escape to the confidence ledger** — it resets that component's clean-GO streak, so the presence advice at step 1 honestly reflects that this task class just slipped:
```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/confidence.sh" record <test-docs-path>/qa-confidence.md "<component>" escape "<run id>"
```
