---
name: test-iteration
description: Runs a git branch through a full pre-merge QA cycle for Claude Code — project + Jira acceptance-criteria context, branch review, best-practices research, a right-sized test checklist, execution on the staging environment, and an evidence-gated go/no-go verdict (a clean GO is blocked until every acceptance criterion is backed by a raw observation, not a code-read or a mocked test). Use when a feature or branch needs real QA before merging.
argument-hint: "[git-branch]"
---

# Feature Test Iteration

**Branch:** `$ARGUMENTS` (if not provided, stop and ask for the branch).

Runs a git branch through a full pre-merge QA cycle and produces a fail-closed verdict (✅ GO / ⚠️ GO with deferrals / ⛔ NO-GO). Delegates review to `branch-review` and research to `qa-research`; uses bundled scripts for the deterministic git/deploy/report steps.

## Principles

- **Do everything yourself, API-first — through the product's real interfaces.** git, review, research, then **trigger the user's action through the real entry point**, preferring the API (script the call as a client); drive the UI by hand when the flow is UI-only. `tinker`/`repl`/`cli`/DB on **non-prod** are **supporting** — preconditions and reading state — **never the flow-driver**: reach for them only when the behaviour genuinely can't be triggered or *verified* via the API, and never to reconstruct the *whole flow* (an internal-service call is a proxy for the user, and can't close a user-facing AC). If an API call can prove the claim, a REPL read doesn't substitute for it. **One hard boundary: never put a *file* on the server** (no `scp`/`docker cp`/deployed script/probe, not even read-only) — run the logic as a direct command. Turn to the user only at step 7, for a visual check, or for access you lack.
- **Never write to production; read it only with a grant.** All testing — test data, writes, flows that change state — runs on staging/non-prod. Production is read-only, and only when the user grants it in the run request ("read-only access to the prod DB"): read-only queries/GETs with filters and `LIMIT`, to observe real data a check needs — never test data, never a write, never an action that changes state there. Personal data read from prod (emails, phones, card/wallet details) is masked in every quote and artifact. Log the grant in the journal (`qa-bundle.sh log <run-state> "prod-read: granted — <user's words>"`) and put that line into every subagent spawn prompt. Without a grant, prod is off-limits and a behaviour only visible there is a `blocked` gap. A request that seems to require editing prod is a misread — stop and confirm.
- **Test to FALSIFY, not confirm — dangerous conditions and user journeys first.** Find how the change *loses/corrupts* data; don't re-confirm the dev's happy path (their green unit tests already do, on clean data). Lead with "how does this lose/corrupt the user's data?" and the dangerous conditions (stale cache, a concurrent action *in the window* between two steps, negative/boundary, compensation/retry mid-run, out-of-order/duplicate/partial-failure) **before** clean inputs. Organize checks by **user journey**, not by code concern — a checklist of "filters / type-mapping / clauses" tested the code, not the feature.
- **Know the expected answer independently — don't let the code be its own oracle.** An observation only tests something if you know what the result *should* be from a source that isn't the implementation. For any **computed / money / aggregated / state-transition** AC, derive the expected value **independently and before the run** (hand calc, spec formula, known invariant, reference impl, trusted historical) and record its source; the pass is "observation == independently-derived expected", not "a number came back and looks plausible". When the answer can't be pre-computed (search relevance, ML, complex transforms, non-deterministic order), assert a **metamorphic invariant** instead of an exact value. Full method + examples: [test-oracle.md](references/test-oracle.md).
- **Coverage is what you executed and observed — nothing else counts.** A pass needs a **quoted raw observation of that item's own claim** (`observed-data`/`api`/`log`). *Not* a pass: reasoning ("surely it self-heals", "B is just A"); a **proxy** (a mechanism observation under a scenario item); a green **mock** (`unit:mocked` proves the code agrees with itself, not that it works on real data); or validating only against **existing/historical** data — that tests the *consuming* half, not whether the user's action *produces* the right state across every store (the producing leg is `blocked` until run live). No assumed equivalence between flows; the sweep is "done" only when every enumerated flow is exhausted by execution. Unrun work is `blocked`/`not executed` and **surfaced** — never hidden, substituted, or self-downgraded. **Surfacing is not a resolution:** an approved check is *executed*, or it's `blocked` only after a documented real attempt — you never offer the user a "leave it uncovered, you decide" choice; if you lack access, ask for it to *finish* the check, not for permission to ship the gap. A `blocked`/unrun **critical-path or AC** item is a ⛔ NO-GO — never downgraded to a deferral (deferral is for a *minor defect* with a mitigation and a ticket, never a way to skip a check).
- **Gates over judgment.** The checklist is independently reviewed before anyone trusts it (6.5); exit criteria — including a non-overridable mandatory core — are locked before testing (6–7); the verdict is fail-closed and a **script** (`verify-report.sh`) blocks it if the report is incomplete. A discipline you can't pass without proof survives "the report looks done" pressure; a paragraph you're merely asked to honor does not.
- **The verifier is the weakest link — verify it too.** The independent subagents this skill leans on (6.5 review, 8.5 re-execution, 4.5 adversarial) are LLMs prone to silent omission, non-determinism, and over-correction. So **gate the verifier on a known-correct probe** (it must catch a planted gap / reproduce a known outcome before its verdict counts), **surface disagreement instead of averaging it**, and **filter claimed breaks through an actual red test run**. A second model is corroboration, not proof — only a runnable black-box check is proof. Why + how: [verifier-reliability.md](references/verifier-reliability.md).
- **Read the task's discussion before analysing it.** Before forming bug theories or designing checks, read the **Jira comments + PR review comments** — the dev's rationale and reviewers' findings often confirm/refute a theory before a run is spent. Applies to ad-hoc work too, not only step 1.
- **Don't read secrets, don't print them.** Never read `.env`/secret files; if a step needs a variable, ask the user. Never print a whole config, environment or container description: read the one key the check needs, and for a secret only whether it is set (a real run's config dump put a bot token into the session). A secret was shown (`SECRET-SHOWN` in an agent's reply, or your own output) → mask it in the artifact and tell the user right away which one to replace, without the value; it goes into the final message too.

## Subagent economy (every subagent this skill spawns: 1–2, 4.5, 6.5, 8, 8.5, 9, branch-review passes)

A subagent with no budget re-reads the repo, explores past the first answer, and returns a transcript instead of a result. Real runs show budgets written only in the prompt get ignored (a 25-call re-run took 66 turns, an executor 136), every spawn ran on the most expensive model, and each started at ~40k tokens of inherited tool schemas. So the budget, model and tool set live in **agent definitions shipped with the plugin**, where Claude Code enforces them:

| Step | Agent (`subagent_type`) | Model | Turn cap | Tools |
|---|---|---|---|---|
| 1–2 recon (task + code study) | `qa-skill:qa-recon` | session model | 60 | inherited (ticket MCP, gh, staging) |
| 4.5 adversarial | `qa-skill:qa-adversary` | session model | 60 | Bash, Read, Grep, Glob, Write |
| 6.5 completeness review | `qa-skill:qa-completeness-reviewer` | session model | 25 | Read, Grep, Glob (no CLAUDE.md) |
| 8 execution batch (a manifest > 8 items or > 1 journey, unless it's a scripted run — phase 2) | `qa-skill:qa-executor` | session model | 60 | inherited (needs the browser) |
| 8.5 blind re-execution | `qa-skill:qa-reexecutor` | sonnet | 25 | Bash, Read |
| 9 report + verdict | `qa-skill:qa-reporter` | session model | 40 | Bash, Read, Write, Edit, Grep, Glob |
| branch-review reviewer / scorer | `qa-skill:qa-diff-reviewer` / `qa-skill:qa-finding-scorer` | session / sonnet | 30 / 15 | read-only |

The agent file carries the rules and the reply contract, so the spawn prompt carries **only the inputs**: the diff/AC/manifest rows/commands it needs, the staging target, the bundle dir and the plugin root (`${CLAUDE_PLUGIN_ROOT}`, for `capture.sh` and references). Don't restate the rules — that's paid output on every spawn.

- **Manual (symlink) install:** the same agents are named without the prefix (`qa-adversary`, …). If neither name exists, spawn `general-purpose` with the `model` from the table and put the turn cap and reply contract from `agents/<name>.md` in the prompt.
- **A turn cap reached = a partial result, never a pass.** The leftover becomes a GAP / `blocked (not-run)`.
- **Raw outputs stay in the bundle** (`capture.sh`); replies quote proving lines and artifact ids, ≤ ~4 KB (executor ≤ ~6 KB).
- A project's `CLAUDE.md` may set other caps; pass them in the prompt — the agent's `maxTurns` is the ceiling.

**Cost is the operator's, not the task's.** When the reporter finishes with a verdict, a hook runs `run-cost.sh` (a `Stop` hook covers a report written without the reporter; the main session repeats it with `--once`, phase 3), which prices the iteration from the transcripts — main session and every subagent — into a personal ledger outside the project (`~/.qa-skill/cost-ledger.md`). The user sees it on the second line of every message that announces a verdict, right under the verdict; a changed verdict shows the round's total. Cost never goes into the report, a ticket comment or a PR.

## Time budget (light ≤ 15 min · normal ≤ 30 · complex ≤ 40)

The user's limit, from invocation to verdict: **15 minutes for a light task** (≤ 8 items in one journey — the size the main session runs itself, no executor batches), **30 for a normal one**, **40 for a complex one** (> 40 items or several services). Name the tier in one line at the freeze. Real runs took 85–104 minutes when work that could run in parallel ran in a line. So:
- **Light (≤ 15):** recon, research and review in parallel (≤ 5 min); the items run in the main session (≤ 7 min); the reporter (≤ 3 min) — it isn't optional: a light run has the same report, JSON sidecars and gates. The adversary still runs for any money/state/logic change (step 4.5) — in parallel with checklist drafting, never in a line before it.
- **Normal / complex — phase 1 ≤ 12 min:** recon, research and review start in the same turn; the adversary starts the moment the brief lands and has 10 minutes; the checklist is drafted while the adversary runs.
- **Phase 2 ≤ 15–20 min:** batches sized for ~10 minutes run up to 4 at once (2 on a shared stand, counted over all runs by `stand-queue.sh` — phase 2); each batch's blind re-run starts when the batch returns.
- **Phase 3 ≤ 6 min:** the reporter.
- **Parallel unless blocked.** Everything that doesn't need another step's result runs at the same time; only a real dependency makes a step wait — and it waits only for what it needs:

  | Step | Waits for | Runs alongside |
  |---|---|---|
  | recon (1–2), research (3), review (4) | nothing — same turn | each other |
  | adversary (4.5) | the brief's AC + staging | checklist drafting |
  | checklist draft (5–6) | the brief | the adversary; its attacks are folded in when they land |
  | completeness review (6.5) | the draft | — |
  | freeze (7) | 6.5 | — |
  | executor batches (8) | the freeze | each other (up to 4; 2 on a shared stand); a batch changing shared settings waits for the others |
  | blind re-run (8.5) of a batch | that batch | the remaining batches |
  | closing build check (8.6) | all batches + their re-runs | — |
  | reporter (9) | the closing build check | — |
- Waiting on something serial that could have run in parallel is a budget leak — fix the order, not the scope: every item still runs. When the manifest is too big for the budget even in parallel (a re-test round of 150+ items), say the expected duration in one line at the freeze, so the user knows before it starts.
- The cost ledger records each run's duration (`run-cost.sh`), so the budget is checked against data.

## Context hygiene (one task per session; the run never stops for the user; raw output in the bundle)

Every turn re-sends the whole session, so cost grows with *turns × context*, not with the work done. Real runs that carried two tasks and four rounds in one session averaged ~480k context per turn — most of it stale screenshots and outputs from finished phases. The user hands over the task once; the skill carries it to the verdict on its own. One exception: the main criterion already fails before the stand is touched (phase 1, `KEY-CHECK: fail`) — then it asks once whether to go on. It never asks the user to run a command (`/clear` or a re-invocation) — the model can't run `/clear`, so such a stop only stalls the run. Fresh context comes from agents instead:

- **No self-scheduled wakeups.** Don't use `ScheduleWakeup`, `CronCreate` or `/loop` to wait for your own agents — Claude Code re-invokes the session when a background agent finishes. A scheduled prompt belongs to the project, not the session: in a real project a wakeup set by one task's session fired into another task's session and pulled it onto the first task. A prompt that names another task (`continue PAY-xxxx …`) is not yours — don't act on it; say in one line that it belongs to another session.
- **One task per session.** A different task key (or branch) is never started in a session that ran another — finish the current one first. Only the user can queue several tasks in one session: each gets its own bundle through `init`, its own agents and its own verdict, and every agent prompt names its task first (the cost is split between the tasks by that).
- **Checkpoint at:** (a) the step-7 freeze; (b) every verdict (step 9); (c) any long wait (dev fix, provider callback, access request).
- **At a checkpoint:** rewrite the journal's `## Resume here` (round · next step · what it waits on) and make sure `## Left on stand` is current — so the run survives a context compaction or a new session. Then **carry on in the same turn**: (a) → step 8; (b) → the next round, or the end of the run. Only (c) ends the turn, with one line saying what the run waits on; when the user next writes (or the run is started again), continue from the journal. No instructions to the user at any checkpoint.
- **The user stops the run** ("stop", "don't go on", "report it and leave it") → stop your agents, then write `## Resume here` (what's done, what it waits on) and bring `## Left on stand` up to date, name in your reply what still sits on the stand (the branch under test included), and run `qa-bundle.sh state set "$state" stopped="<their words>"`. The `Stop` hook then records what the run cost; without hooks, run `run-cost.sh record "$state" --once`. It isn't a verdict: say what wasn't checked. The status stays, so the run goes on later from the same step — set the status you continue with (`status=planning`, `status=running`) and the mark is gone; a new commit since → recon refreshes the brief and items already run are run again on it.
- **Heavy phases start fresh in an agent.** Steps 1–2 (reading the task and the code) run in `qa-skill:qa-recon`; the main session plans from its brief. Step 9 (report + gates + verdict) runs in `qa-skill:qa-reporter`, which reads the bundle from zero; step 8 runs in `qa-skill:qa-executor` batches for a manifest above 8 items or one journey (exception: a scripted run, phase 2). The main session keeps only their short replies.
- **Raw output goes to the bundle, not into the session.** Any command whose output can be long (API calls, log/DB queries, page dumps) runs through `capture.sh` — the full output is saved as an artifact and registered in `artifacts.json`, only the lines you need are printed; cite it in `report.json` by `artifactRef`, quote the proving line as `rawQuote`:
  ```bash
  "${CLAUDE_PLUGIN_ROOT}/scripts/capture.sh" "$bundle_dir" api-R1-7 --kind api --grep '"status"|"balance"' -- bash -c 'curl -s … '
  ```
  `--grep` (or `--head N`) picks what's printed; the evidence stays whole on disk. In the browser, read state with a targeted `javascript_tool`/`find` extraction, not a full-page text dump or a screenshot; take a screenshot only when the check is visual, and save it under `artifacts/screenshots/`. Subagents follow the same rule.
- **Every script of yours that talks to the stand, and every command that reads its logs, gets a time limit:** `capture.sh … --timeout <seconds>` — 60 for a log, about twice the expected time for a script (the partial output is kept, exit 124). Try a new parallel script with one subject first. Read a log from its end by size (`tail -c 20000000 <file> | …`), not by lines and not through a process of the app: records can be huge. Don't chain such a command with others that don't need it, or send it together with other calls the first time — they all wait for it. Why: in one real run a log script hung for 90 seconds; in another a script of parallel requests hung and held the run for six and a half minutes.
- **Resume reads the packet, not the past:** every session starts from `qa-bundle.sh resume` (see *Start*) and opens the manifest/report only for the items the next step touches. Don't re-read references or past outputs the next step doesn't need.

## Start — which phase you're in

Each task has its own run-state, so several runs — one per session — can work in one project at once. Find this task's:
```bash
state="$("${CLAUDE_PLUGIN_ROOT}/scripts/qa-bundle.sh" state-path "${CLAUDE_PROJECT_DIR:-.}" "<task-id-or-branch>")"   # .claude/qa-runs/<task>.json
"${CLAUDE_PLUGIN_ROOT}/scripts/qa-bundle.sh" resume "$state"
```
Use the task key from the invocation (a ticket URL → its key); invoked without one, list the runs (`qa-bundle.sh runs "${CLAUDE_PROJECT_DIR:-.}"`) and take the one unfinished run, or ask which task when there are several. `RESUME-NONE` = a fresh run → phase 1, step 1. `status planning` = the checklist isn't frozen yet → continue phase 1; `status verdict` = the round is closed → a new request starts the next round: `qa-bundle.sh next-round "$state"` (step 10). Otherwise it's a **continuing run**: the packet prints the round, the bundle paths, `## Resume here` and `## Left on stand`. Continue from the recorded step — don't redo approved steps or re-ask answered questions; grep the journal's log for an answer you need, don't read it whole. Say in one line where you're picking up. Never read or write another task's run-state.

**Shared working copy.** Other sessions may be running other tasks in this checkout right now. Never `git checkout`/`switch`/`pull`/`reset`/`stash` in it — that moves the code under them. `git fetch` is fine. Read this task's code in its own detached worktree (the recon agent creates it; `qa-bundle.sh worktree <repo> <task> <commit>` prints `WORKTREE: <path>`). To run tests on this branch **together with another one** (a related task, the current shared branch), don't type `git merge`: the merge gate blocks it while the run is open. `qa-bundle.sh scratch-merge <repo> <task> <commit> <branch>…` merges them in a throwaway worktree and prints its path; the result is for tests only, never pushed. Tests run in a container that sees only the project folder → prefix the command (and the later `worktree-remove`) with `QA_WORKTREES=<a git-ignored folder inside the project>`.

**After every deploy or restart you make — in any phase, and when you put the branch back mid-run — open the stand's surfaces before going on.** One cheap request through `capture.sh` to each thing people use there: a public page or API read, the admin panel's login page, one signed-in read, and the app and worker logs since the deploy for fatal errors. Include the parts this change doesn't touch: a shared stand serves other people. A 5xx or a fatal error → repair the stand first (often a restart: the app server came up before its packages were installed), tell the user in one line what was down and for how long, then repeat the check. A right commit or a green health check doesn't replace it. Why: on a real shared stand the build check passed while the admin panel answered 500 for 13 minutes.

## Steps — three phases, one file each

The steps live in the phase files, in this skill's own folder: `${CLAUDE_PLUGIN_ROOT}/skills/test-iteration/references/` (not the plugin root's `references/`; installed by symlink → `references/` next to this file). **`Read` the phase file when you enter the phase** and only that one — a session running step 8 never needs the planning prose.

| Phase | Steps | File | Ends at |
|---|---|---|---|
| 1 · plan | 1 context + prior tests · 2 branch + diff · 3–4 review + research · 4.5 adversarial · 4.7 interview · 5 triage · 6 checklist + exit criteria · 6.5 completeness review · 7 freeze (approval only on request) | [phase-1-plan.md](references/phase-1-plan.md) | checkpoint (a) |
| 2 · run | 8 staging run · 8.5 blind re-execution · 8.6 closing build check | [phase-2-run.md](references/phase-2-run.md) | the report |
| 3 · verdict | 9 report + fail-closed verdict · 10 re-test loop · 11 Jira summary · 12 learn from escapes | [phase-3-verdict.md](references/phase-3-verdict.md) | checkpoint (b) |

Each phase file lists the references to open at each of its steps. A re-test round (step 10) opens its own bundle, goes through phase 1 for the fix only, then phases 2 and 3 on the bumped build.
