# qa_skill

**Pre-merge QA for Claude Code that won't rubber-stamp green tests.**

You know the one: the AI writes the tests, everything's green, coverage hits the ceiling — and prod still goes down. Coverage lies, mocks test themselves, and a green CI lulls you to sleep. qa_skill doesn't let that slide. It runs a branch through a full QA cycle and **holds the gate**: a clean GO is blocked until every acceptance criterion is backed by a *raw observation* — not a code-read, not a mocked test. And it won't let the merge through while the gates are red.

![Claude Code](https://img.shields.io/badge/Claude%20Code-plugin-d97757)
![version](https://img.shields.io/badge/version-2.28.0-blue)
![license](https://img.shields.io/badge/license-MIT-green)
![tests](https://img.shields.io/badge/scripts-self--tested-success)

<!-- Demo GIF: from the repo root run `vhs docs/demo.tape` to record docs/demo.gif (the merge-gate hook blocking a bad merge, then allowing it once the gates are green), then uncomment the line below. The .tape drives the real hook via docs/demo/merge-gate-demo.sh — nothing staged. -->
<!-- ![qa_skill demo: the merge-gate hook blocks a merge while the QA gates are red, then allows it once they're green](docs/demo.gif) -->

### Why qa_skill?

Most AI QA assistants do one thing — generate *more* tests. That's the cheap part of the job, and it's exactly what AI commoditizes. The value was never in the count of tests; it's in whether they actually catch bugs. This skill is built the other way around: not "crank out cases" but "prove the feature works" — with the discipline a naive generator skips.

### What it does

One command gives Claude Code the discipline of a senior QA: it pulls context from Jira (acceptance criteria), reviews the diff, researches the risks, builds a right-sized checklist, runs it on staging, and returns a go/no-go verdict — backed by raw observations, not "looks fine in the code". You keep writing code. The skill holds the line on quality.

```
branch → context (Jira AC) → review + research + adversarial break-it → checklist
       → staging run → evidence-gate → GO / NO-GO
                             │
                             └─ merge-gate hook: blocks the merge while gates are red
```

It runs on a **bare Claude Code install** — no plugins required. Richer tools (a specialized review plugin, Exa, a Jira MCP) are optional upgrades, never hard dependencies.

### Install

**skills CLI** (one line, works across Claude Code, Cursor, Codex, Gemini and 50+ agents):

```
npx skills add AleksandrGarnov/qa_skill
```

**Or as a Claude Code plugin** (version-tracked, auto-updates):

```
/plugin marketplace add AleksandrGarnov/qa_skill
/plugin install qa-skill@qa-suite
```

Cross-platform (macOS/Linux/Windows). Full options (manual symlink, per-project) in [Installation](#installation).

## Skills

| Skill | What it does |
|-------|------------|
| `test-iteration` | Orchestrates a full pre-merge QA cycle for a branch: context from CLAUDE.md (incl. the test-docs path) **+ Jira acceptance criteria** + **prior-test check** (if the task was tested before, start from the old bug doc) → deterministic diff → `branch-review` + `qa-research` (in parallel) → **adversarial break-it pass** (a subagent whose sole goal is to break the service; every landed attack becomes a checklist item with a reproducing test, nothing fixed) → **pre-test interview** (`qa-interview` — extract the oracle, rules, states, boundaries, and "done" bar from the author/PO; a critical unanswered question blocks GO) → triage anchored on the ACs (with code-derived checks + **test-design techniques** (equivalence partitioning + boundary value analysis, decision tables for condition combinations, state-transition coverage for lifecycles, use-case flows, and pairwise for multi-parameter features — each item tagged with its technique and gate-enforced) + blast-radius + **domain packs** + hotspots) → right-sized checklist (with per-item test-data preconditions) + measurable exit criteria (locked mandatory core) → **independent completeness review** → freeze (it doesn't wait for your approval unless you ask) → entry-checked staging run (every result tagged with its **evidence type**) → report with two-axis traceability (AC↔tests and changed-code↔tests), an **evidence-gate** (a runtime AC can't pass on code-read or a mocked unit test — a clean GO is blocked until every AC/critical-path pass quotes a raw observation **checked against an independently-derived expected**, not the implementation's own output; oracle-hard cases fall back to a metamorphic invariant), and a fail-closed GO / GO-with-deferrals / NO-GO verdict → re-test loop with round tracking. |
| `qa-interview` | Interrogates the author / PO / dev **before the checklist is built** (test-iteration step 4.7; also standalone) for the intent the ticket and code can't give — the exact **oracle** (what "correct" means + its source), business **rules**, valid/forbidden **state transitions**, real **boundaries** (is null ≠ 0?), the worst-case **failure**, what's **out of scope**, and the **"done"** bar. Reuses grill-me's engine (recon-first, ≤5 consequence-framed questions/round with a recommended default, fork + testability gates) with an ambiguity score to know when to stop. Each answer folds into the manifest (oracle → `Expected source`, rules/states/boundaries → tagged items + `## Technique coverage`, "done" → exit criteria); a **critical question left unanswered becomes a `blocked` critical item + a PO question, so a clean GO is impossible** — the feature can't be tested deep on guesses. |
| `branch-review` | Standalone: runs the project's own linter / type-checker (and its test suite only when the DB target is provably isolated) as a cheap first pass, then code review + a separate security pass on a branch's diff, returning deduplicated, risk-ranked findings — each labelled `confirmed` (with what proved it) or `suspected`, confirmed defects carrying an ISTQB severity, high-risk areas flagged as `hotspot:` for the QA cycle to up-weight. Reads the changed files' history (prior fixes, review comments on earlier PRs touching them) as reviewer context, and has an independent scorer grade `suspected` findings 0–100 — below 75 they move to low-confidence notes, never silently dropped. Can hand high-risk suspicions to an installed repro skill (e.g. `qa-bug-hunter`) for confirmation. |
| `qa-research` | Standalone: researches current, sourced best practices for a branch's changes and turns them into **evidence-checkable** checks (each with an observable signal + evidence type, so it slots into the evidence-gate). |
| `jira-context` | Standalone: resolves the Jira issue key for a branch and pulls the ticket's essence — summary, acceptance criteria (each tagged `runtime`/`static` for the evidence-gate), and (for bugs) reproduction steps — as a structured context block. Degrades to manual paste when the Atlassian MCP is absent. |
| `qa-learn` | Builds the project's **QA learning stores from the whole corpus of prior documents** — mines every past report (found bugs per component + severity), the escaped-defects log (per-component "why not caught" categories), and verdict history, then (after you approve) curates the signal into **reusable learned-checks** *and* a **per-component failure-mode knowledge base** (`qa-knowledge.md`) that biases future technique selection and is enforced by the Learned-risk gate. In-context curation, no model. Run once to seed from history, re-run to re-rank. Supersedes the old one-shot backfill. |
| `autotest-bridge` | Turns the **stable, passing checks of a finished QA run** into runnable **black-box acceptance tests** in a separate test repo (API / browser against staging, in that repo's own style). Candidates are computed, not chosen (`autotest-candidates.sh`: passed on a runtime observation, never flaky; fail-then-pass = regression test). Each check is classified `yes` / `partial` / `no` (closed set of reasons + the manual check that replaces it); the existing suite's impact is recorded (will-break / may-break / safe). **Every written test is proven on staging — green, and red** (a sabotaged response, a rejected input, or a broken expectation) — and `verify-autotests.sh` fails closed otherwise. Never edits the app repo; commit/push to the test repo only on explicit yes. |

Each skill is independently invocable; `test-iteration` composes the others.

### Tool-agnostic with fallbacks

Skills prefer richer tools but always end on something that works on a **bare Claude Code install** — no plugin silently no-ops:

- **Code / security review:** an installed specialized review/security plugin (discovered by capability, not a hard-coded name) → built-in `/code-review` / `/security-review` → a `general-purpose` subagent acting as reviewer/auditor (always available).
- **Research:** Exa MCP → `context7` → built-in `WebSearch` → only if truly nothing exists, a clear "research skipped" note.
- **Jira context:** a Jira MCP (the get-issue tool is discovered by capability — official `getJiraIssue`, community `jira_get_issue`, or any namespace) → if absent or the key can't be resolved, ask the user to paste the ticket text. The ticket is never invented; missing acceptance criteria are flagged, not guessed.

### Bundled scripts (determinism)

Deterministic, security-sensitive steps run as scripts, not as model improvisation (invoked via `${CLAUDE_PLUGIN_ROOT}/scripts/`):

- `branch-diff.sh <branch> [base]` — fetch, checkout, resolve base, print diff stat + changed files, **plus a `scale:` summary** (files, ±lines, behaviour-surface count) so the checklist is right-sized to the change's magnitude, not to habit. Read-only against history (never merges/pushes/resets).
- `blast-radius.sh <branch> [base]` — lists the **callers of each changed symbol** (reverse-dependencies) so the change's blast radius surfaces as **regression** items. Advisory (not a gate); afferent coupling = risk. Portable recursive grep, excludes tests/vendored code.
- `test-smells.sh <file>...` — lexical **test-smell hints** over the changed test files (non-test files ignored): `focused` (`.only`), `skipped`, `sleepy` (fixed waits), `nondeterministic` (wall-clock / random), `unawaited-assert` (`expect(…).resolves` without `await`), `no-assertion` (Python `test_*` / JS `it()` with no assert). A `branch-review` step-1.5 signal — heuristics to read, never findings by themselves; exits 0.
- `verify-deploy.sh <version-url>|- <commit> [--bundle … --phase start|end --round R1]` — confirms **this branch's commit is the one deployed to staging**, before the first item and again after the last, so a verdict can't be based on the wrong build or on two builds. Without a version endpoint it compares any build id you can read (`--build`, `--how`). `--image <id>` also ties the round to the container image, so a rebuild with another runtime or settings on the same commit counts as another build.
- `auth-probe.sh <bundle-dir> --role R --round R1 --url … --header-env VAR` — proves a **login really works** before the run: the same protected endpoint must refuse an anonymous call and allow the authorized one. Header values go to curl through stdin; only status codes are printed and recorded.
- `verify-stand.sh <run-state>` — the **stand gate**: one build from start to end (a mid-run deploy needs the affected items re-run), every `authRole` in the manifest proven, both checked before the evidence they vouch for was captured (base-build comparisons marked by `capture.sh --base` aside), and no role whose passing API answers are all 4xx without proof the login was alive. Reads the records above (`gates/stand.json`, written through `stand-record.sh`); the merge-gate hook runs it when the run-state declares `stand`. With `--before-report` it checks the build, the logins and the order while there is no report yet, and names the items to re-run (`capture.sh` warns earlier still, with `NOT PROVEN YET`).
- `jira-key.sh <branch> [base]` — resolves the **Jira issue key** for a branch deterministically (official format `[A-Z][A-Z]+-[0-9]+`), in priority order branch name → PR title → non-merge commits. Read-only against git/`gh`; never writes to Jira. Returns `NONE` instead of guessing when no key is found.
- `prior-tests.sh <docs-dir> <key> [extra-id]` — lists prior test reports/checklists for a task (filename or content match) so a re-test starts from existing findings instead of from scratch. Read-only. Prints `PRIOR-DOCS`, `NONE`, or `DOCS-PATH-MISSING`.
- `verify-report.sh <report.md>` — structural completeness gate for a filled report: fails closed if any item's execution record (`how run` / result / evidence / raw output) or the `Prior-test basis` line is blank or a placeholder, or if any found bug lacks exact repro steps, a `Fingerprint` (component · symbol · root cause — how a re-test matches it and flags a broken fix as `regressed`), or a known `Repro provenance` (`executed` / `derived` / `script only`). Run before the verdict. Checks structure, not truthfulness. **Section/label anchors are EN + RU by default and env-configurable** (`QA_RE_RESULTS`, `QA_RE_PRIOR`, `QA_RE_VERDICT`, `QA_RE_FINGERPRINT`, `QA_RE_PROVENANCE`, …) so a localized report (e.g. `## Результаты по чек-листу` / `**Вердикт:**`) isn't false-blocked.
- `verify-coverage.sh <manifest> <report>` (`--checklist <manifest>` before the freeze: journeys, expected sources and techniques only) — set-diff against the approved, frozen checklist manifest: fails if any approved item is missing a result row or carries anything other than a **terminal bucket** (`pass`/`fail`/`blocked`/`flaky`/`N/A` — a whitelist, so a disguised skip like `skipped`/`deferred` can't pass as done), any item isn't rooted in a defined user journey (a code-built checklist), any item's **`Expected source` is empty or names the implementation itself** (the oracle rule — a green observation checked against the code's own output proves nothing), or any item's **`Technique` is empty or not a recognized test-design technique** (the test-design rule — `equivalence`/`boundary`/`decision-table`/`state-transition`/`use-case`/`pairwise`/`error-guessing`/`classification-tree`/`exploratory`/`n/a — <reason>`, so "tested a few values/combos" can't pass for coverage; whether the *right* technique was chosen is checked at the independent review). It also enforces **technique-as-quota**: when an **enumerable** technique (`decision-table`/`state-transition`/`pairwise`/`boundary`) is used, the manifest's `## Technique coverage` section must carry a **numeric** claim for it (N rules / V+I transitions / N cases / N classes) — so a complex space can't collapse to one check (the number's arithmetic is checked at the review).
- `changed-surfaces.sh <branch> [base]` — enumerates the **changed behaviour-surfaces** of a diff (a changed non-noise file, or `file::function` where git names the hunk), filtering docs/tests/generated/lockfiles. Migration files count as surfaces, and a diff touching what the app boots from (migrations, Dockerfile/compose, dependency manifests/lockfiles, `config/`, deploy/k8s/helm, `.env` examples) adds one `@runtime::cold-start` surface that must map to a cold-start smoke item. Deterministic (git's own diff + hunk context, no bespoke parser). This is the input to the Test-Gap gate — the list a large change can't quietly shrink.
- `verify-gap.sh <manifest> <surfaces-file>` — the **Test-Gap coverage gate**: fails closed if any changed surface has **no row** in the manifest's `## Changed-surface coverage` table (unmapped) or a row with **no covering item and no reasoned N/A**. This is what stops "2000 lines of change, 5 checks" — coverage scales with the diff, not with the agent's mood. Structural (a surface maps to an item); whether the item *truly exercises* it is the step-6.5 review's call. Grounded in Test-Gap Analysis and patch/diff coverage.
- `doc-files.sh <docs-dir>` — the documents of a test-docs folder, for the scripts that search it (`prior-tests.sh`, `qa-harvest.sh`, `learned-checks.sh scan`): Markdown inside `runs/`, every format elsewhere, never `artifacts/`.
- `verify-context.sh <manifest>` — the **system input-guidelines gate**: fails closed unless the manifest's `## Context` carries the *fetched* PR+Jira discussion (read the comments), a `prior-tests` basis (`FRESH`/`RE-TEST` — re-tests build on old runs), Exa research, and the **adversarial break-it pass** (step 4.5 — attacks dispositioned, or `no attacks landed` after a real pass). Makes the front-loaded steps non-skippable.
- `verify-code-refs.sh <text-file> <worktree> [repo]` — every `path.ext:line` in a recon brief or an executor batch prompt must resolve in the task's worktree (bare file names by search, `vendor/` from the repo). `PATHS-OK`, or the `BAD-REF`s to fix before the text reaches an agent.
- `harness-notes.sh add|show <file> …` — **harness notes**: what runs had to find out to drive the project's stand (an executor's `prompt-gap:` — a required field, which container runs what). The main session stores each gap in `<test-docs>/qa-harness.md` (de-duplicated); every executor batch prompt and the recon brief start from it, so the next task doesn't pay for the same digging.
- `learned-checks.sh add|list|match <file> …` — the **feedback loop**: a growing, project-level store of checks distilled from real outcomes (escaped defects, recurring killer items). Step 12 appends; step 5 pulls the rows matching the changed components back into the checklist, so a check that caught a bug re-enters future runs. Plain markdown + grep — in-context learning, not model training.
- `stand-queue.sh` — one queue per stand for the check batches of all QA runs on the machine, in any project: a hook holds a batch's first command until a place is free (2 batches + 1 blind re-run on a shared stand; 3 + 1 while the run is alone on that server). Runs meet only on the same server (`standAddress=<ip>` in the run-state); a run without an address waits for all. A run that holds no place and has waited 3 minutes gets one extra place per server; a batch marked `STAND: none` in its prompt (CI, production reads) doesn't queue. A `standQueue` name of its own doesn't hide a run from others on the same address. `stand-queue.sh status` shows who works, who waits and how fast the stand answers.
- `learned-checks.sh harvest|match-surfaces` — the automatic half of that loop: after every round the Stop hook saves the report's bugs to the project's `found-bugs.md`, and the next run that touches the same files gets them into its checklist.
- `qa-harvest.sh bugs|escapes|verdicts|summary <docs-dir>` — the **corpus miner** behind `qa-learn`: deterministically extracts, from all prior QA documents, every found bug (component via the `[Feature]` tag + severity), every escaped defect (component + "why not caught" category), and verdicts — and a per-component digest ranked by frequency. Grep/awk, no model.
- `qa-knowledge.sh add|list|match|match-surfaces <file> …` — the **failure-mode knowledge base** (each row carries **code paths** — comma-separated patterns tying the human-named component to the files a change touches; `match-surfaces` and the merge gate match changed files against them): per-component recurring-risk profiles (the risk category that keeps recurring + the technique a future run must apply). `qa-learn` writes it from the harvest; step 1 recalls it, step 5 biases technique selection, and `verify-learned.sh` enforces it.
- `verify-learned.sh <manifest> <knowledge> <surfaces>` — the **Learned-risk gate**: for each changed component (from `changed-surfaces.sh`) that has a known recurring risk in `qa-knowledge.md`, the manifest's `## Learned risks` section must address it (an item/technique) or dismiss it with a reasoned `N/A`. Fails closed otherwise — a class of bug the corpus already taught us can't silently re-ship. Structural; the technique's adequacy is the step-6.5 review's call.
- `qa-bundle.sh init|next-round|paths|state validate|resume …` — the **run bundle**: `init` creates the per-run folder and the task's run-state (`status: planning`; `state set <run-state> key=value` updates it); `next-round <run-state>` opens the next round in a bundle of its own and carries the checklist over; both keep QA files out of git (adds the docs dir, `.claude/qa-runs/` and `.claude/qa-run.json` to the repo's local `.git/info/exclude` — never `.gitignore`, never pushed), (manifest/report + JSON sidecars, `artifacts/`, seeded `journal.md`); `state-path <project> <task>` gives the task's run-state (`.claude/qa-runs/<task>.json` — one per task, so runs in several sessions share a project), `runs <project>` lists them, `worktree <repo> <task> <commit>` makes the task's private detached checkout for reading code (parallel runs never `checkout`/`pull` the shared copy), `scratch-merge <repo> <task> <commit> <branch>…` merges the task with other branches in a throwaway worktree to run tests on the result (the merge gate guards the push of it); `log <run-state> <text>` adds a journal line with the real UTC time; `resume <run-state>` prints the restart packet for a fresh session — run-state, bundle paths, the journal's `## Resume here` and `## Left on stand` (never the log), so a checkpointed run continues from a few KB of context instead of the whole previous session.
- `agent-timebox.sh` — PreToolUse hook: the adversary agent's 10 minutes.
- `agent-rm.sh` — PreToolUse hook: refuses a QA agent's `rm` with a variable, `$(…)` or a wildcard, which would stop the agent until you answer a permission question.
- `verify-history.sh <run-state>` — the **history gate**: every past bug from `found-bugs.md` in the changed files is covered by an item or has a reasoned `N/A`, and a re-test carries over all items of the previous round unless the user cut the scope. Prints `HISTORY-OK`.
- `verify-verdict.sh <run-state>` — the **verdict gate**: "GO with deferrals" needs a deferred minor defect of this PR with a mitigation and a ticket, or a non-critical blocked item with a mitigation, owner and date; a major defect of the PR is a NO-GO; bugs that exist without the PR, release steps and corrected expectations are recorded separately and don't lower the verdict; a corrected expectation needs proof from outside the PR; an error of unknown origin needs a record of how it was compared. The merge-gate hook runs it for runs started on 2.78.2 or later.
- `capture.sh <bundle-dir> <artifact-id> [--kind K] [--head N] [--grep RE] -- <cmd…>` — runs a command, keeps its **full** output as a bundle artifact (registered in `artifacts.json` for `artifactRef`), and prints only a short view (first N lines or the matching ones, long lines clipped). Evidence stays whole on disk while the session carries a few lines instead of a 50 KB response on every later turn. An existing artifact id is never overwritten. Saving an output made earlier (`cat result.out`) records when that file was written (`producedAt`), and the stand gate goes by that time. `--base <commit>` marks an output of a build without the change, taken for comparison: the stand gate doesn't date the round by it, and it can't carry a pass alone. `--timeout <seconds>` stops a hung command with everything it started (exit 124) and keeps what it printed. `--off-stand` marks an output that isn't from the stand (CI, git, production reads), so the stand gate doesn't compare its time with the closing build check.
- `verify-journal.sh <journal.md>` — the **run-journal gate**: the run's memory across sessions is usable — `## Resume here` names the round and next step, and every row in `## Left on stand` (data/flags the run created on staging) is `reverted` / `removed` / `kept: <reason>`. The merge-gate hook runs it when the run-state declares a `journal`; declared but missing blocks.
- `autotest-candidates.sh <manifest.json> <report.json>` — which items of a finished run may become acceptance tests: CANDIDATE when the latest round passed on `observed-data`/`api-response`/`log` and it was never flaky (a fail-then-pass item is a regression candidate); everything else EXCLUDED with the reason.
- `verify-autotests.sh <manifest.json> <report.json> <automation.json> <artifacts.json>` — the **automation gate**: every candidate decided (`yes`/`partial`/`no`); each written test has a green and a red staging run in the bundle (different artifacts) + `redKind`; each `no` has a reason from the closed set and a manual check; excluded items aren't automated; `suiteImpact` recorded with a fix for every will-break.
- `run-cost.sh record <run-state> [--once] | hook | owns … | list` — the **personal cost ledger**: when the reporter agent finishes with a verdict (the plugin's `SubagentStop` hook, so it can't be forgotten) it prices the iteration (main session + every subagent, since the task's previous row) from the Claude Code transcripts at API list prices and appends one row to `~/.qa-skill/cost-ledger.md` (override: `$QA_COST_LEDGER`). It lives outside the project, so cost never reaches a report, a ticket comment or a PR. Work after the verdict (a re-check, a changed verdict) gets its own row, and the line shows the round's total. On a subscription the $ is the API equivalent — read it as a trend. The first row for a task starts at the invocation that began that run.
- `confidence.sh record|streak|suggest|list <file> …` — the **trust metric**: a per-component ledger of clean GOs vs escapes. The *streak* (clean GOs in a row since the last escape) is the signal for **lowering human presence** on a task class — step 9 records a clean GO, step 12 records an escape (which resets the streak), step 1 reads `suggest` to offer a lower-presence run. Confidence lowers ceremony, never the safety floor — the merge-gate still enforces the gates. See [confidence-ledger.md](skills/test-iteration/references/confidence-ledger.md).
- `verify-sidecars.sh <manifest.md> <manifest.json> <report.md> <report.json>` — **md↔json consistency gate**: the markdown gates (context/report/coverage) and the JSON evidence gate each read a *different* file, so this cross-checks that the item IDs match across the two accountings — neither half can pass on a picture the other doesn't share. Structural (same IDs), not semantic.
- `finalize-gate.sh` — the **PreToolUse hook handler** (see below); `--check <run-state>` runs one run's gates by hand (green gates with a NO-GO verdict say "don't merge").
- `verify-freeze.sh <run-state>` — the **freeze gate**: critical items and exit criteria are the ones frozen before the run; only the user's recorded words change them, and a critical pass needs evidence captured after the freeze. The merge-gate hook runs it for runs started on 2.80.0 or later.
- `run-finish.sh` — the **Stop hook handler** (see below).

All scripts have self-contained tests under `scripts/tests/` (no framework needed) — run them with `bash scripts/tests/run-all.sh`.

### Bounded subagents (`agents/`)

The subagents the cycle spawns ship as agent definitions, so Claude Code enforces their turn cap, model and tool set instead of a budget written in the prompt (measured: prompt-only budgets were exceeded 2–5×, every spawn ran on the most expensive model, each started at ~40k tokens of inherited tool schemas).

| Agent | Used by | Model | Turn cap | Tools |
|---|---|---|---|---|
| `qa-recon` | test-iteration 1–2 (main criterion first, then task + code study) | session | 60 | inherited |
| `qa-adversary` | test-iteration 4.5 | session | 60 | Bash, Read, Grep, Glob, Write |
| `qa-completeness-reviewer` | test-iteration 6.5 | session | 25 | Read, Grep, Glob |
| `qa-executor` | test-iteration 8 (manifests > 8 items or > 1 journey, browser items) | session | 60 | inherited |
| `qa-reexecutor` | test-iteration 8.5 | sonnet | 25 | Bash, Read |
| `qa-reporter` | test-iteration 9 | session | 40 | Bash, Read, Write, Edit, Grep, Glob |
| `qa-diff-reviewer` | branch-review (every tier: runs the installed review skill, or reviews itself) | session | 30 | Read, Grep, Glob, Bash, Skill |
| `qa-finding-scorer` | branch-review scorer | sonnet | 15 | Read, Grep, Glob |

Under the plugin they're `qa-skill:<name>`; a manual install links them under `<name>`; without either the skills fall back to `general-purpose` with the model and cap in the prompt.

### Merge-gate hook (hard enforcement — discloses a behavior change)

This plugin ships a **PreToolUse hook** (`hooks/hooks.json`) that fires before a branch-finalizing command (`git merge` / `git push` / `gh pr merge`) and **blocks it (exit 2)** while a QA run is active — from its first step, not only after the checklist is approved — but its gates aren't green (`CONTEXT-OK` + `REPORT-OK` + `COVERAGE-OK`, plus `GAP-OK` when a frozen `surfaces` list is present, `LEARNED-OK` when a `knowledge` base is present, and `SIDECARS-OK` + `EVIDENCE-OK` when JSON sidecars are present). This moves enforcement out of the agent's step list — a checklist item can't be skipped even if the agent skips running the gate. It is a **no-op unless a run-state exists** (`.claude/qa-runs/<task>.json`, one per task, or the legacy `.claude/qa-run.json` — written by `test-iteration` at approval) **and the command operates on that run's own branch**; with several runs it checks each, and any red run that guards the branch blocks — a push/merge of a *different* branch in the same working copy is allowed (the gate relaxes only when it can prove a different branch, never opening a bypass), so ordinary pushes outside a QA run, and work on unrelated branches, are never affected. Its command detection also covers `git -C <dir>`, `git -c k=v`, and `git --no-pager` forms, so the gate can't be sidestepped by a global git option. If your project merges via PR/CI rather than locally, retarget the matcher in `hooks/hooks.json` (documented in `scripts/finalize-gate.sh`). Pushing the task branch to its own name is always allowed: it lands nothing, and a deploy or CI may need it. The gate must be able to read the target in the command; when it can't, it blocks and names the form that passes.

A run of a task that is **already merged** into a shared branch blocks nothing: the run-state says so (`state set <run-state> merged=<branch>@<commit>`), and the hook checks that the commit is really there. The verdict is the same; a NO-GO says the code must be fixed or reverted before the release.

A second **PreToolUse** hook (`agent-timebox.sh`) holds the `qa-adversary` agent to 10 minutes: past that it refuses one call and tells the agent to clean up and reply. What it didn't get to goes into the checklist. No other agent and no session of yours is affected.

A third one (`agent-rm.sh`) refuses a QA agent's `rm` whose path is a variable, `$(…)` or a wildcard. Claude Code asks you to confirm such a removal in every permission mode, and an agent waits for the answer as long as it takes. The agent leaves its temporary files or writes the path out. Your own sessions and other agents aren't affected.

Another hook, **`SubagentStop`** on the `qa-reporter` agent, only keeps the books: it writes the round's cost to your personal ledger (`run-cost.sh hook`) and shows it to you. It never blocks anything.

The last hook, **`Stop`** (`run-finish.sh`), closes the round when the session ends its turn with a report that has a verdict, whoever wrote it (a stub doesn't count): if the gates are red it sends the session back **once per round** with what is missing; otherwise it records the cost. A run you stopped before a verdict gets its cost row too, marked `stopped`. A round you told to end at the first red result closes with a short NO-GO report; a verdict announced without any report is sent back once. It acts only in a session that runs `test-iteration` for that task, never while agents are working, and only for runs started on 2.78.2 or later.

A **NO-GO** verdict blocks the merge too, even when every gate is green: `git merge` of the branch, `gh pr merge` and a push into another branch. Pushing fixes to the branch and merging the base branch into it stay allowed. To merge a NO-GO anyway, do it yourself in your own terminal or on GitHub.

The local hook only covers a **local** merge. For teams that merge with the GitHub button or a CI job — or to close the "delete the run-state / merge outside the hook" gaps a local-only hook can't — run the same gates in CI as a required check: see [`examples/ci/qa-gate.yml`](examples/ci/qa-gate.yml). This repo's own scripts are covered by a [CI workflow](.github/workflows/tests.yml) that runs the shell suites and validates the manifests on every PR.

## Jira-driven QA

By default a QA cycle could only infer *what to test* from the diff and `CLAUDE.md` — which silently misses anything the change was supposed to do but didn't. `jira-context` closes that gap: tests are derived from the **acceptance criteria of the ticket behind the branch**, and the diff becomes the secondary source (what actually changed).

### How the ticket is found

`jira-key.sh` resolves the issue key deterministically — no guessing by the model:

1. **Branch name** (canonical, e.g. `feature/PROJ-123-add-login`)
2. **PR title** (via `gh`, if available)
3. **Non-merge commit messages**

The key must match the official Jira format `[A-Z][A-Z]+-[0-9]+` (two or more uppercase letters, a hyphen, digits). If a key appears in several places, the branch name wins. If none is found, the script returns `NONE` and the skill asks you for the ticket rather than inventing one.

### Where acceptance criteria come from

The ticket is fetched via the available Jira MCP (get-issue tool discovered by capability, any namespace), pulling only the fields QA needs (summary, type, description, priority, components, links). **Acceptance criteria are read from the `description`** — parsed for `Given/When/Then` blocks, checklists, or numbered "must" statements (with a soft fallback to a dedicated AC custom field or a Checklist app if the project uses one).

- **AC present** → each becomes a discrete, id'd, checkable item (`AC1`, `AC2`, …).
- **AC missing or partial** → flagged explicitly (`AC missing/inferred`). The skill does **not** silently invent coverage — missing criteria are a signal, not a license to guess.
- **AC implicit** (buried in prose) → reconstructed as declarative `Given/When/Then` plus edge/negative cases, each marked "inferred — confirm with PO".
- **Bug tickets** → steps to reproduce, expected, and actual are extracted too (and flagged if absent).

### What it changes downstream

Inside `test-iteration` the ACs drive the rest of the cycle: triage maps every AC to at least one check, exit criteria become **measurable and binary** (`count == 0`, `coverage == 100%`, with validation commands where machine-checkable), and the report carries an **AC ↔ tests ↔ defects traceability matrix** with two-way orphan detection (ACs with no test = coverage gaps; tests with no AC = unfounded). The verdict is derived **fail-closed** against those fixed criteria.

### Standalone use

`jira-context` is independently invocable when you only want the requirement context behind a branch:

```
/qa-skill:jira-context <git-branch>
```

The Atlassian MCP is **optional** — without it (or when no key resolves) the skill asks you to paste the ticket text. It is strictly read-only: it never writes to Jira.

## Installation

### Option A — skills CLI (recommended, cross-agent)

One command installs the skills for every Claude-compatible agent at once (Claude Code, Cursor, Codex, Gemini, and 50+ others):

```
npx skills add AleksandrGarnov/qa_skill
```

Add `-g` to install globally (all projects) and `-y` to skip prompts. Requires Node.js 18+. Start a new Claude Code session and the skills are picked up automatically — invoke with `/test-iteration <git-branch>`.

### Option B — Claude Code plugin marketplace (version-tracked)

Add the marketplace and install the plugin from inside Claude Code:

```
/plugin marketplace add AleksandrGarnov/qa_skill
/plugin install qa-skill@qa-suite
```

Claude Code fetches the plugin, tracks its version, and handles updates (`/plugin update qa-skill`). This works on macOS, Linux, and Windows — plugins are copied into the plugin cache, no shell script or symlink needed.

### Option C — manual symlink, all projects (macOS/Linux fallback)

Clone and symlink the skills into `~/.claude/skills/` and the bounded subagents into `~/.claude/agents/` with a single script:

```bash
git clone https://github.com/AleksandrGarnov/qa_skill.git
cd qa_skill
./install.sh
```

A later `git pull` in this folder updates the skills automatically (symlink, not a copy). Note: bash + symlinks — not for native Windows; use Option A or B there.

To remove the symlinks later, run `./uninstall.sh` from the same folder — it only unlinks entries that point back into this repo, leaving any same-named skill from another source untouched.

### Option D — per project (share with team via git)

Copy the skills you need into the project's repository and commit them. Note `test-iteration` composes `branch-review` and `qa-research` and uses the bundled `scripts/`, so copy all of them for the full cycle:

```bash
cp -r skills/test-iteration skills/branch-review skills/qa-research /path/to/project/.claude/skills/
cp -r scripts /path/to/project/.claude/skills/test-iteration/   # keep scripts reachable
cp agents/*.md /path/to/project/.claude/agents/                 # bounded subagents (optional)
```

> **Plugin vs manual install.** `${CLAUDE_PLUGIN_ROOT}` and cross-skill invocation are only guaranteed under the **plugin install (Option B)** or the **skills CLI (Option A)**. With a manual symlink/per-project copy (Options C/D) the skills fall back to running the equivalent git commands inline — they still work, just without the script-level determinism. Option A or B is recommended.

### Requirements / dependencies

For **full** functionality, **a specialized review plugin** (richer review), **Exa MCP** (richer research), and **a Jira MCP** (ticket context) are recommended. But nothing is hard-required: the skills always fall back to built-ins (`/code-review`, `/security-review`, `WebSearch`) and ultimately to a `general-purpose` subagent, and `jira-context` falls back to a manual ticket paste — so they run on a bare Claude Code install. The minimal baseline is Claude Code itself and access to a git branch.

## Usage

After installation, restart Claude Code and run:

```
/qa-skill:test-iteration <git-branch>
```

(With the skills CLI or a manual install — Options A/C/D — the skill is invoked as `/test-iteration <git-branch>`, without the plugin namespace.)

The skill reads the test environment from the project's `CLAUDE.md`/`README`, or asks for it.

## Security & trust

Skills are code that runs locally with your privileges — review before installing, as you would any dependency.

What this skill does, so you can audit it:

- **Runs git commands** (`git fetch`, `git checkout`, `git status`, `git log`, diffs) against your repository.
- **Invokes review tools** — an installed specialized review/security plugin if present, otherwise the built-in `/code-review` and `/security-review`.
- **Spawns a `general-purpose` subagent** to independently review the *checklist itself* for completeness before you see it (step 6.5) — fresh context, given only the inputs, asked what's missing/unfounded.
- **Spawns an adversarial `general-purpose` subagent** (step 4.5) whose sole goal is to **break the running service** on staging — it attacks the change (data loss, concurrency-in-the-window, boundary, isolation bypass, …), reproduces every landed break as a runnable black-box test (API-first; Tinker/REPL only when the API can't verify it), and **fixes nothing**; each attack becomes a checklist item.
- **Sends bounded bursts of parallel requests to staging** when an adversarial attack targets a race, double-spend, idempotency key, or retry ([concurrency-techniques.md](skills/test-iteration/references/concurrency-techniques.md)): a sequential benchmark first, then bursts of 2–30 identical requests on a freshly-created subject, asserting on the resulting state. Client-side only — it never patches or slows the server to force an interleaving.
- **Treats its own LLM verifiers as the weakest link** ([verifier-reliability.md](skills/test-iteration/references/verifier-reliability.md)): the review (6.5), re-execution (8.5), and adversarial (4.5) subagents are **probe-gated on a known-correct control** (catch a planted gap / reproduce a known outcome before their verdict counts), **disagreement is surfaced instead of averaged**, and a claimed break is **discarded unless a reproducing test actually goes red** — guarding against LLM silent omission, non-determinism, and over-correction.
- **Fetches third-party content from the web** via Exa MCP (`mcp__exa__web_search_exa`, `mcp__exa__web_fetch_exa`) or the `context7`/`WebSearch` fallbacks, for best-practices research.
- **Reads a Jira ticket** (read-only) via the available Jira MCP (get-issue tool discovered by capability) to pull acceptance criteria and repro steps, when the branch resolves to an issue key. Falls back to asking you to paste the ticket.
- **Runs the approved checklist on a staging environment** (browser automation, API/status/log checks).
- **Optionally posts a QA summary comment** back to the ticket (`addCommentToJiraIssue`) as the final step — but only after showing you the exact text and getting your explicit "yes". Skipped silently if you decline or the MCP is absent.

What it does **not** do:

- No hardcoded secrets, internal URLs, tickets, or credentials.
- Never reads `.env` or secret files — if a step needs a variable, it asks you.
- **Never writes to production.** All testing runs on staging / non-prod. Production is read-only and only when you grant it in the run request ("read-only access to the prod DB") — then the run and its agents may read real data, never write or change state. Without a grant, prod is off-limits; if only prod is available, it stops and tells you.
- Does not push, merge, or modify your branch — it tests and reports; you decide.
- `jira-context` reads Jira tickets **read-only** — it never comments on, transitions, or otherwise writes to an issue, and `jira-key.sh` only inspects git/`gh`. The **only** write `test-iteration` can make is the optional final summary comment above, and only with your explicit per-run confirmation — it never transitions issues, edits fields, or writes without asking.

It does not declare a broad `allowed-tools: Bash(*)` and contains no dynamic-context (`!`) shell commands in its frontmatter.

---

> **About portability.** It is important to distinguish two things here:
> - **Security (stays as is):** the skills contain **no hardcoded secrets, internal test-environment URLs, tickets, credentials, or internal service names.** The project supplies the specifics itself from its own `CLAUDE.md`.
> - **Tool dependencies:** the `test-iteration` skill is **not fully tool-agnostic** — it is optimized for a specialized review plugin, Exa MCP, and a Jira MCP. These dependencies are **optional** and degrade through fallbacks (`/code-review`, `/security-review`, `context7`/`WebSearch`, and a manual ticket paste for Jira); unavailable steps are marked as skipped or downgraded, and the skill does not crash.
