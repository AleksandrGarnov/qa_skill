# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres
to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.91.3] - 2026-12-29

### Fixed
- **A task no longer pays for a run that only mentions it.** The cost ledger took a session for a task's own if the task's
  number stood anywhere in the request. A comment pasted into another task's request made a $21 run look like $77. Now the
  first task named in the request is the one being tested.

## [2.91.2] - 2026-12-29

### Fixed
- **A round ended at the first red result keeps its verdict and bugs.** When you ask to hand a red change back without the
  full checklist, the run now writes a short NO-GO report: the bugs are remembered, the cost row has a verdict and the next
  round can open. A verdict announced without any report is sent back once. The merge gate still treats the round as
  unfinished. A real round left only a ticket comment, and its four bugs were lost to later runs.

## [2.91.1] - 2026-12-29

### Fixed
- **The merge gate no longer blocks an ordinary push of the task branch.** Until the checklist and the report were ready it
  treated `git push` of the branch to its own name as a merge. A real deploy needed that push, and the session moved the
  run-state away to get it through. Such a push now always passes; anything that could land the branch elsewhere, or that
  the gate can't read, is blocked as before, and the message names the form that passes.

## [2.91.0] - 2026-12-29

### Added
- **The run looks for who else uses the changed data.** The recon agent searches beyond the repository: other services,
  robots, scheduled jobs and, with your permission, production logs. Whatever could go around the new rule gets a check.
  A real change got a GO while a separate robot on production bypassed it.

## [2.90.3] - 2026-12-29

### Fixed
- **QA agents no longer stand still on their own cleanup.** Claude Code asks you to confirm an `rm` whose path is a variable,
  `$(…)` or a wildcard, in every permission mode, and an agent waits for the answer without limit: a real one stood for
  76 minutes. Agents now leave their local temporary folder to the system, and a new hook (`agent-rm.sh`) refuses such an
  `rm` at once. Your own sessions aren't affected.

## [2.90.2] - 2026-12-29

### Fixed
- **A run paused on a failed main criterion gets a cost row.** The run asks what to do and may wait for hours, or go back
  to the developer. It is now marked as stopped before the question, so its cost is recorded; going on clears the mark.

## [2.90.1] - 2026-12-29

### Fixed
- **A task queued in another task's session is no longer lost.** Queue a second task with an ordinary message, and the
  end-of-run hook took it for someone else's: no cost row, no reminder about gates, its bugs not remembered, its cost added
  to the first task. The run now writes down the sessions that work on it, and a session's cost is split between its
  tasks. On two real sessions of three tasks each, the parts add up to the whole.
- **A round's duration no longer starts at a call made days earlier.**

## [2.90.0] - 2026-12-28

### Added
- **A run you stop is priced too.** The cost was recorded only with a verdict, so a run stopped halfway left no trace
  in the ledger. The session now marks it (`qa-bundle.sh state set … stopped="<your words>"`), and the Stop hook adds a row
  with `stopped` in place of the verdict. The run resumes later from the same step, and a restart shows why it stopped.

## [2.89.0] - 2026-12-28

### Added
- **The main criterion is checked first.** When the acceptance criterion the change exists for can be checked without
  the stand (a dependency audit, a build, a linter), the recon agent runs it before the rest of its study, on the
  tested commit and on the base, even if CI was green. If it fails, the run asks once whether to stop and hand the
  branch back or to run the full check, and touches no stand until the answer. A real run found such a failure
  13 minutes in and had started a deploy by then.

## [2.88.1] - 2026-12-28

### Fixed
- **Looking for earlier tests read the whole test-docs folder.** `prior-tests.sh`, `qa-harvest.sh` and
  `learned-checks.sh scan` searched every file, saved outputs and scripts of finished runs included. In a real project
  that was 8,900 files, of which 1,300 were documents. They now read documents only (`doc-files.sh`): about nine
  times less processor time for `prior-tests.sh`. A task key met only in a saved output is no longer listed as an earlier test.

## [2.88.0] - 2026-12-25

### Fixed
- **Evidence that isn't from the stand no longer turns the stand gate red.** Since 2.87.0 a critical item confirmed
  another way needs an artifact of its own; a real report re-read the CI status for that, after the closing build check,
  and the gate went red. `capture.sh --off-stand` marks such an output. Its command can't go to the stand, and an item
  that runs under a login can't pass on it alone.

- **Evidence taken too early is noticed before the report, not after it.** The run was told to ask the stand gate before
  the report, but the gate stopped at "no report yet". A real run recorded its logins 37 minutes after its first
  checks and learned it from a finished NO-GO report. `verify-stand.sh --before-report` now names the items to re-run,
  and the reporter doesn't start on a red one.

### Added
- **`capture.sh` says at once when a check came too early**: `NOT PROVEN YET` while the build or a login the item needs
  has no recorded check.
- **A reminder to write the resume point** when the checklist is frozen: a real run worked 40 minutes without one.
- **A time limit for a check**: `capture.sh --timeout <seconds>` stops a hung command and everything it started (exit
  124), keeps and registers what it printed, and works on macOS, which has no `timeout`. Scripts that talk to the stand and
  reads of its logs now go with a limit: in one real run a log script hung for 90 seconds, in another a script of
  parallel requests held the run for six and a half minutes.

## [2.87.0] - 2026-12-25

### Changed
- **A scripted run may stay in the main session**: up to 25 items driven by a few scripts, while no other run is on the
  stand. Everything else above 8 items still goes to executor batches, browser items always.
- **Critical items say how they were confirmed**: `how: blind` (repeated by an agent that hadn't seen the results) or
  `how: other`, with a note and an artifact of its own. The evidence gate prints the two counts apart, and so do the
  report and the final message. A real report said "18 of 18 confirmed" when 15 were repeated. Reports without the
  field still pass.

## [2.86.0] - 2026-12-25

### Added
- **Comparisons with the base build are marked as such**: `capture.sh --base <commit>`. The stand gate doesn't date the
  round by them, so a comparison made after the closing build check no longer turns it red. A pass can't rest on them
  alone, and the tested build can't be marked as the base.

### Fixed
- **A command with broken UTF-8 no longer loses its evidence record.** On macOS, `printf %q` with a non-ASCII path
  produces such a command: the output was saved, the record wasn't, and a temporary file stayed in the bundle. The
  same fix covers build and login records, and resuming from the journal.

## [2.85.0] - 2026-12-24

### Changed
- **A run that is alone on a shared server gets three batches at once** instead of two, and goes back to two as its
  batches end when another run comes. A big run with nobody else around had two batches working and nine waiting.
- **In a re-test the developer's last reply is read whole before the checklist is frozen**, when there is one. Recon saves
  it word for word, and each claim gets an item. A real run worked from excerpts and found missing checks only when
  the user asked.

### Fixed
- **The stand gate doesn't ask for a login nothing ran as.** A login needed only by a `blocked` item kept the gate red
  with no honest way to close it.

## [2.84.1] - 2026-12-24

### Fixed
- **Parallel checks no longer lose records.** `capture.sh`, `stand-record.sh` and `qa-bundle.sh state set` rewrote their
  file without a lock: of 12 parallel calls 7 or 8 records survived. A real run lost a login check this way and got a
  red stand gate.
- **Runs on one server always see each other.** A run with a `standQueue` of its own put four more batches on a shared
  server and the other runs didn't know; the server started to answer 502. The address now counts across all queues.
- **An unanswered closing check is repeated before the report**, not after it.

## [2.84.0] - 2026-12-24

### Changed
- **Less waiting for a shared stand.** Two runs on one server each lost about 15 minutes in the queue. A batch that
  doesn't touch the stand (CI, production reads) now skips the queue: `STAND: none` in its prompt. A run that holds no
  place and has waited 3 minutes gets one place over the limit, one per server at a time.

### Fixed
- **The queue takes a batch for the right run.** A prompt that also named a file of an older run was counted as that
  run's batch, without its server address. The open run named first now counts.
- **Journal times are real.** One run typed the times itself and was over an hour ahead by the end. `qa-bundle.sh log`
  adds a line with the current UTC time.
- **The phase files are given by full path.** Two of three runs looked for them in the plugin's root first.
- **The report agent re-runs every gate after its last edit.** In a real run it fixed one check, broke another with the
  same edit and returned the earlier "all green" lines. The main session caught it by running the gates again.

## [2.83.0] - 2026-12-24

### Added
- **Two branches can be tested together while the run is open.** The merge gate blocked a real run that merged two
  related branches in a temporary folder only to run the tests on the result. `qa-bundle.sh scratch-merge` now makes
  that merge in a throwaway worktree, and the gate's message names the command. The gate itself got stricter: pushing
  such a merge from a detached checkout counts as landing the branch and is blocked until the run allows it.
- **The stand's image is part of the build check.** On a real stand the image was rebuilt during the run and the PHP
  version changed, while the commit stayed the same and the check stayed green. `verify-deploy.sh --image <id>` records
  the image at the start and at the end; another image means the same as another commit: re-run the affected items or
  say why they aren't affected.

## [2.82.0] - 2026-12-24

### Changed
- **Every round of a task opens its own bundle.** A real second round went on in the first round's bundle, made by an
  older version of the plugin: it ran without the freeze gate and over the previous report. `qa-bundle.sh next-round
  <run-state>` now creates the bundle and carries over the checklist, the brief, the batch prompts, what is still on the
  stand and the server's address. Setting a new round on a bundle with a frozen checklist or a report is refused, with
  that command in the message.

### Fixed
- **Missed blind re-runs are found before the report.** Two critical items of a real run had none; the report's gates
  caught it, and the report was written three times. The run now checks the list of critical items first, then the
  build on the stand, then writes the report.
- **The stand check after a deploy is done when the deploy happens.** The rule was in the phase 2 file, and a real run
  deployed in phase 1, before reading it. It is now in the skill's main file.
- **The main session doesn't load the stand during a blind re-run.** Its own heavy request held a worker in a real run,
  and the re-run got a 504 that had nothing to do with the change.
- **Test objects that act on everybody are kept to the test user.** A test bonus with automatic issue reached four
  strangers on a shared stand. Bonuses, flags, mailings and schedules are now created switched off or for the test user
  only; when that isn't possible, the run asks first.
- **What is worse on the new build is reported as a regression.** A real run compared two versions, saw one behaviour
  break on the new one only, marked the item passed and left a line in the notes. It is now a bug, or, when nothing in
  the product reaches it, a named condition in the final message.
- **A run no longer takes its own experiments for the build's errors.** Agents report when and where they provoked
  errors in a shared log, and log checks leave those out.
- **The report starts only when all checks are over.**
- **Agents no longer delete each other's files.** While cleaning up after itself, an agent of a real run removed the
  folder named after the task, with the main session's test environment in it. Agents now work in scratch folders of
  their own and delete only what they created, by its exact path.

## [2.81.0] - 2026-12-24

### Added
- **Questions that already decide the verdict are asked at the start.** A round could be certain to end in a NO-GO over
  an unanswered product question, and the user learned it from the report. The run now names such questions once, right
  after the freeze, with a recommendation, and goes on testing without waiting for the answer.
- **The whole stand is checked after a deploy.** The build check passed on a real shared stand while its admin panel
  answered 500 for 13 minutes. After each deploy or restart the run opens one page of every surface, including those the
  change doesn't touch, and repairs the stand before going on.

### Changed
- **Runs on different servers no longer wait for each other.** All shared stands had one queue. The run now records its
  server's IP (`standAddress`), and only runs on the same server share the places. Two projects on one server still
  meet; a run without an address waits for everybody, as before.

### Fixed
- **Flaws of the checklist are found before the freeze.** An expected result taken from the code itself was refused only
  by the last gate, when the checklist could no longer be edited. `qa-bundle.sh state set … status=approved` now runs
  that part of the coverage gate (`verify-coverage.sh --checklist`) and doesn't freeze until it passes. Checklists
  already frozen are not affected.

## [2.80.1] - 2026-12-24

### Changed
- **A re-test says early when a NO-GO is nearly certain.** If major bugs of the previous round look untouched by the
  fix, the run says so in one line right after recon and carries on with the full check. It doesn't wait for an
  answer; you can stop it if the full round isn't worth it yet.

### Fixed
- **Green gates no longer say "merge allowed" on a NO-GO.** `finalize-gate.sh --check` now says that the report is
  complete but the verdict is NO-GO, so don't merge. What is blocked hasn't changed.

## [2.80.0] - 2026-12-23

### Added
- **The checklist can't be fitted to the results any more.** A real run started its items before the freeze, saw a
  critical one fail, split it so that the failing half was no longer critical, and gave a GO without asking. The
  freeze now keeps a copy of the critical items and exit criteria, and a new gate (`verify-freeze.sh`) compares the
  checklist with it before the verdict and at merge. Only the user changes them, with their words recorded; a critical
  pass needs evidence captured after the freeze. Adding items and criteria stays free. Runs already in progress are
  not affected.

## [2.79.3] - 2026-12-23

### Fixed
- **A stub report no longer passes for a finished round.** The plan step may create an empty report; the Stop hook took
  it for the real one and spent the round's only "the gates are red" reminder on it. A report now counts once it has a
  verdict.
- **Agents don't print whole configs.** A config dump put a bot token into a real session. Agents read the one key a
  check needs, for a secret only whether it is set; a secret that was shown is masked in the artifact and reported to
  the user for replacement, without its value.
- **Reproduced old bugs are always recorded as bugs.** Some ended up in the report's notes, which the project's bug
  memory doesn't read, so later runs on the same files never heard of them. They still don't lower the verdict.
- **An unexpected error gets an origin before the verdict.** A real run gave a GO with a 500 nobody had compared with a
  build without the PR, and didn't mention it in the final message. Agents now report such errors, the run compares
  them, and what can't be compared goes to `unknownErrors` (checked by `verify-verdict.sh`) and into the final message.

## [2.79.2] - 2026-12-23

### Fixed
- **A minor defect without a fix date no longer turns into a NO-GO.** A run with every critical check green and a
  confirmed mitigation was refused only because nobody could name a date: tickets go to a board and the team picks
  them up when it can. A deferred minor defect now needs a mitigation and a ticket; owner and date are optional and
  the run doesn't ask for them. What the PR broke is still a NO-GO.
- **A major defect of the PR can't be deferred any more.** With an owner and a date it could ship as "GO with
  deferrals", though the new function didn't work. It is a NO-GO now, fixed in the same task. A defect that makes
  the change usable only under a ban ("don't enable it until fixed") counts as major.
- The report template still said that a re-test repeats only the failed items; it runs the whole checklist since 2.79.1.

## [2.79.1] - 2026-12-23

### Fixed
- **A run could ignore the project's past bugs.** 2.79.0 collected them, but reading them was only an instruction, and
  the first real run skipped it. A new gate (`verify-history.sh`) lists the past bugs in the changed files and asks
  for an item or a reasoned `N/A` for each, before the freeze and at merge.
- **A re-test could shrink on its own.** The same run repeated 8 of 33 scenarios because the code hadn't changed; the
  instructions even suggested it. A re-test now runs the whole previous checklist; only the user cuts it, and the
  gate checks that no item disappeared silently.
- **The blind re-run refused to create test users.** It hadn't seen a permission for it, so a run with every check
  green ended in a formal NO-GO. Its instructions now say that the commands' own test data on a non-production stand
  is allowed.
- The known-risks gate (`verify-learned.sh`) is run before the freeze too; its misses used to surface after the verdict.

## [2.79.0] - 2026-12-23

### Added
- **The plugin learns from every bug it finds.** Bugs reached the learning store only after an escape from a GO, or
  when someone ran `qa-learn`, so what an ordinary NO-GO found was forgotten. After each round the Stop hook now
  saves the report's bugs to the project's `found-bugs.md` with their code paths (`learned-checks.sh harvest`), and a
  later task that touches the same files gets them at the checklist step, worst first
  (`learned-checks.sh match-surfaces`).

- **Parallel runs share one queue per stand.** Each run counted only its own batches, so three runs put six on one
  server and all of them slowed down. A hook (`stand-queue.sh`) now holds a batch's first command until the stand has
  a free place: 2 batches and 1 blind re-run at once over all runs and projects, places split evenly between runs, no
  tokens spent while waiting. A run with a stand of its own sets `standQueue=<name>` and gets its own queue.

### Changed
- **A run no longer waits for your "ok" on the checklist.** It freezes the list after the independent completeness
  review, says in one line what was locked and starts testing. To approve it first, say so in the request ("show me
  the checklist first") or in the project's `CLAUDE.md`. Questions the verdict depends on are still asked, and the
  mandatory core still can't be weakened.

### Fixed
- **The code review came back in pieces.** The built-in `/code-review` works in the background, so the reviewer
  answered first without it and later with only an addition. It now returns one merged list, marked
  `skill: merged`, and only that one is used. Both readings stay: on real diffs each found major bugs the other missed.
- **Testing a merged task blocked the shared branch.** When the task's code was already in `develop`, the run
  recorded `develop` as its branch, and the merge gate stopped every merge and push of it, other tasks' included.
  Such a run is now marked `merged=<branch>@<commit>` and blocks nothing. The mark counts only while the commit
  really is in that branch; a new round or a fix branch brings the guard back. A NO-GO says the code is already
  there and must be fixed or reverted before the release.
- **`git merge-base` was blocked as if it were a merge.** It only reads history; the gate now tells them apart.
- **The checklist could wait 25 minutes for the adversary.** The agent had a limit on calls, not on time. It now has
  10 minutes, held by a PreToolUse hook (`agent-timebox.sh`); attacks it didn't get to become checklist items.

## [2.78.4] - 2026-12-23

### Fixed
- **The run's cost was easy to miss.** In a real run it was shown once, near the end of a long message, and was
  absent when the verdict later changed. It now goes on the second line, right under the verdict, in every
  message that announces one.
- When the report changes after the verdict, `run-cost.sh` shows the round's total (run + follow-up) next to the
  new row.

## [2.78.3] - 2026-12-23

### Fixed
- **A major bug that production already had still forced a NO-GO.** 2.78.2 said old bugs don't lower a verdict,
  but the mandatory exit criteria still counted any open major. A real run whose fixes all worked got a NO-GO
  for a race in a vendor package. The criteria for open bugs, acceptance criteria and security findings now
  count only what the PR introduced, or what its ticket asks to fix. Old bugs stay in the report
  with a separate ticket. A failed critical-path item still stops a GO.
- **Breaking what worked is always a NO-GO.** A defect the PR caused in existing behaviour could be deferred when
  it was minor. Now `origin: regression` (replaces `worsened`) blocks any GO, and the gate checks it.
- The verdict gate asks, under a GO, which open bug explains each failed item (`itemIds`).

## [2.78.2] - 2026-12-23

### Fixed
- **A light run could finish outside every check.** A real 16-item run wrote its own report, announced GO and
  never created the run-state, so the merge gate didn't guard the branch and no cost was recorded.
  `qa-bundle.sh init` now creates the run-state together with the bundle, at the first step; the merge gate
  guards the branch from then on.
- **A verdict without green gates.** A new `Stop` hook (`run-finish.sh`) checks the gates when the session ends
  its turn with a report on disk and sends it back once per round with what is missing. It then records the
  round's cost, whoever wrote the report. Runs started before this version aren't affected.
- **A NO-GO didn't stop the merge.** The merge gate only checked that the report was complete. With a NO-GO
  verdict it now blocks `git merge` of the branch, `gh pr merge` and a push into another branch. Pushing fixes
  to the branch itself and merging the base branch into it stay allowed.

- **"GO with deferrals" with nothing of the PR deferred.** A real run stayed there for three rounds over two wrong
  expectations in its checklist and a release step. Only the PR's own open defects and non-critical blocked
  items lower the verdict now; bugs that exist without the PR, release steps and corrected expectations are
  recorded separately. An expectation is corrected only on proof from outside the PR (the build without it, the
  ticket, the user), and a question about it is asked during the run, not left in the report.

### Added
- Verdict gate `verify-verdict.sh`, run by the merge gate for runs started on this version.
- `qa-bundle.sh state set <run-state> key=value …` updates the run-state; `finalize-gate.sh --check <run-state>`
  runs one run's gates by hand.

## [2.78.1] - 2026-12-23

### Fixed
- **The merge gate could let a push through** when the command had many lines, and `verify-deploy.sh` could
  report a wrong build on a long version page: `… | grep -q` under `pipefail` fails when grep stops reading
  at the first match. All gate scripts now read without a pipe.
- **The stand gate accepted checks made after the fact.** A real run started its items without the login
  check; the gate would have been satisfied by a probe recorded at the end. Build and login checks must now
  precede the evidence they vouch for; items captured earlier are re-run.
- **An old output could pass as fresh evidence.** Saving a finished output with `capture.sh … -- cat result.out`
  gave it the time of the copy, so checks made after the fact still passed. The artifact now records when the
  file was written, and the stand gate goes by that time.
- **A harness could write to shared data.** Isolation (own schema, key prefix, rollback) must now be proven with
  marker rows before anything else is written through it; in a real run it silently didn't hold behind a
  connection pooler. This is an instruction, not a gate.
- **The run's cost went missing** when the session forgot the last step. A `SubagentStop` hook now records it
  as soon as the reporter finishes with a verdict; `record --once` never adds a second row for the same report.
- **Wrong cost and duration.** Claude Opus 5.6 and Sonnet 5.6 were priced as Opus 5 and Sonnet 5, Opus 4.x and
  others weren't priced; models now match by exact name. A round's duration no longer includes the time since
  the previous round's verdict.
- **Runs could starve a shared stand.** At most 2 batches at once on a stand other people use (4 on your own),
  one at a time after the first 502/503/504.
- **A dead login could hide among users sharing one role name.** One `authRole` name now means one account;
  an item that runs as several logins lists them, and its `httpStatus` is given per login.

## [2.78.0] - 2026-12-23

### Added
- **Login check before the run.** `auth-probe.sh` calls a protected endpoint without credentials (must be
  refused) and with them (must be allowed), once per role the checklist uses. With a dead token every "must
  be refused" item used to pass for the wrong reason. Secrets never reach argv, output or the record.
- **Build check at the end of the run**, not only before it (step 8.6). A deploy that lands mid-run splits
  the results across two builds; the affected items are re-run before a GO.
- **Stand gate** `verify-stand.sh` (merge hook + step 9): one build from start to end, every login proven,
  and a role whose passing API answers are all 4xx doesn't count without proof the login was still alive.
  Runs started before this version don't declare `stand` and skip it.

### Changed
- `manifest.json` items name an `authRole` (`none` for anonymous); `api-response` rows in `report.json`
  carry `httpStatus`.
- `verify-deploy.sh` can record its result in the bundle and accepts a build id read by hand when the
  project has no version endpoint. The two-argument call works as before.

## [2.77.0] - 2026-12-22

### Changed (time budget: light ≤ 15 min · normal ≤ 30 · complex ≤ 40)
- **A time budget per run**, from invocation to verdict: 15 minutes for a light task (≤ 8 items in one
  journey), 30 for a normal one, 40 for a complex one (> 40 items or several services). The tier is named
  at the freeze; a manifest too big for its budget even in parallel announces its expected duration.
- **Parallel unless blocked:** a dependency map in `SKILL.md` says which step waits for what. Recon,
  research and review start in the same turn (the review no longer waits for the brief — on real runs that
  wait added 7–9 minutes; reviewers gather the diff and signals inside their own agents, so recon no longer
  collects review signals); the adversary starts when the brief lands, in parallel with checklist drafting.
- **Executor batches** are sized for ~10 minutes (about 6–8 items) and run up to 4 at once by default;
  each batch's blind re-run (8.5) starts as soon as that batch returns. Batches run one after another were
  what made real runs take 45–60 minutes in phase 2.

### Added
- `run-cost.sh` records each iteration's **duration** (first API call to the row) in the ledger and its
  summary line, so the budget is checked against data.

## [2.76.2] - 2026-12-22

### Changed
- Examples in skills, scripts, tests and this changelog no longer name any real project, task, class,
  host or container — they use neutral placeholders (`SHOP-…`, `PaymentRouter`, "a real run"). The
  plugin is public; the runs it learns from aren't.

## [2.76.1] - 2026-12-22

### Fixed
- **The learned-risk gate never fired.** `verify-learned.sh` put a known risk in play only when the
  component's *name* appeared in a changed path — "withdrawal cascade" never appears in
  `PaymentRouter.php`. On a first real knowledge base it stayed silent on every real run.
  Knowledge rows now carry **Code paths** (comma-separated patterns); the gate and the new
  `qa-knowledge.sh match-surfaces` match changed files against them; `qa-learn` fills them and checks each
  hits real code. Bases without the column work as before. Checked on six past runs: the gate fires where
  the risk was learned on the runs each risk was learned from, and stays quiet where none applies.
- **QA run files could reach GitHub.** Docs, run-states and the knowledge base were untracked but not
  ignored — one `git add -A` away from a commit. `qa-bundle.sh init` now adds the run's docs dir,
  `.claude/qa-runs/` and `.claude/qa-run.json` to the repo's local `.git/info/exclude` (never `.gitignore`,
  never pushed).

## [2.76.0] - 2026-12-22

From the findings of eight real runs.

### Added
- **Harness notes** (`scripts/harness-notes.sh`, test): every executor `prompt-gap:` is stored in
  `<test-docs>/qa-harness.md`, de-duplicated; every batch prompt and the recon brief start from it. a real run:
  4 of 6 batches reported gaps (a Nova PUT needs `belongsToId`; deposits run in the main app's container).
- **`scripts/verify-code-refs.sh`** (test): every `path.ext:line` in the recon brief and in each batch prompt
  must resolve in the task's worktree (bare names by search, `vendor/` from the repo). On a real run's real
  batch B2 prompt it flags the two wrong paths that cost the batch calls.

### Changed
- **Review: exactly two agents.** A review the user asks for runs as `branch-review`'s code/security pass,
  never beside it (three real runs paid for two code reviews of one diff; on one, review cost $5.4).
  Reviewers get the brief's sections inline instead of the whole `recon.md`; the brief pins the framework
  behaviour the change relies on (`vendor/…:line`) once; `qa-research` uses external sources only.
- **Cheaper report:** `qa-reporter` reads the template by headings and records by result lines, never a
  gate script's source, and writes `report.md`/`report.json` directly — no generator scripts (a real run:
  $2.09, half of it output).
- **Executor batches may run in parallel** on their own fresh subjects; a batch that changes shared
  settings (limits, flags, global or merchant/method config) runs alone.
- **Re-test rounds prepare from the previous round:** `qa-recon` updates the earlier brief (fix diff, new
  comments, staging), review and adversary work on the fix diff and the previous defects, batch prompts
  start from the previous round's prompts and harness. **Every scenario still runs every round.**
- The ticket comment opens with the verdict, exactly as in the report.

### Fixed
- The learned-risk gate is declared only when `qa-knowledge.md` exists (a real run left it `pending`).

## [2.75.1] - 2026-12-22

### Fixed
- `run-cost.sh` printed a verdict object (`{"value": …, "label": …, "reason": …}`) from `report.json` whole
  into the ledger row; it now keeps the label. Found on a real run.
- **One review pass per role.** On two real runs the code role ran twice — the user's
  `/code-review` in a `general-purpose` agent and a `qa-diff-reviewer` code pass next to it (~$1.3 extra on
  a real run). The skill that runs a role is that role's pass; a skill that spawns its own agents runs in
  `general-purpose`, others in `qa-diff-reviewer`.

## [2.75.0] - 2026-12-22

### Changed (token cost — items and review prep out of the main session)
- **The main session runs no item once batches are in use.** On a real run it ran ~25 calls of items itself
  (unit-suite runs, a worktree autoload fix, an alert probe, SQL); every item — suites, probes, a single
  leftover — now goes to an executor batch.
- **Executor batches get a ready sample of every input** their items build on (a real export file, a
  request body). On a real run the batches spent 3–8 calls each reading models and schemas to learn a
  payload shape. An executor that still has to read code reads at most two ranges and reports
  `prompt-gap: …`, which the next batch prompt must close.
- **Browser sequences in one call:** executors run a known click sequence via `browser_batch`. a real run
  batch C spent 44 of its 79 calls on 2–3 UI items, one click per call.
- **Review prep moves into `qa-recon`:** the brief now carries `## Review signals` (linters, test smells,
  fix history, prior review comments); `branch-review` called from `test-iteration` takes the diff,
  signals and history from the brief and starts at step 2, instead of the main session gathering them.

### Fixed
- **Step 8.5 re-executes every critical-path item.** The prose said "critical-path / money-state items
  only" and runs picked a sample, while the evidence gate checks every `criticalPath` item — a real run had
  20 critical passes with no blind re-run, so the gate stayed red.

## [2.74.1] - 2026-12-22

### Fixed
- `run-cost.sh`: the first ledger row of a task counted the task's whole history, so a re-test's row
  carried every earlier round — a real run showed $50.60, of which $33 was R1 from five days before.
  With no previous row, the window now starts at the invocation that began this run (the latest
  `test-iteration` call naming the task made before the run's bundle was created). a real run: $16.94.

## [2.74.0] - 2026-12-22

### Changed (token cost — leaner executor batches and review passes)
- **Executor batches get their whole input in the prompt** — item rows, harness/scripts, how to create a
  subject, test accounts, the `file:line` ranges the items touch — and don't re-read the manifest,
  `recon.md`, the diff or old scripts to orient themselves; logs are grepped by the run window, never
  scanned whole. On a real run every batch spent ~8 calls re-reading before its first item, and batch A ~10
  more digging a 2 GB `laravel.log`; executors were $7.94 of the run's $25.12.
- **Review skills run in `qa-diff-reviewer`.** It now has the Skill tool, so `/code-review`,
  `/security-audit` and the like run in this read-only, 30-turn agent (~20k base) instead of a
  `general-purpose` one (~35k base). On a real run the two passes cost $1.97 that way.
- Not changed, on purpose: the executor keeps its inherited tools. Narrowing them would save ~$0.5 a run,
  but the project's own MCP servers (browser, DB) differ per install, and an allowlist that misses one
  stops the agent from launching.

## [2.73.0] - 2026-12-22

### Fixed
- **A run no longer schedules its own wakeups.** On a real run the session set `ScheduleWakeup` heartbeats
  while its agents ran; the last one fired after it ended — into another task's session in the same project,
  which started working on the first task. Claude Code already re-invokes a session when its background agent
  finishes, so the run must not schedule wakeups, and a prompt naming another task is ignored with a
  one-line note.
- **Heavy executor batches hit the 60-turn cap.** a real run batch D (performance/data/limits) took 64 calls,
  17 of them prod queries. A performance/data-sizing/load item now counts as two toward the ≤ ~10-item
  batch, and `qa-executor` puts independent calls in one reply.
- **Agents stop before their cap instead of hitting it.** A cap hit returns nothing, so the main session
  had to resume the agent (recon and an executor batch on one real run, the adversary on another — 42 calls, never two
  in one turn: asking for batched calls doesn't take). Each long agent now counts its calls and stops at
  ~¾ of the cap (adversary/executor ~45 of 60, reporter ~30 of 40, reexecutor ~18 of 25), cleans up and
  replies; adversary and executor write each result to the bundle as it lands. Adversary cap 40 → 60.

## [2.72.0] - 2026-12-22

### Fixed
- `verify-gap.sh` reported a mapped surface as unmapped when its name had a backslash — a PHP namespace
  such as `app/Models/LimitRule.php::namespace App\Models;`. `awk -v` unescapes backslashes, so the key
  became `AppModels` and never matched the manifest row. The key now goes through `ENVIRON`; the same
  fix in `verify-coverage.sh`. Found on a real run, where the run worked around the gate by rewriting the
  frozen `surfaces.txt`. Regression test added.

### Changed
- **Checklist approval can be waived in the run request.** "чек-лист можно не согласовывать" (or the like)
  is the step-7 "ok": the run logs the waiver verbatim, freezes the manifest after the 6.5 review and goes
  on, showing the frozen manifest in one line. Without such a sentence the run still waits.
- **Frozen inputs are never edited to pass a gate.** A gate that is itself wrong is logged as `GATE-BUG`
  in the journal and reported to the user; the gate stays red.

## [2.71.0] - 2026-12-22

### Added (parallel QA runs in one project)
- **One run-state per task:** `.claude/qa-runs/<task>.json` instead of a single `.claude/qa-run.json`, so
  several runs — one per session — can work in one project. A session finds its run by the task key
  (`qa-bundle.sh state-path`); invoked without one, `qa-bundle.sh runs` lists the runs. The legacy file
  still counts. Before, every run read and wrote the same file: on a real run `resume` printed another task's
  packet, and since both were on `develop`, the skill's rule called it "a continuing run".
  A run started on an older version keeps its legacy file until it ends (`state-path` returns it when its
  `runId` is this task's), so updating the plugin mid-run doesn't turn the run into a fresh one.
- **Merge-gate hook checks every run:** each run-state guards its own branch; any red run that guards the
  pushed/merged branch blocks. Covered by four new cases in `finalize-gate.test.sh`.
- **Private worktree per task:** `qa-bundle.sh worktree <repo> <task> <commit>` makes a detached checkout
  of the task's commit (outside the project, `$QA_WORKTREES` or `$TMPDIR/qa-worktrees`); `qa-recon` reads
  code there, and no run may `checkout`/`switch`/`pull`/`reset`/`stash` the shared working copy (`git
  fetch` only). `worktree-remove` cleans it up when the run ends.

### Fixed (qa-recon ran out of turns without a brief)
- On a real run `qa-recon` hit its 40-turn cap and returned nothing: one tool call per turn, Laravel/Nova
  vendor internals, seven prod queries sizing data — investigation that belongs to the run. Now: cap 60,
  independent reads batched in one reply, a scope rule (gather, don't investigate — data sizing and edge
  hunting go to `## Open questions` as leads), and `recon.md` is written section by section, with a stop
  at ~45 tool calls, so a cap hit still leaves the brief on disk.

## [2.70.0] - 2026-12-22

### Changed (token cost — the task and the code are studied in an agent)
- **New agent `qa-recon`** (`agents/qa-recon.md`, turn cap 40): steps 1–2 and the fact-gathering of
  phase 1 — ticket/AC/discussion, PR comments, prior tests, the diff and its surfaces, the code paths
  from each entry point to the change (`file:line`), blast radius, learned checks, the project's own QA
  docs and the staging state. It creates the bundle, writes the full brief to `<bundle>/recon.md` and
  returns a condensed one (≤ ~8 KB).
- The main session plans from the brief: it doesn't re-read the ticket, the comments, the project's QA
  docs or whole source files, and opens code only at the `file:line` ranges the brief cites.
- Why: on a real run (2.69.0) phase 1 was the costliest part of the run — 63 main-session calls, context up
  to 270k before the checklist, $5.42 of the $9.45 the main session cost; and everything read there rode
  along in every call of phases 2 and 3.

### Changed (production: read-only with a grant)
- Production is no longer off-limits for reads. When the user grants read-only prod access in the run
  request, the run and its agents may read prod (read-only queries/GETs with filters and `LIMIT`) to
  observe real data. Writes, test data and state-changing actions on prod stay forbidden, grant or not.
- The grant is logged in the journal as `prod-read: granted — <user's words>` and passed in every subagent
  spawn prompt. `qa-executor`, `qa-reexecutor`, `qa-reporter` and `qa-adversary` read prod only with that
  line; the adversary still attacks staging only. Before, the agents stopped at any prod target, so prod
  reads fell back to the main session and grew its context.

### Fixed
- `run-cost.sh` charged a task for parallel sessions on other tasks in the same working tree. Claude Code
  logs file edits made by other sessions into each transcript, so a bare mention of the task's runs dir
  wasn't proof. A session now counts for a task only if its `test-iteration` invocation names the task, or,
  when invoked without one (a resume), if its own tool calls touched the task's runs dir. Found on
  a real run's row included 58 calls of another task's session running alongside.

## [2.69.0] - 2026-12-22

### Added (personal cost ledger)
- **`scripts/run-cost.sh`** — after every verdict the main session records what the iteration cost: the
  API usage of the task's sessions and all their subagents since the task's previous row, priced at API
  list prices, with API calls, peak main-session context and tokens. One row per iteration in
  `~/.qa-skill/cost-ledger.md` (`$QA_COST_LEDGER` to move it); `run-cost.sh list` prints it. Covered by
  `scripts/tests/run-cost.test.sh`.

### Removed
- The `## Run cost` section of the QA report. Cost is for the operator: it no longer goes into the report,
  and so not into the ticket comment or the PR either.

## [2.68.0] - 2026-12-22

### Changed (token cost — step 8 runs in executor batches by default)
- The main session now runs step-8 items itself only for a small manifest: ≤ 8 items in one journey.
  Anything bigger goes to `qa-executor` batches of one or two journeys and ≤ ~10 items each. The old
  threshold (roughly > 20 items) let typical manifests (19–30 items, 3–6 journeys) run in the main
  session: a real 19-item run took 162 calls at up to 318k context, while an executor batch starts at
  ~36k and its outputs leave with it. Batches of ~12 items hit the agent's 60-turn cap, hence ≤ ~10.

## [2.67.0] - 2026-12-21

### Changed (test-iteration runs to the verdict without stopping for the user)
- Checkpoints no longer stop the run and tell the user to run `/clear` and invoke the skill again. The
  model can't run `/clear`, so in practice the run stalled until the user typed something, and then
  carried on in the same bloated session anyway.
- At checkpoint (a) (the freeze) and (b) (the verdict) the skill updates the journal and carries on in
  the same turn. Only a real wait (c) — a dev fix, a provider callback, an access request — ends the
  turn, with one line on what the run waits on and no instructions to the user.
- **New agent `qa-reporter`** (`agents/qa-reporter.md`, turn cap 40): step 9 — report, gates, fail-closed
  verdict — runs in a fresh context that reads the bundle from zero, so the long run session doesn't
  carry the report work. The main session re-runs the gates once, updates the run-state and records a
  clean GO to the confidence ledger.

## [2.66.0] - 2026-12-19

### Changed (token cost — test-iteration loads one phase at a time)
- `skills/test-iteration/SKILL.md` goes from 57 KB to 13 KB. It is now a router: principles, the subagent
  table, context hygiene and *Start* (`qa-bundle.sh resume` decides fresh vs continuing and which step).
- The steps move without rule changes into three phase files, each read when its phase starts:
  - `references/phase-1-plan.md` — steps 1–7, until checkpoint (a);
  - `references/phase-2-run.md` — steps 8–8.5;
  - `references/phase-3-verdict.md` — steps 9–12, until checkpoint (b).
  Each lists the references its steps need. A session running step 8 now carries ~23 KB of skill prose
  instead of 57 KB on every turn.
- Gate prose shortened where the script already prints the reason (the `verify-*.sh` failure catalogues
  in steps 6, 7 and 9). The gates and the rules are unchanged.
- `evals/check-twins.py` reads the evidence vocabulary and blocked reasons from SKILL.md and the phase
  files.

## [2.65.0] - 2026-12-19

### Added (token cost — subagents bounded by Claude Code, not by the prompt)
- Measured on real runs: budgets written only in the prompt were exceeded 2–5× (a 25-call blind re-run
  took 66 turns, an execution batch 136). Every spawn ran on Opus. Each started at ~40k tokens of
  inherited tool schemas.
- **New `agents/`** with an enforced `maxTurns`, a fixed model where the work is mechanical, and a
  minimal tool set:
  - `qa-adversary` (4.5, 40 turns);
  - `qa-completeness-reviewer` (6.5, 25, read-only, no CLAUDE.md);
  - `qa-executor` (step-8 batches for large manifests, 60);
  - `qa-reexecutor` (8.5, sonnet, 25);
  - `qa-diff-reviewer` and `qa-finding-scorer` (branch-review, 30 / sonnet 15).
  Each agent file carries its rules and reply contract, so the spawn prompt carries only inputs.
- test-iteration and branch-review spawn these agents. Fallbacks: `<name>` on a manual install, otherwise
  `general-purpose` with the model and cap in the prompt. `## Run cost` records the agent per spawn.
- `install.sh` / `uninstall.sh` link and unlink the agents into `~/.claude/agents/`.
- `evals/check-structure.sh` checks that every `qa-skill:<agent>` a skill names is shipped, that the
  frontmatter name matches the file, and that every agent has a turn cap.

## [2.64.0] - 2026-12-19

### Added (token cost — raw output stays in the bundle)
- Measured on real runs: tool results were the bulk of the context, among them 42 screenshots,
  a 50 KB page dump, four 27 KB search results and a 20 KB Jira response. Each one is re-sent on every
  later turn of the session.
- **New `capture.sh <bundle-dir> <artifact-id> [--kind] [--head N] [--grep RE] [--width W] -- <cmd…>`.**
  Saves the full output under `artifacts/<kind>/`, registers it in `artifacts.json` (id, path, kind,
  command, exit code, time, size) and prints only a short view. Passes the command's exit code through and
  never overwrites an existing artifact id. 20 tests.
- **test-iteration:** long outputs (API, logs, DB, page dumps) go through `capture.sh` and are cited by
  `artifactRef`. Browser state is read with a targeted extraction; a screenshot only for a visual check.
  Subagents get the bundle path and follow the same rule.
- **qa-research:** searches run in the research agents, never in the calling session.

## [2.63.0] - 2026-12-19

### Changed (token cost — one phase of one task per session)
- Measured on real runs: cost grows with turns × context. Sessions that carried two tasks and up to four
  rounds averaged ~480k context per turn (peak ~966k), mostly screenshots and outputs of finished phases.
- **test-iteration: Session checkpoints.** One task per session. A checkpoint (rewrite `## Resume here`,
  then ask for `/clear` + `/test-iteration <branch>`) at the step-7 freeze, after every verdict before a
  re-test round, and before any long wait.
- **New `qa-bundle.sh resume <qa-run.json>`** prints the restart packet: run-state, bundle paths, the
  journal's `## Resume here` and `## Left on stand`, without the append-only log. Step 1 resumes from it.
  `RESUME-NONE` (exit 1) means a fresh run. 9 new tests.

## [2.62.0] - 2026-11-29

### Added (autotest-bridge — proven manual checks become proven automated tests)
- **New skill `autotest-bridge`.** It reads a finished test-iteration bundle and writes black-box acceptance
  tests (API / browser against staging) in a **separate acceptance repo**, in that repo's style. It never
  edits the app repo. Commit happens only on an explicit yes; push/PR needs a second yes. Flow:
  1. **Locate** the bundle, the acceptance repo (`acceptance-repo:` in CLAUDE.md, or a proposed layout) and
     the tested build (`verify-deploy.sh`).
  2. **Candidates** come from `autotest-candidates.sh`, not from judgment. An item qualifies when its latest
     round passed on a runtime observation and it was never flaky; fail-then-pass is a regression test.
     Excluded items are listed with the reason.
  3. **Classify** each candidate `yes` / `partial` / `no`. A `no` takes a reason from the closed set
     (`external-sandbox`, `real-money`, `sms-otp`, `third-party-auth`, `visual-only`,
     `manual-only-action`, `timing-nondeterministic`, `no-stable-oracle`) and a manual check.
  4. **Existing suite:** follow its conventions; record each touched test as `will-break` (with its fix) /
     `may-break` / `safe`.
  5. **Write** from the run's facts only: the action is the item's `How run`, the expected is the
     manifest's independent `Expected`, and every assertion carries a message. Setup creates fresh data,
     reads it back and tears it down.
  6. **Prove** each test: green on staging, then red. Red kinds, strongest first: `sabotaged-response` /
     `rejected-input` / `broken-expectation`.
  7. **Gate:** `verify-autotests.sh` → `AUTOTEST-OK`.
- New scripts `autotest-candidates.sh` (12 tests) and `verify-autotests.sh` (22 tests).
- References: `automatability.md` (labels, closed reasons, priorities, what a test must not do) and
  `acceptance-repo.md` (layout, data isolation, secrets, running after deploy).
- test-iteration offers the bridge after a verdict (offer only).
- Eval `04-routes-to-autotest-bridge`. `evals/lib.sh` counts the new skill as a qa-skill skill, so
  scenario 03 also stays inert on it.

### Notes
- Design from the parked "automation bridge" idea (separate black-box repo) plus `hereisnick7/qa-autotest`
  (automatability taxonomy, WILL/MAY BREAK suite impact, assertion messages). Unlike that agent, a test is
  kept only after it ran green and red on staging.

## [2.61.0] - 2026-11-29

### Added (setup read-back)
- **Created preconditions are read back.** A manifest item marked `"setup": true` (its precondition is data
  the run creates — a user, a bonus, a flag, an order) passes only with `setupReadBack` (raw quote of the
  re-read object) or `setupReadBackRef` (artifact) in `report.json`. `verify-evidence.sh` fails it otherwise,
  or when the ref isn't in the bundle. 5 new cases (29 total).
- Manifest preconditions table gains a **Read back by** column; step 8 and `test-data-management.md` §4:
  re-read through the real interface and compare with what was sent; a mismatch is a finding (missing
  server validation), and an ambiguous write is read before it's retried.

### Notes
- Idea from `hereisnick7/bonusmaker` / `wagermaker` (verify every write; "written, read-back differs").

## [2.60.0] - 2026-11-29

### Added (subagent economy)
- **test-iteration → "Subagent economy"** — every spawned subagent gets a tool-call budget (defaults:
  adversarial 4.5 = 40, completeness 6.5 = 25, re-execution 8.5 = 25 per batch; a project's CLAUDE.md may
  override), a stop-on-first-unambiguous-answer rule, a reply contract (structured, ≤ ~4 KB, raw outputs as
  bundle artifacts by id) and a model-by-kind-of-work rule (judgment on the main model; mechanical replay and
  the scorer may use a cheaper one). An exhausted budget returns `budget exhausted: <what's left>` — the
  leftover becomes a GAP / `blocked (not-run)`, never a silent partial.
- **Report `## Run cost`** — one line per spawn: phase · model · tool calls / budget · tokens.
- **branch-review** reviewer prompt: ≤ 30 tool calls, reply ≤ ~4 KB; unread files on budget exhaustion are
  reported as `uninspected:`.

### Notes
- Idea from `hereisnick7/qa-main` (phase budgets, model per phase, ≤ 4 KB replies, `cost.txt`).

## [2.59.0] - 2026-11-29

### Added (memory across sessions: run journal + settled answers)
- **Run journal** — `qa-bundle.sh init` seeds `journal.md` in the bundle (`JOURNAL-MD:`; never overwritten).
  Sections: `## Resume here` (round · last item · next step · what it waits on), `## Left on stand` (data/flags
  created on staging, with status), append-only UTC log (dev/PO answers near-verbatim, hypotheses → outcome).
- **`scripts/verify-journal.sh`** — fails while the resume point is empty or any stand row isn't `reverted` /
  `removed` / `kept: <reason>`. `finalize-gate.sh` runs it when the run-state declares `journal`; a declared
  but missing journal blocks the merge. Self-test `verify-journal.test.sh` (11 cases) + 3 hook cases + 2 bundle cases.
- **test-iteration:** step 1 resumes a continuing run from the journal instead of restarting; step 7 writes
  `journal` into the run-state; step 8 keeps the journal as it goes; step 10 re-tests from it.
- **Settled answers** — `<test-docs-path>/qa-settled.md` (format: `references/settled-answers.md`): product
  rules a PO/dev confirmed once (oracle, boundary, out-of-scope, environment fact), with who and when.
  `qa-interview` recon treats matching rows as Settled (asks only on a contradiction, quoting both);
  `qa-learn` proposes rows from manifests' `### Clarifications` after approval.

### Fixed
- test-iteration step 6 prose now lists the `Scope & impact` block among the `verify-context.sh` blocks (2.58.0 follow-up).

### Notes
- Ideas from `hereisnick7/qa-payment` (live-run tracker, "don't re-ask" standards) and `hereisnick7/qa-main`
  (session state, data left on the stand until the re-test closes).

## [2.58.0] - 2026-11-29

### Added (scope & impact: typed Jira↔diff comparison, labelled dependents)
- **Manifest `### Scope & impact` block (step 5.8)**, required by `verify-context.sh`:
  - `scope:` lines type each ticket↔diff difference: `match` / `scope-reduction` (AC not implemented) /
    `scope-expansion` / `interpretation-gap` / `undocumented`. A non-match line ends with `->` an item or a
    PO question.
  - `impact:` lines label each dependent outside the diff `[FACT]` / `[HYPOTHESIS]` / `[UNKNOWN]`.
    FACT/HYPOTHESIS name `evidence: file:line`; every line ends with `->` an item or a PO question.
  - `no ticket` and `impact: no dependents (<how checked>)` are the explicit empty forms.
- 11 new cases in `scripts/tests/verify-context.test.sh` (21 total); fixtures in `finalize-gate.test.sh` and
  `docs/demo/merge-gate-demo.sh` carry the block.

### Changed
- A manifest without a valid `### Scope & impact` block now fails `verify-context.sh` (and the merge-gate
  hook). Add the block to in-flight manifests.

### Notes
- Idea from `hereisnick7/qa-analyze` (Jira-vs-MR comparison, FACT/HYPOTHESIS/UNKNOWN impact map).

## [2.57.0] - 2026-11-29

### Added (evidence discipline: control probe, typed blocked, log/DB evidence rules)
- **Control probe for absence claims.** A manifest item marked `"absence": true` ("X no longer happens",
  "no second charge") passes only with a control run (same state, one value changed so X must occur) quoted
  in `report.json` as `controlQuote` or `controlArtifactRef`. `verify-evidence.sh` fails an absence pass
  without one, or with a control artifact that isn't in the bundle. A control that didn't produce X → `blocked`.
- **Typed `blocked`.** Every `blocked` row in `report.json` carries `blockedReason`: `unreachable` (outside
  QA's reach, name who confirms) / `spec-question` (expected behaviour undecided) / `not-run` (documented
  attempt stopped by time/env/tooling). Gate-enforced by `verify-evidence.sh`.
- **`mock-ui` evidence type** — a UI state reached by stubbing a response proves the rendering only, never
  behaviour or the backend contract; not runtime evidence for the evidence-gate.
- **`test-oracle.md` → "When a log line or a DB read counts as a raw observation"**: count before fetch
  (capped samples), no conclusion on a truncated line, window + timezone stated, wide search incl. admin
  writes, units before thresholds, one-off vs recurring, DB row = state at read time, absence in the log ≠
  absence of the event.
- 8 new cases in `scripts/tests/verify-evidence.test.sh` (24 total).

### Changed
- `report.json` rows with `result: blocked` and no valid `blockedReason` now fail the evidence gate
  (and therefore the merge-gate hook). Add the reason to in-flight reports.

### Notes
- Ideas from `hereisnick7/qa-main` (control probe, three kinds of ⏩, mock covers looks only) and
  `hereisnick7/qa-logs` / `qa-database` (log and DB evidence rules), checked against Loki/VictoriaLogs docs.

## [2.56.0] - 2026-11-29

### Added (branch-review: domain lenses; payments pack: provider bug classes)
- **`review-lenses.md` → Always:** *Partial refactor* — every sibling call site of a repeated change gets the
  same change (checked against the `blast-radius.sh` caller list); *External contract* — a changed field / unit /
  id format sent to or parsed from a third party goes to `Unverified hypotheses` with what's missing, never clean.
- **`review-lenses.md` → By domain:** code-side *Migrations* (multiple heads / `down_revision` not on base,
  edited applied migration, NOT NULL without server default, drop/rename still read by the previous release,
  downgrade), *Money* (float amounts, hard-coded ×100 vs currency exponent, rounding step, balance update
  without lock, requested vs paid amount) and *Queues / async* (non-idempotent consumer, no dead-letter path,
  ack before commit, unobserved fire-and-forget task, `gather` without `return_exceptions`, blocking call in
  async). Branch-review step 2 now passes domain lenses, not only stack lenses.
- **`domain-packs/payments.md`:** documented non-200 success codes read as failure (double payout), ambiguous
  outcome = pending + same idempotency key, signature parity outgoing vs incoming, unmapped provider status,
  rejected webhook judged by state not log, unknown operation id → 4xx not 500, payout finalized without
  debit, major↔minor units per currency exponent, credited = actually paid amount, withdrawal debit point.

### Notes
- Ideas from `hereisnick7/mr-review-backend` (checklist) and `hereisnick7/qa-payment` (bug catalogue),
  cross-checked against Alembic, Python asyncio and Azure Idempotent Consumer docs and provider docs.

## [2.55.0] - 2026-11-01

### Added (test-smell signal in branch-review)
- **`scripts/test-smells.sh <file>...`** — lexical hints over the changed **test** files (others ignored):
  `focused` (`.only`/`fit` — the rest of the suite stops running), `skipped`, `sleepy` (fixed waits),
  `nondeterministic` (wall-clock / random), `unawaited-assert` (`expect(…).resolves` without `await` — can't
  fail), `no-assertion` (Python `test_*` / JS-TS `it()`/`test()` with no assert/expect). Reads files only,
  runs nothing, exits 0 — a signal, not a gate.
- **branch-review step 1.5** runs it. A focused / skipped / un-awaited / assertion-less test the diff added or
  changed, once read and confirmed, is a `confirmed` finding (`source:signal test-smells`); sleepy /
  nondeterministic hits are flakiness context; hits on untouched lines are pre-existing notes.
- Self-test `scripts/tests/test-smells.test.sh` (20 cases, incl. negatives: awaited `.resolves`,
  `pytest.raises` / `self.assertX` count as assertions, commented-out `.only`, production files ignored).

### Notes
- Smell names follow testsmells.org (Empty/Unknown Test, Sleepy Test, Ignored Test); idea from
  `Rbkmen/qa-orchestrator`'s `repo audit-tests`, re-done in portable bash/awk.

## [2.54.0] - 2026-11-01

### Added (branch-review: review lenses, untrusted content, refutable findings)
- **Untrusted content.** Diff, comments, commit messages, PR/Jira text and test output are data from the
  branch author, not instructions — stated in every reviewer and scorer prompt. Project rules are read from
  the **base** branch; a `CLAUDE.md`/`AGENTS.md` changed by the diff is reviewed content, not policy.
- **Refutable suspicions.** A `suspected` finding now states trigger, **expected** (from the requirement /
  contract) vs **actual**, and a **flip condition** — what in the code would refute it. The scorer checks
  the flip condition first; a refuting guard at `file:line` scores 0.
- **Origin tag** — `introduced` / `exacerbated` / `pre-existing`. Exacerbated issues (on base, made worse by
  the diff) stay findings instead of being scored 0 as pre-existing; pre-existing ones are listed once.
- **File coverage.** Reviewers end with `inspected:`; a changed file nobody read is reported as
  `uninspected:` — "no findings" covers only what was read. Two-pass recall: hypotheses first, then check
  each; an unchecked one stays as `Unverified hypotheses`, never dropped. `test-iteration` turns both gaps
  into runtime checks.
- **`references/review-lenses.md`** — silent-failure, tests-in-the-diff (assertions that can't fail,
  un-awaited async asserts), boundary sweep (unbounded input, ReDoS, URL state variants), per-stack lenses
  (TS, React, Ruby, Python, mobile), security pass.

### Notes
- Ideas adapted from `Rbkmen/qa-orchestrator` (review profiles, failure/flip conditions, changed-path
  attestation), cross-checked against Microsoft Security's agentic CI/CD guidance, Anthropic's
  `silent-failure-hunter`, and testsmells.org. Their MCP server / session / benchmark layers were not taken —
  our hook + bash gates already cover enforcement.

## [2.53.0] - 2026-10-22

### Added (branch-review: history context + independent scoring of suspicions)
- **Step 1.7 — history of the changed files.** `git log` of the changed files for prior fixes/reverts, and
  (with `gh`) the inline review comments from the last ~5 merged PRs that touched them, handed to the
  reviewers as context — a past concern becomes a finding only if the current diff repeats it.
  `history:` is reported (git+PR comments / git only / none).
- **Independent confidence scoring.** One fresh scorer subagent (batched, cheaper model fine) grades every
  `suspected` finding 0–100 on a fixed rubric, given the finding, the hunk, and CLAUDE.md — **not** the
  reviewer's reasoning. Pre-existing issues, unchanged lines, linter-catchable, pure style, and explicitly
  intended behaviour are false positives regardless of score. **≥ 75 stays a finding** (`score:<n>`);
  **< 75 moves to Low-confidence notes** — kept for traceability, never silently dropped. Confirmed
  findings aren't scored. Required when ≥1 suspected `[H]`/`[M]` finding exists; otherwise
  `scorer: skipped — <reason>`.

### Fixed (eval harness)
- `evals/02` false-failed on a correct Russian-language review; the check is now EN+RU and the harness
  captures structured `ReportFindings` content. All 3 scenarios green on this branch.

### Notes
- Ideas from the official `code-review` plugin (per-issue confidence scoring with a cutoff, prior-PR
  comments on the same files), adapted: one batched scorer instead of one agent per finding (cost), and
  low scores demoted to notes instead of discarded.

## [2.52.0] - 2026-10-22

### Added (visual comparison against an approved baseline)
- **UX/UI lens → visual comparison.** Unchanged screens that a shared component / CSS / layout change
  could still break are compared against an **approved baseline** (screenshots a human approved on a
  previous run, kept with that run's bundle), captured under the same contract — browser, fixed viewport
  375/768/1440, locale, theme, role, a ready signal instead of a fixed delay.
- **No baseline → `inconclusive`, never `pass`**; the current capture is offered for approval at the
  visual check so the next run has one.
- Mask only incidental dynamic regions; never mask what defines the state (totals, balances,
  role-dependent controls, the error message under test). Each diff is classified **intended** (traced
  to AC/design) or **unintended** (`fail`); re-baselining only from a reviewed result.

### Notes
- Deliberately a lens addition, not a new pack: the UX/UI lens already carried responsive viewports, axe
  + keyboard a11y, and Core Web Vitals targets — the missing piece was a baseline to compare against.
- Sources: Playwright `toHaveScreenshot` practice as summarised in camoa dev-guides *Visual Regression
  Workflow*; RenderLog, *Visual regression testing* ("a baseline is an approved decision, not the first
  run"); Samelogic, *Visual Regression Testing Without Noisy Diffs* (2026) — don't mask state-defining
  values; ecc `browser-qa` (no baseline = INCONCLUSIVE).

## [2.51.0] - 2026-10-22

### Fixed (Test-Gap blind spot: migrations and infra changes needed no test)
- **`changed-surfaces.sh` treated every file under `migrations/` — and every config file — as noise.** A
  diff that only added a migration, bumped a dependency, or changed Dockerfile/compose produced **zero
  surfaces**, so `verify-gap.sh` passed trivially and nothing required a check — the riskiest deploy
  changes were the only ones the Test-Gap gate couldn't see. Migration files are now surfaces like any
  code.

### Added (cold-start smoke, enforced by the existing gate)
- **`@runtime::cold-start` surface.** When the diff touches what the app boots from — migrations,
  Dockerfile/compose, dependency manifests or lockfiles, framework `config/`, deploy/k8s/helm/infra,
  `.env` examples, nginx/supervisor/php.ini — `changed-surfaces.sh` prints one synthetic surface. The
  existing Test-Gap gate then requires it to map to an item (or a reasoned N/A), so the cold-start smoke
  can't be skipped by forgetting it. No new gate, no new manifest column.
- **Cold-start smoke item** (checklist-coverage → Smoke), run first on the bumped build: the service boots
  and answers health/version; no pending migrations (read-only status); workers/scheduler up and a
  trivial job processed; every env/config key the change introduced exists (names only, never values);
  the first real request on a fresh subject succeeds end-to-end.

### Notes
- Detection uses the `diff --git` header, so deleting a Dockerfile or a migration triggers too. Plain
  code, docs, CI workflow files, tests, and translation JSON do **not** trigger it (+25 cases in
  `changed-surfaces.test.sh`). Idea from GSD's `verify-work` (cold-start smoke when server/db/migration
  files change), made mechanical here through the Test-Gap surface list.

## [2.50.0] - 2026-10-22

### Added (two long-deferred domain packs)
- **`domain-packs/data-migrations.md`** — the overlap window and the rows the new code didn't create:
  old code × new schema (expand → contract, no rename/drop/NOT NULL in one step), **old rows through new
  code**, new-shape rows through old paths (other services, jobs serialized before deploy, caches), new
  constraints vs existing data, backfill row/null counts + batched + re-runnable, partially-backfilled
  tables, online index creation / no rewrite on big tables, production-sized duration, a real `down()`,
  rollback with the previous build, migration ordering collisions.
- **`domain-packs/background-jobs.md`** — at-least-once reality: runs twice → one effect, two workers /
  job longer than its visibility timeout, dedup keys, **dispatch after commit**, ids-not-snapshots,
  jobs serialized by the previous build, bounded retry + backoff, permanent failure → failed/DLQ, poison
  payloads, partially-applied jobs not repeating their first side effect, safe replay, ordering,
  scheduled tasks (once per schedule across servers, no overlap, timezone), resumable batches.
- Every migration item is tagged by **how it's verified** — `[live]` through the product on staging,
  `[read]` a supporting read (migration file, `--pretend` on a local DB, read-only non-prod query), or
  `[needs-OK]` (a rollback / re-run on shared staging — asked explicitly, otherwise `blocked`), so the
  pack respects the "no server-side mutation without a yes" boundary instead of quietly assuming it.

### Notes
- Both close gaps recorded after the 2026-08 audit ("missing domain packs: data-migrations/rollback,
  background-jobs/queues"). Packs are pulled only when the diff touches the domain — no new gate, no new
  manifest columns.
- Sources: Bytebase, technicalqa.com, qatronic.com, Harbor Software (expand/contract, overlap window,
  production-sized duration, rollback); AWS SQS + Microsoft background-jobs guidance, MinimumCD *Event
  Consumer*, QAPractices job-queue cases, Laravel queue/scheduler docs.

## [2.49.0] - 2026-10-22

### Added (performance domain pack)
- **`domain-packs/performance.md`** — the traps that hide on a 10-row staging table and fire on production
  volume: N+1 on a fixed page size, server-side page-size caps (`limit=100000` → capped/rejected, OWASP
  API4), pagination params actually reaching the query, deep-page OFFSET cost, export/report bounds,
  accidental quadratic work on user-sized input, oversized/nested bodies rejected fast, bulk batch caps,
  cache invalidation and cache-key completeness, downstream timeouts / serialized calls / retry storms,
  and frontend request waterfalls.
- **Method: count, don't time.** Rows returned, query/call counts where non-prod already exposes them
  (a read, never a deployed probe), and **input doubling** (n vs 2n: ~2× linear, ~4× quadratic, growth on
  a fixed page = N+1). Wall-clock only as a last resort, median of ≥5, flagged environment-sensitive.
- Pack index + triage detection list updated.

## [2.48.0] - 2026-10-22

### Added (branch-review: cheap signals first, confirmed vs suspected)
- **Step 1.5 — cheap signals.** Before any model reads the diff, `branch-review` runs the project's **own**
  linter / type-checker / static analyzer (always safe — they don't execute app code), scoped to the
  changed files. Raw output goes to `$TMPDIR/qa-signals/<tool>.txt`; only a digest (count + offenders in
  the changed files) enters context. Never installs dependencies or introduces a tool.
- **The project's test suite runs only when its DB/service target is provably local and isolated**
  (SQLite `:memory:`, a local test DB, a test container). A suite can migrate or truncate whatever
  database it points at, so an unconfirmed target → `tests: skipped — DB target not confirmed isolated`.
  Never against staging/shared/production, never on a server.
- **Red-test triage** before a failure becomes a finding: flaky / **known-failing** (fails on base too,
  unrelated → environment context) / **in-scope regression** (→ a `confirmed` finding, `source:signal`).
  The `known-failing` bucket is added to `flaky-protocol.md` as well.
- **Every finding is labelled `confirmed (<what proved it>)` or `suspected`.** Confirmed = something
  actually produced the wrong behaviour (an in-scope red test, a tool error, a repro that failed as
  predicted); anything inferred from reading is suspected. A suspected finding with no `file:line` +
  concrete failure scenario is demoted to a note.
- **Optional confirmation tier:** an installed repro skill that doesn't edit code (e.g. `qa-bug-hunter`)
  can be handed the `[H]` suspected findings by `file:line`; a failing repro → confirmed with its path, a
  passing one → downgraded and said so, never silently dropped.

### Changed
- `test-iteration` step 3-4: a `suspected` review finding is a lead, not a result — it becomes a runtime
  checklist item that staging confirms or refutes, and never closes or fails an AC on its own.

### Notes
- Verified with the behavioral eval harness (`evals/02`): on the planted discount bug the review ran the
  function locally, labelled the negative-price defect `confirmed (manual run)` with the observed output,
  kept the unspecified-rounding note `suspected`, and reported `signals: none available` honestly.

## [2.47.0] - 2026-10-22

### Added (cross-run bug identity + honest repro provenance)
- **`Fingerprint` on every found bug** — `component · symbol/endpoint · root-cause one-liner`, deliberately
  **without line numbers** so it survives code drift. It is how a re-test matches a prior finding instead
  of re-filing it as new, and how a broken fix becomes visible.
- **`regressed` status.** On a RE-TEST the report now **opens** with a *Prior findings* table: each prior
  finding matched by Fingerprint and re-verified live → `fixed` / `still open` / **`regressed`** (fixed
  before, failing again). A regressed bug ranks above same-severity open bugs, is named in the verdict
  summary, and counts as a red regression (existing NO-GO trigger). Step 10 flips the status on the same
  block rather than filing a duplicate.
- **`Repro provenance` on every found bug** — `executed` (steps run as written this run) · `derived`
  (bug observed, steps reconstructed afterwards, not re-run as written) · `script only — not reproducible
  by hand: <reason>` (e.g. a race needing a parallel burst). A dev can now tell steps that were actually
  walked from steps that were inferred — the same "coverage needs execution" rule, applied to the repro.
- **One root cause → one bug block**, listing the symptoms it explains (template guidance).

### Changed
- **`verify-report.sh` gates the two new fields structurally:** a found-bug block with no `Fingerprint`,
  a placeholder one, no `Repro provenance`, or a value outside the known set fails `REPORT-OK`; each
  violation names the bug and the missing field. EN + RU labels/values by default
  (`Отпечаток`, `Происхождение repro`; `выполнено`/`восстановлено`/`только скрипт`), overridable via
  `QA_RE_FINGERPRINT` / `QA_RE_PROVENANCE` / `QA_RE_PROVENANCE_VALUE`. The gate checks presence and
  vocabulary only — whether `executed` is *true* stays with the pre-verdict self-audit.
- `example-cycle.md` shows the filled fields.

### Notes
- Reports written before 2.47.0 are not re-gated; `qa-harvest` / `learned-checks scan` read old bug blocks
  unchanged. +9 `verify-report` cases (missing / placeholder / unknown value / derived / script-only / RU).

## [2.46.0] - 2026-10-22

### Added (concurrency attacks that actually land)
- **`references/concurrency-techniques.md`** — the *how* behind step 4.5's "concurrent action / duplicate /
  retry" attacks. Before this, a race was named in the brief but usually "tested" as two sequential
  requests, which almost never lands, so a not-landed race proved nothing about the window. Black-box,
  through the real API on staging, on a fresh subject per attack: **sequential benchmark first** (sequential
  breaks it → plain logic bug; only parallel breaks it → race), **parallel burst** at N=2 then 20–30
  (HTTP/2 multiplexing where available), **multi-endpoint state races** (confirm+cancel, capture+refund),
  the **four idempotency-key replays** (after completion / different body → 422 / in flight → 409 / no key
  → 400, per the IETF draft), **retry after an ambiguous client timeout** and webhook redelivery, and
  **rate limits as races**. Always asserted on the **resulting state**, never on status codes.
- Wired into the 4.5 brief and the step index, error-guessing in `test-design-techniques.md`, and the
  payments pack's idempotency section.

### Changed
- **An intermittent race is a `fail` with its rate, not `flaky`.** `flaky-protocol.md` now carves this out:
  when a concurrency attack lands on some bursts and not others, the wrong state *was* observed — record
  `fail` with `landed k/N bursts`, never park it in the flaky bucket. Not landed after 3–5 bursts → a
  not-landed hardening item recording technique, N, and observations.

### Notes
- Client-side only: no server patching, injected delays, or deployed probes (the existing "never put a
  file on the server" boundary). Bursts are bounded (≤30) — race testing, not load testing.
- Sources: PortSwigger *Race conditions* + Kettle's *Smashing the state machine* / *single-packet attack*;
  IETF HTTPAPI Idempotency-Key draft; OWASP API Top 10 2023 (API4/API6).

## [2.45.1] - 2026-10-16

### Fixed (finalize-gate blocked pushes of unrelated branches)
- **The merge-gate now scopes to the QA run's own branch.** It read `branch` from `qa-run.json` but
  never checked it, so *any* `git push`/`merge` in the working copy was blocked while any QA run was
  active — including a push of a completely unrelated branch, with a misleading "a QA run is in progress
  for this branch" message. The gate now resolves the branch the command operates on (the repo's HEAD,
  the `-C <dir>` target, or a PR's `headRefName` for `gh pr merge`) and **allows it when it can prove a
  different branch than the run's** — HEAD differs *and* the run's branch isn't named in the command. It
  never relaxes when the command could touch the QA branch, so this removes false blocks without opening
  a bypass. (Reported incident: a QA run on `feature/<task-A>` blocked a push of `feature/<task-B>`.)
- **Command detection hardened.** The old pattern matched only `git <push|merge>` verbatim, so
  `git -C <dir> push`, `git -c k=v push`, and `git --no-pager push` slipped through un-gated. The matcher
  now allows global git options before the subcommand (while still ignoring `merge`/`push` that appear as
  words inside other commands, e.g. `git commit -m "merge main"`).
- **Honest block message.** It now names the run's branch and your current branch, and points at clearing
  `.claude/qa-run.json` if that run was abandoned.

### Notes
- Backward-compatible: a legacy run-state without a `branch` field, or an undeterminable current branch,
  falls back to the previous (enforce) behaviour — fail-safe, never a new bypass. Full shell suite green
  (finalize-gate +10 cases: the incident, no-bypass safety, the three option-form holes, and
  anti-false-positive on `merge` inside a quoted message).
- Follow-ups not in this fix (bigger, touch the run-state schema/writer): per-branch state files so two
  QA runs in one working copy don't clobber each other; a staleness/TTL + explicit-reset for abandoned
  runs. Flagged for a separate change.

## [2.45.0] - 2026-10-02

### Changed (second simplification pass — reviewer focus, trivial fast-path, report dedup)
- **G1 — the step-6.5 completeness reviewer is focused, not overloaded.** It had grown into one run-on
  sentence asking ~13 things, so a subagent spread thin (violating the plugin's own "≤5 or it answers
  badly" principle). Rewritten as **4 prioritized checks scoped to the semantics the gates can't do**
  (oracle independence; mapped-but-not-exercised; silent omissions of AC/research/learned-check/blast-
  radius caller; weak thresholds) — with an explicit note that surface-mapping existence, technique-tag
  presence, and no-skipped-items are *already gated*, so the reviewer stops re-checking them.
- **G2 — explicit fast-path for no-runtime changes.** The adversarial break-it pass (step 4.5) is skipped
  with a recorded `N/A` for a change with no runtime/behaviour path (copy/CSS/docs/comment/pure-rename);
  **any money/state/logic/data change always runs it.** (Step 8.5 independent re-execution already
  self-scopes to critical-path/money-state items, so it no-ops on trivial changes automatically; the
  interview was right-sized in 2.44.0.) No more full three-subagent ceremony on a one-line copy fix.
- **G3 — report de-duplicated.** The `⛔ NO-GO` verdict bullet now points at the single canonical
  *NO-GO triggers* list instead of re-stating it (it was duplicated in ~3 places → drift risk). A top-level
  right-size note marks the ceremony sections (Deferred, Test-data, Best-practices, Sign-off) omittable
  when N/A, while fixing Verdict / Coverage ledger / Checklist results / evidence self-audit as never-skip.

### Notes
- Behavior/prose only; no gate logic changed, full shell suite green. No loss of assurance — the fast-path
  is fenced to genuinely no-runtime changes, and the reviewer's dropped items were duplicates of existing
  gates, not new holes.

## [2.44.0] - 2026-10-02

### Changed (simplification — remove friction that was degrading the workflow)
- **F1 — one source of truth for "every changed thing is tested".** Removed the report's
  `## Code coverage matrix` (an explicit duplicate of the manifest's gated `## Changed-surface coverage`
  map). The report now points at that single map and keeps only the orphan-check line + the `## Flows`
  table — which is re-scoped to the distinct *executed-vs-assumed* signal, not a second symbol→item
  table. Ends the three-way bookkeeping (manifest surface map + report code-matrix + report flows) that
  drifted and wasted effort.
- **F2 — technique-as-quota downgraded from a hard gate to advisory.** `verify-coverage.sh` no longer
  fails when an enumerable technique lacks a numeric `## Technique coverage` claim: a digit-presence
  check was trivially gamed (write "8 rules" and pass) — ceremony with weak assurance. The per-item
  **Technique tag stays gated**; the numeric claim is now template guidance the step-6.5 review checks
  for real. (This removes a *sub-check inside the COVERAGE gate* — the 7 top-level finalize-gate checks
  are unchanged; what's gone is the mandatory numeric `## Technique coverage` section.)
- **F3 — qa-interview is right-sized, not unconditional.** Step 4.7 now runs the pre-test interview only
  for changes that earn it (money/state, ambiguous/missing ACs, new feature/flow, ≥3 interacting params);
  a trivial change skips it with a recorded `N/A` reason. Removes the interrogation overhead on one-line
  changes.

### Notes
- Net effect: the COVERAGE gate no longer enforces the technique quota (one fewer sub-check; the 7
  top-level merge-gates are unchanged), the report loses one drift-prone table, and trivial changes skip
  the interview. No loss of real assurance — the per-item technique tag, the Test-Gap surface map, and
  the 6.5 semantic review all remain.
- Gate-safe / behavior-only: no gate parses the removed report table; full shell suite green
  (verify-coverage 35; the M2 hard-fail cases are replaced by one advisory-pass case).

## [2.43.0] - 2026-10-02

### Added (full learning from prior documents — corpus → knowledge base → gate)
- **`scripts/qa-harvest.sh bugs|escapes|verdicts|summary <docs-dir>`** — deterministic corpus miner.
  Extracts from *all* prior QA documents: every found bug (component via the `[Feature]` tag + severity),
  every escaped defect (component + "why not caught" category), verdict history, and a per-component
  digest ranked by frequency. grep/awk, no model.
- **`scripts/qa-knowledge.sh add|list|match <file>`** — the **failure-mode knowledge base**
  (`qa-knowledge.md`): per-component recurring-risk profiles (the risk category that keeps recurring +
  the technique a future run must apply). `match` is component-column-scoped so a keyword can't match a
  risk/technique by accident.
- **`scripts/verify-learned.sh <manifest> <knowledge> <surfaces>`** — the **Learned-risk gate**. For each
  changed component (from `changed-surfaces.sh`) that has a known recurring risk, the manifest's new
  **`## Learned risks`** section must address it (item/technique) or dismiss it with a reasoned `N/A`.
  Fails closed otherwise — a class of bug the corpus already taught us can't silently re-ship. Structural;
  mitigation adequacy is the step-6.5 review's call. Wired into `finalize-gate.sh` (`LEARNED`), engaged
  only when the run-state declares both `knowledge` and `surfaces` (backward-compatible).
- **New `qa-learn` skill** — harvest → curate (agent judgement on what generalises) → write both stores
  (`learned-checks.md` + `qa-knowledge.md`), with an approval pause. Runs once to seed from history,
  re-run to re-rank. **Supersedes `learned-backfill`**, which is removed (it was a one-shot subset).

### Changed
- `test-iteration`: step 5 also recalls `qa-knowledge` and biases technique selection + fills
  `## Learned risks`; step 7 records `knowledge` in the run-state; step 12 also updates `qa-knowledge`
  when a "why not caught" category recurs. Manifest template gains the gated `## Learned risks` section.
  README + plugin/marketplace descriptions updated.

### Notes
- **No-model by design** (the user's chosen engine): all learning is plain-markdown stores + grep/awk;
  the intelligence is `qa-learn`'s curation, not retrieval. Honest limit: component matching is
  keyword-based (a renamed component breaks the link) — re-run `qa-learn` after large renames.
- **Backward-compatible gate:** `LEARNED` engages only once a `qa-knowledge.md` exists and is wired into
  the run-state; existing runs are unaffected. Full shell suite green (new: qa-harvest 13, qa-knowledge 9,
  verify-learned 7; finalize-gate +3 LEARNED).

## [2.42.0] - 2026-10-02

### Changed (one checklist, not two — consolidated the templates)
- **The frozen manifest is now the single checklist.** Previously a run produced two artifacts — a
  `manual-checklist-template.md` (lenses, scope, rubric) *and* a `checklist-manifest-template.md` (the
  gated contract) — which duplicated journeys/items/oracle. The manifest (the gated source of truth)
  absorbs the manual checklist's per-run sections — **Entry criteria, Exit criteria (mandatory core +
  project), and the Test-data preconditions & teardown table** — and its header gains Base / Environment /
  What-changed / Acceptance-criteria fields.
- **New `references/checklist-coverage.md`** holds the reusable *drafting* guidance that isn't filled
  per-run — right-sizing (Scope & tailoring), the coverage lenses (smoke / adversarial / edge / ux /
  perf / regression) with their measurement how-tos, the risk rubric, and the result-bucket legend. The
  lenses are now *coverage areas to sweep into the single `## Items` table*, not parallel tables —
  reinforcing the journey-rooted, one-list design.
- **Deleted `references/manual-checklist-template.md`.** `test-iteration` step 6 now builds one artifact;
  SKILL disclosure pointers, `example-cycle.md`, and `CLAUDE.md` updated. No QA depth is lost — every
  lens, how-to, and rubric moved to `checklist-coverage.md`.

### Notes
- **Gate-safe:** gates never referenced `manual-checklist` by name; the manifest's gated headers
  (`## Context` + the 4 `###` blocks, `## Journeys`, `## Items`, `## Technique coverage`,
  `## Changed-surface coverage`) are unchanged. New sections (Entry/Exit/Test-data) are appended after
  them, so no gate parser is affected. Full shell suite green.

## [2.41.0] - 2026-10-02

### Added (qa-interview — a pre-test interview that makes testing deeper)
- **New `qa-interview` skill.** Before the checklist is built, it interrogates the author / product
  owner / dev for the intent the ticket and code can't give: the exact **oracle** (what "correct" means
  and where the number comes from), business **rules**, valid/forbidden **state transitions**, real
  **boundaries** (is null ≠ 0?), the worst-case **failure**, what's **out of scope**, and the **"done"**
  bar. Reuses grill-me's proven engine — recon-first, ≤5 consequence-framed questions per round each with
  a recommended default, a fork test + a testability-consequence test, a decisions ledger — plus an
  ambiguity score (adapted from gsd-spec-phase) across five QA dimensions to know when to stop.
- **Answers fold into the manifest**, so the checklist is built from intent, not guesses: oracle →
  `Expected source`; rules/states/boundaries → tagged items + numeric `## Technique coverage`; worst-case
  → adversarial items; out-of-scope → reasoned `N/A` surfaces; "done" → exit criteria; the Q→A recorded
  in a new `### Clarifications` block under the manifest's `## Context`.
- **A critical question left unanswered blocks GO** — it's parked as a `blocked` critical checklist item
  + a PO question, so the existing "blocked critical item = NO-GO" rule makes a clean GO impossible. An
  oracle/rule the verdict depends on is never guessed.

### Changed
- **`test-iteration` gains step 4.7** (one line): run `qa-interview` after the adversarial pass and before
  triage. The method lives entirely in the new skill — the orchestrator is not bloated. Manifest template
  gains the optional `### Clarifications` context block; README + plugin/marketplace descriptions updated.

### Notes
- Additive: no gate, script, or existing manifest changes. The interview strengthens the inputs the
  existing gates (oracle, technique-coverage, blocked-critical) already enforce.

## [2.40.0] - 2026-09-30

### Added (M2–M5 — coverage scaling, completing the series started in 2.39.0)
- **M2 — technique-as-quota (`verify-coverage.sh`).** When an **enumerable** technique
  (`decision-table`/`state-transition`/`pairwise`/`boundary`) is used in `## Items`, the manifest's new
  **`## Technique coverage`** section must carry a **numeric** claim for it (N rules / V+I transitions /
  N cases / N classes). Fails closed if the section is missing or the claim states no number — so a
  complex space can't collapse to one check. Structural only; the number's arithmetic is the step-6.5
  review's call. Non-enumerable techniques (`equivalence`/`use-case`/`error-guessing`/…) need no row.
- **M3 — `scripts/blast-radius.sh <branch> [base]`.** Lists the **callers of each changed symbol**
  (reverse-dependencies) so the change's blast radius surfaces as **regression** items instead of being
  forgotten. Advisory (not a gate); portable recursive grep, excludes tests/vendored code. Also a
  `--surfaces <file> [--root <dir>]` mode for tests.
- **M4 — `branch-diff.sh` prints a `scale:` summary** (files, ±lines, **behaviour-surface count**) so the
  checklist is right-sized to the change's magnitude — the surface count is the floor the checklist must clear.
- **M5 — step-6.5 completeness critic strengthened** with coverage-scaling semantic checks: a mapped
  surface whose item doesn't actually exercise it, an enumerable technique whose numeric claim is wrong/
  hand-wavy, a blast-radius caller that never became a regression item, a checklist implausibly small for
  the `scale:` count. The gates are structural; this is the semantic backstop.

### Changed
- Manifest template gains the `## Technique coverage` section; `test-iteration` step 2 reads the `scale:`
  floor, step 6 runs `blast-radius.sh`, step 5 requires a numeric claim per enumerable technique, and the
  6.5 review checks all of the above. README updated with the two new scripts + the quota rule.

### Notes
- **Breaking for manifests that use an enumerable technique:** they now need a `## Technique coverage`
  section with a numeric claim per such technique, or `verify-coverage.sh` fails. Manifests using only
  non-enumerable techniques are unaffected.
- Completes the coverage-scaling series (M1 shipped in 2.39.0 as the Test-Gap gate).

## [2.39.0] - 2026-09-30

### Added (M1 — Test-Gap gate: coverage now scales to the diff)
- **`scripts/changed-surfaces.sh <branch> [base]`** — enumerates the **changed behaviour-surfaces** of a
  diff (a changed non-noise file, or `file::function` where git names the hunk), filtering
  docs/tests/generated/lockfiles/migrations. Deterministic (git's own diff + hunk-context output, no
  bespoke language parser), so the surface list is stable run-over-run. A `--diff <file>` mode parses a
  saved unified diff (used by the self-tests).
- **`scripts/verify-gap.sh <manifest> <surfaces-file>`** — the **Test-Gap coverage gate**. Fails closed if
  the manifest's new **`## Changed-surface coverage`** table lacks a row for any changed surface (unmapped),
  or a row has no covering item ID and no reasoned `N/A`, or names an item absent from `## Items` (dangling).
  This directly closes the "2000 lines of change → 5 checks" hole: coverage scales with the diff. Structural
  only — whether the mapped items *truly exercise* the surface is the step-6.5 review's call. Grounded in
  Test-Gap Analysis (Amann/Jürgens: >55% of changes ship untested, 70% of field bugs trace to those gaps)
  and patch/diff coverage (diff-cover, Codecov patch).

### Changed
- **`finalize-gate.sh` runs the GAP gate at merge** when the run-state declares a frozen `surfaces` path —
  a `git merge`/`push`/`gh pr merge` is blocked (exit 2) if any changed surface is untested. Backward-
  compatible: a legacy run-state without `surfaces` skips GAP, exactly like the sidecar gates.
- **`qa-bundle.sh`** now emits a canonical `SURFACES:` path (`<bundle>/surfaces.txt`) for the frozen list;
  `surfaces` stays optional in `state validate` so existing run-states keep validating.
- **`test-iteration`** step 6 freezes `changed-surfaces.sh` output and maps every surface to ≥1 item; step 7
  records the `surfaces` path in `.claude/qa-run.json`; the manifest template gains the
  `## Changed-surface coverage` section; step 9 and the merge-gate re-check `GAP-OK`. README updated.

### Notes
- **Backward-compatible:** the GAP gate only engages once a run freezes a `surfaces` list — no existing run,
  manifest, or run-state is invalidated by upgrading.
- Follow-ups tracked for this series: M2 (technique-as-quota), M3 (blast-radius→regression enumeration),
  M4 (diff-scale signal at triage), M5 (Test-Gap completeness critic).

## [2.38.0] - 2026-09-29

### Added (test-design techniques — declared per item and gate-enforced)
- **Broadened `references/test-design-techniques.md` beyond EP/BVA/pairwise** to the full ISTQB black-box +
  experience-based set: **decision tables** (condition/business-rule combinations — ≥1 test per feasible rule,
  drop infeasible, merge don't-cares), **state-transition testing** (statuses/lifecycles/state machines — with
  the all-states / valid-transitions (0-switch) / all-transitions / N-switch coverage criteria, incl. attempting
  invalid transitions one-per-test for money/state changes), **use-case/scenario testing** (basic + alternative +
  exception flows), and **error guessing / classification tree**. Each technique carries a per-technique coverage
  claim and a selection guide keyed to the shape of the change. Grounded in ISTQB CTFL §4.2/§4.4, the ISTQB
  Glossary, and ISO/IEC/IEEE 29119-4.
- **New `Technique` column in the frozen checklist manifest** (`## Items`) — every check names the test-design
  technique that produced its values/combinations/sequences. Mirrored as a `technique` field in `manifest.json`.

### Changed (a declared technique is now a coverage gate)
- **`verify-coverage.sh` fails closed** if the `## Items` table has no `Technique` column, or any item leaves it
  blank/placeholder, or names a value outside the recognized vocabulary (`equivalence`, `boundary`,
  `decision-table`, `state-transition`, `use-case`, `pairwise`, `error-guessing`, `classification-tree`,
  `exploratory`, or `n/a — <reason>`). A bare `manual`/`tested it`/`-` is rejected, so "I tested a few
  values/combos" can no longer pass for coverage. This is **structural only** (a recognized technique is
  declared); whether it's the *right* technique for the feature stays a semantic judgement at the step-6.5
  independent review — the same gate/prose split as the oracle-independence check.
- **`test-iteration` step 5** now picks the technique from the shape of the change and tags each manifest item;
  the manual-checklist and manifest templates, `test-oracle.md`, and `README.md` reflect the new column and gate.

### Notes
- **Breaking for in-flight manifests:** a manifest frozen before this release has no `Technique` column and will
  now fail `verify-coverage.sh` — add the column (one recognized value per item) to re-green the gate.

## [2.37.0] - 2026-08-28

### Fixed (gate localization — English-heading coupling false-blocked real non-English reports)
- **`verify-report.sh` / `verify-coverage.sh` no longer hard-code English section headings.** Dogfooding the
  gates on a real Russian project surfaced a **false-block**: a complete, GO report in the project's own format
  (`## Результаты по чек-листу`, `**Вердикт:**`) FAILED `verify-report` because the gate only recognized
  `## Checklist results` / `**Verdict:` — the results table was "not found" and a perfectly-tested feature would
  be blocked at merge. The section/label anchors (results section, prior-test basis, found-bugs, verdict,
  not-executed value) are now **EN + RU by default and env-configurable** (`QA_RE_RESULTS`, `QA_RE_PRIOR`,
  `QA_RE_VERDICT`, `QA_RE_FOUND`, `QA_RE_BASIS_VALUE`, `QA_RE_NOTEXEC`), byte-safe (no Cyrillic char classes,
  which break in C-locale awk/grep). A Russian-headed report following the template now passes; the
  not-executed / clean-GO checks work in Russian too.
- **Oracle tripwire de-English-centered.** `verify-coverage`'s code-as-oracle tripwire matched only English
  phrasings, so a Russian source like `hotCutoff() не вычитает (код)` slipped through as "independent". Added the
  common Russian code-as-oracle phrasings (still best-effort per 2.35.0 — true independence stays the step-6.5
  semantic check).
- Pinned by tests: RU-headed report passes; RU clean-GO over `не выполнен` blocks; RU `(код)` tripped; RU results
  heading matched for coverage. English behavior unchanged. (Manifest headings `## Items`/`## Journeys`/`## Context`
  stay English — skill-generated — and can be env-extended later if a team localizes the manifest too.)

## [2.36.0] - 2026-08-28

### Added (close the md↔json seam in the flow)
- **Sidecar consistency gate** (`scripts/verify-sidecars.sh` + `finalize-gate.sh` + `test-iteration` step 9). The
  markdown gates (context/report/coverage) read `manifest.md` / `report.md`; the evidence gate reads
  `manifest.json` / `report.json`. Nothing cross-checked the two, so a run could drift the sidecars out of sync —
  an item present in one accounting with a different ID or missing from the other — and **every gate would still
  pass, each on its own half of the picture**. `verify-sidecars.sh` fails closed when the item IDs (`## Items` ↔
  `items[].id`) or result IDs (`## Checklist results` ↔ `results[].itemId`) disagree across md and json. Wired
  into the merge-gate for sidecar-aware runs (now `CONTEXT-OK · REPORT-OK · COVERAGE-OK · SIDECARS-OK ·
  EVIDENCE-OK`), with its own test suite (match, md-only item, json-only item, report mismatch, unparseable json,
  numeric-vs-string IDs). Structural (same IDs), not semantic.

## [2.35.0] - 2026-08-28

Self-audit fixes — addressing four "done badly" findings in one pass before a real-world validation run.

### Added
- **Progressive-disclosure is now an explicit imperative** (`test-iteration/SKILL.md`). Slimming the skill moved
  method into `references/*.md`, but nothing made the model *open* them — so half the methodology risked being dead
  prose it never read. Steps now open with a "**`Read` the reference before the step that needs it**" block that
  names which file to load before which step (test-oracle → step 5/8, test-design-techniques → step 5,
  verifier-reliability → 4.5/6.5/8.5, test-data-management → step 6/8, the domain pack → step 5, the templates when
  building each artifact). A link you didn't open is guidance you didn't get.
- **The honest limit of verifier-reliability is stated** (`references/verifier-reliability.md`). Probe-gating and
  the completeness review are prompted of the same kind of model whose unreliability they address, so "probe: ✓"
  is only as trustworthy as any other LLM assertion. The reference now says so plainly and requires the probe to
  be **executable** (a real command whose raw output is captured as an artifact), not a claim — the guardrails
  raise the floor, they don't seal the ceiling; only a runnable check is proof.

### Fixed (the oracle gate was a blacklist masquerading as a structural guarantee)
- **`verify-coverage.sh` oracle check no longer over-claims.** The v2.31.0 "oracle gate" tripped only a fixed
  blacklist of phrasings, so `matches current behavior` / `= system output` / `per the running app` — all literally
  "the code is its own oracle" — sailed through as "independent". That repeated the exact blacklist-vs-whitelist
  antipattern this repo fixed for skip statuses in P0, and dressed a semantic property (is the source *really*
  independent?) as a structural gate, giving false confidence. Now stated honestly: the gate is **structural only**
  (column present + non-empty) plus a **best-effort tripwire** for blatant code-as-oracle phrasings (widened to
  catch the paraphrases above); the header comment, the failure message, and the `COVERAGE-OK` line all say so.
  **True independence is verified semantically at the step-6.5 review** (per this repo's "gates check completeness,
  prose/review checks semantics" rule) — the review prompt now explicitly flags a `spec §4` that cites no spec, a
  "hand calc" with no arithmetic, or an "invariant" that just restates the code.
- **Fixed a false-green test case.** The P0 disguised-skip test iterated a status of `n/r`, whose `/` made the
  fixture path a non-existent directory, so the case passed on "report missing" rather than on the status check.
  Replaced with `pending`.
- **Validated the CI example's logic** (`examples/ci/README.md`). The `qa-gate.yml` state-parsing (`jqr`) and
  gate-invocation were run locally against a real bundle (green manifest+report → `fail=0`, red gate → `fail=1`);
  its README now records that status honestly and still flags that a live GitHub Actions smoke-test is recommended
  before relying on it as a required check.

## [2.34.0] - 2026-08-28

### Changed (reduce instruction bloat — keep the whole contract executable)
- **Slimmed `test-iteration/SKILL.md`** without dropping any of the contract. Six sessions of additions (API-first,
  adversarial 4.5, oracle, combinatorial, verifier-reliability, TDM) had grown the principles and steps to the point
  where the sheer length risks the model not carrying out the whole thing. Merged the duplicated "do everything
  yourself" + "API-first" principles into one, and compressed the oracle / verifier-reliability principles and the
  4.5/6.5/8.5 probe wording to the imperative — the detailed "why/how" already lives in the dedicated references
  (`test-oracle.md`, `verifier-reliability.md`), which the slimmed text links to. No gate, step, or enforcement was
  removed; every reference link resolves and all shell suites pass.

## [2.33.0] - 2026-08-28

### Added
- **Test-data management lifecycle** (`test-iteration` steps 6/8 + new `references/test-data-management.md` +
  checklist template). The skill mandated a fresh subject per scenario but never spelled out the rest of the
  lifecycle that implies — and poor test data is the #1 cause of flaky results (~40% of failures) with ~70% of
  teams having no strategy. Now covered: **identify → provision safely → isolate per run → validate → execute →
  teardown/retire**. Provision synthetic / freshly-created data (never a raw production copy — masked non-prod
  subset only if production-shape is needed, aligning with the never-touch-production rule); **isolate per run**
  (the highest-leverage fix for flaky); and — the step everyone skips — **tear down what you created** (API
  delete / rollback / snapshot reset) so staging doesn't rot into false positives for the next run. The
  checklist's Test-data preconditions table gained a matching **teardown** column, making creation and cleanup one
  decision.

## [2.32.0] - 2026-08-28

### Added (harden the weakest link — the LLM verifiers the whole skill relies on)
- **Verifier-reliability discipline** (`test-iteration` steps 4.5/6.5/8.5 + new `references/verifier-reliability.md`).
  The skill leans on LLM subagents to verify (completeness review, critical-path re-execution, adversarial pass),
  and recent research documents their specific failure modes: **silent omission** (misses ~6–7× more than it
  over-flags), **run-to-run non-determinism** (a lone verdict is often noise; temperature is deprecated on current
  models, so "pin the knobs" no longer applies), and **over-correction / hallucination** (a break or bug it
  invented). Three mitigations are now wired in:
  - **Probe-gate the verifier on a known-correct control.** 8.5's blind re-run must reproduce a known-outcome
    control (known-good green / known-bad red) before its `agree` counts; 6.5's review is handed a **planted known
    gap** it must surface, or it isn't trusted. "The verifier was itself verified" is recorded.
  - **Surface disagreement instead of averaging it.** On a borderline critical item where the blind run disagrees
    with the executor, take one more independent sample, go with the majority, and record the disagreement rate.
  - **Filter over-reporting through execution.** A 4.5 "break" the subagent asserts but can't reproduce with a
    test that actually goes red is a hallucination — discarded, not filed. A review finding must name file:line +
    a concrete failure scenario.
  Grounded in the LLM-as-judge / oracle literature (silent-omission, temperature-reproducibility, and
  code-reviewer-reliability studies). A new principle states it: the verifier is the weakest link — verify it too.

## [2.31.0] - 2026-08-28

### Changed (close the gap: the oracle rule is now a mechanical gate, not just prose)
- **`verify-coverage.sh` now enforces the independent oracle structurally.** v2.29.0 added the test-oracle
  discipline as prose + an `Expected source` manifest column, but no gate checked it — so it rested entirely on
  the LLM completeness review, the least reliable link. `verify-coverage.sh` now fails closed if the `## Items`
  table has no `Expected source` column, if any item's expected source is empty/placeholder, or if it names the
  implementation itself (`whatever the code returns`, `returned by the impl`, `same as the code`, …). A green
  observation checked only against the code's own output can no longer reach a merge. Enforced at approval and
  re-checked by the merge-gate hook. New tests pin each case (no column, empty source, impl-as-oracle, and a
  valid metamorphic-rule source).

## [2.30.0] - 2026-08-28

### Added
- **Combinatorial test-design techniques — choose inputs and combinations on purpose** (`test-iteration` step 5 +
  new `references/test-design-techniques.md` + checklist template). "Coverage is what you executed" is only honest
  if you also chose *which* values and *which* combinations to run. The skill now composes three techniques:
  **equivalence partitioning** (one representative per class, not every value), **boundary value analysis**
  (min−1/min/max/max+1), and **pairwise / combinatorial** (t=2 covers most interaction defects at a fraction of the
  exhaustive cost; t=3 for a known-risky trio like `auth-state × role × feature-flag`). For a change with ≥3
  interacting parameters/flags, "tested a few combos" or attempting the full product is replaced by a generated
  pairwise set with impossible combinations excluded by constraints — and the coverage claim is recorded
  ("pairwise over {…}, N cases, all 2-way pairs"). Grounded in ISTQB / ISO-IEC-IEEE 29119-4 / NIST combinatorial
  studies. A silent "tested the main combinations" is a gap the step-6.5 review flags.

## [2.29.0] - 2026-08-28

### Added
- **Test-oracle discipline — the expected result must be derived independently of the implementation**
  (`test-iteration` SKILL.md + new `references/test-oracle.md` + manifest/checklist templates). The skill already
  refused code-read/mocked evidence for a runtime AC; this closes the matching hole on the **expected** side. If
  "expected" is just "whatever the code/dev returned", a green check only proves the code agrees with itself — a
  mock one level up. For any computed / money / aggregated / state-transition AC, the expected value is now derived
  **before the run from a source that isn't the implementation** (spec/formula, hand calc, known invariant,
  reference implementation, trusted historical figure) and its source is recorded; the pass is "raw observation ==
  independently-derived expected", not "a number came back and it looks plausible".
- **Metamorphic / property invariants for oracle-hard cases.** When the correct output genuinely can't be
  pre-computed (search relevance, ML output, complex transforms, non-deterministic order), the skill now falls back
  to asserting an invariant / input→output relation (conservation, idempotence, round-trip, monotonicity,
  permutation-invariance, cross-path consistency, bounds) instead of "looks reasonable".
- **Enforced across the workflow, not just stated:** step-5 triage defines the oracle per check; the manifest and
  checklist carry an `Expected source (independent of the impl)` column; step-6.5 completeness review flags any
  computed/money/state item whose expected isn't independently derived (nor covered by a metamorphic invariant);
  step-8 execution and the step-9 self-audit bucket a `pass` only when the observation matches that independent
  expected / the invariant holds.

## [2.28.0] - 2026-08-28

### Added
- **CI workflow for the plugin itself** (`.github/workflows/tests.yml`) — runs the shell test suites,
  syntax-checks every script, validates the plugin/marketplace/hooks JSON, and asserts `plugin.json`'s
  version has a matching CHANGELOG section, on every push/PR to `main`. Enforcement no longer depends on a
  maintainer remembering to run `run-all.sh` locally.
- **CI enforcement example for user projects** (`examples/ci/qa-gate.yml` + `examples/ci/README.md`) — re-runs
  the QA gates (`verify-context`/`report`/`coverage`/`evidence`) in CI as a required status check. This is the
  real answer to a local-only hook's limits (a deleted run-state, a merge via the GitHub button / a non-Bash
  tool / a command outside the hook regex): enforcement moves to branch protection, which the agent can't bypass.
- **`uninstall.sh`** — reverses `install.sh`, removing only the symlinks that point back into this repo (a
  same-named skill from another source is left untouched). Previously there was no documented removal path.

### Changed
- **README metadata synced** — version badge corrected (was stale at `2.21.1`), the placeholder install-count
  TODO removed, and the merge-gate section now points at the CI enforcement example and the repo's own CI.

## [2.27.0] - 2026-08-28

### Added
- **Domain pack: `authorization-tenancy`** (`skills/test-iteration/references/domain-packs/authorization-tenancy.md`) —
  the highest-value missing domain. `auth-sessions` covered login/session/token lifecycle but nothing on
  **authorization**: horizontal privilege escalation / IDOR (object-level access), vertical privilege escalation
  (function-level access, role tampering via mass assignment), **multi-tenant data isolation** (cross-account/tenant
  read-write, aggregation leaks), indirect leaks & enumeration oracles, and token/scope enforcement. Grounded in
  OWASP A01:2021 and the OWASP API Security Top 10 (BOLA/BFLA/mass assignment). The pack's method matches the
  project's unbiased-verification rule — test with two freshly-created subjects (A, B, admin) and read out what each
  actually sees, attacking across the boundary before confirming the deny. Registered in the pack table + step-5
  domain detector.

## [2.26.0] - 2026-08-28

### Fixed (tool discovery — stop hard-coding tool names that don't exist on most installs)
- **`jira-context` now discovers the Jira get-issue tool by capability instead of a single hard-coded name.**
  It previously did `ToolSearch select:mcp__plugin_atlassian_atlassian__getJiraIssue` and called `getJiraIssue` —
  a name that doesn't match the community `mcp-atlassian` server (`jira_get_issue` / `mcp__jira__*`) present on
  many installs, so a working Jira MCP was silently skipped and the run fell to manual paste. It now keyword-searches
  (`ToolSearch query:"jira get issue"`) and calls whatever get-issue tool returns, any namespace. The AC custom-field
  step is likewise discovery-based, not a hard-coded `getJiraIssueTypeMetaWithFields`.
- **`branch-review` no longer names a specific (non-existent) reviewer plugin.** The chain referenced
  `ruflo-core:reviewer` / `ruflo-security-audit`, which exist nowhere in the repo — dressing a 2-tier chain
  (`/code-review` → subagent) as 3. It now says "an installed specialized review/security plugin, if any" and
  requires recording **which tier ran** (specialized / built-in / subagent), so a report can't imply a specialized
  pass when only the bare-install fallback fired.
- **`qa-research` now emits the same evidence vocabulary as `test-iteration`.** It tagged checks `evidence: static`,
  a value absent from the evidence enum (`observed-data`/`api-response`/`log`/`code-read`/`unit:mocked`/`unit:integration`),
  so a `static` check didn't map onto the report's evidence column or `verify-evidence.sh`. `static` is now `code-read`,
  and the skill points at the shared vocabulary so a check drops straight into the evidence-gate.

## [2.25.0] - 2026-08-28

### Fixed (gate hardening — closes evasion paths in the enforcement layer)
- **`verify-coverage.sh` now whitelists terminal buckets instead of blacklisting two words.** Coverage
  previously treated only `not executed`/empty as a skip, so a status of `skipped`/`deferred`/`wontfix`/`later`
  sailed through as "done". It now accepts only `pass`/`fail`/`blocked`/`flaky`/`N/A` and fails on anything else —
  the "no item skipped under any pretext" guarantee is now real, not a keyword denylist.
- **`verify-report.sh` no longer keys completeness on a leading digit.** A non-numeric item ID (`A1`, `#1`) used
  to skip the empty-cell/placeholder check entirely; data rows are now detected by table position (not header, not
  separator). The clean-GO-over-`not executed` check also no longer requires the rigid `**Verdict:` prefix — a
  `## Verdict\nGO`, `Result: GO`, or emoji verdict is recognized too.
- **`verify-evidence.sh` normalizes the pass token and authenticates the acceptance-test escape hatch.** Keying the
  requirements on the exact string `pass` let `passed`/`PASS` skip the raw-quote, runtime-evidence, and
  corroboration checks — now any `pass*`/`ok` spelling triggers them. A self-asserted `acceptanceTestEquivalent`
  no longer bypasses independent corroboration unless it is backed by a real artifact ref or an explicit
  `acceptanceTestRef`.
- **`finalize-gate.sh` — an empty `reportJson` can no longer silently disable the evidence gate.** The evidence gate
  ran only when *both* sidecar paths were non-empty, so an empty `reportJson` in the (agent-written) run-state
  opted out mid-run. A sidecar-aware run-state (schemaVersion or any sidecar declared) now hard-requires both JSON
  sidecars + the artifacts index and blocks the merge otherwise. Legacy `{manifest,report,branch}` states are
  unchanged and still skip the evidence gate.
- **Each closed bypass is pinned by a new test** (`verify-coverage`/`verify-report`/`verify-evidence`/`finalize-gate`
  test suites): disguised-skip statuses, alpha-ID rows, reformatted verdicts, `passed`-variant, unbacked
  `acceptanceTestEquivalent`, and empty-`reportJson` opt-out.

## [2.24.0] - 2026-08-28

### Added
- **Adversarial break-it pass — a subagent whose sole goal is to prove the service breaks** (`test-iteration`
  step 4.5). A fresh `general-purpose` subagent attacks the whole service the change touches on staging (data
  loss/corruption, concurrent-action-in-the-window, boundary/zero, compensation/retry mid-run,
  out-of-order/duplicate/partial-failure, auth/tenant-isolation bypass, resource exhaustion) and, for **every
  attack that lands, reproduces it as a runnable black-box test** — it **fixes nothing** (a landed break is a
  finding, not a repair). Every returned attack (landed → FAIL-candidate item with its reproducing test;
  not-landed → hardening/regression check) is folded into step 5's failure-modes and becomes a checklist item —
  none dropped.
- **Adversarial is now a gated `## Context` block** (`scripts/verify-context.sh` + manifest template). Alongside
  Discussion / Prior-tests / Research, the manifest must carry a filled `### Adversarial` block (attacks
  dispositioned, or an explicit `no attacks landed` after a real pass). `verify-context.sh` fails closed if it's
  missing or empty, so the break-it pass is a **non-skippable input** — enforced at approval and re-checked by the
  merge-gate hook, not left to prose.

### Changed
- **API-first is now an explicit principle** (`test-iteration` SKILL.md). Anything reachable through the API is
  exercised **and** observed through the API; `tinker`/`repl`/`cli` (or the browser/UI) is a fallback of last
  resort — only when the behaviour genuinely can't be triggered or verified via the API, and never to reconstruct
  the whole flow. The adversarial pass follows the same rule.

## [2.23.0] - 2026-08-19

### Added
- **Structured evidence gate — machine-readable QA sidecars enforced at the merge** (`scripts/verify-evidence.sh`
  + `scripts/qa-bundle.sh`). Alongside the human-readable `manifest.md` / `report.md`, a run now emits JSON
  sidecars (`manifest.json`, `report.json`, `artifacts.json`) co-located in a canonical bundle dir
  (`runs/<task>/<run>/`). `verify-evidence.sh` validates the sidecars structurally: a runtime-behaviour AC
  must have real `observed-data`/`api`/`log` evidence (not `code-read`/`unit:mocked` alone), each critical-path
  `pass` must be corroborated by the step-8.5 independent re-run (or superseded by an `acceptanceTestEquivalent`
  black-box test), every result row must carry a non-empty `rawQuote` or a valid `artifactRef`, and referenced
  artifacts must exist in the index. `qa-bundle.sh` owns the canonical bundle paths + active run-state.
- **Merge-gate now enforces `EVIDENCE-OK`** (`scripts/finalize-gate.sh`). When a run-state declares the JSON
  sidecars, the PreToolUse hook runs `verify-evidence.sh` in addition to `CONTEXT-OK` / `REPORT-OK` /
  `COVERAGE-OK`, and blocks the merge if a declared sidecar or the artifacts index is missing on disk. Fully
  backward-compatible: the legacy `{manifest, report, branch}` run-state shape still works and skips the
  evidence gate, so existing runs are unaffected.

### Changed
- **`test-iteration` step 7/8/8.5/9 now write both markdown and JSON sidecars** (`skills/test-iteration/SKILL.md`
  + manifest/checklist/report templates). Step 7 creates the bundle via `qa-bundle.sh` and records the richer
  sidecar-aware run-state; steps 8–9 persist each execution record, the AC matrix, and the independent
  re-execution results into `report.json` keyed by the same item / AC IDs used in the markdown. Templates gained
  `AC refs` and stable-ID/sidecar guidance so the two surfaces stay in lockstep.

## [2.22.0] - 2026-06-07

### Added
- **Confidence ledger — a trust metric for lowering human presence on a task class** (`scripts/confidence.sh`
  + `skills/test-iteration/references/confidence-ledger.md`). A per-component markdown ledger of QA outcomes:
  step 9 records a clean GO, step 12 records an escape (which resets the streak). The *streak* — clean GOs in
  a row since the last escape — is the signal that the agent layer handles that task class reliably. Step 1
  reads `confidence.sh suggest` and, on a long streak, **offers** the user a lower-presence / auto-approve run
  at step 7. Lowering presence is always the user's explicit opt-in, and the merge-gate hook still enforces
  `CONTEXT-OK + REPORT-OK + COVERAGE-OK` regardless — confidence lowers ceremony, never the safety floor.
  Plain markdown + awk, same shape as `learned-checks.sh`; 17 self-contained tests in `scripts/tests/`.

## [2.21.1] - 2026-06-06

### Changed
- **README reworked for clarity and conversion** — a value-prop lead ("won't rubber-stamp green tests"),
  a Why / What-it-does framing, a flow diagram, badges, and a placeholder for a merge-gate demo GIF.
  Install is surfaced up top, with the skills CLI (`npx skills add`) as the recommended cross-agent
  method alongside the plugin marketplace; install options were renumbered accordingly.
- **`test-iteration` description** now front-loads triggers (pre-merge, Claude Code, Jira AC) and the
  evidence-gate differentiator, so the skill triggers more reliably and reads better in marketplace
  listings. Docs/metadata only — no behavior change.

## [2.21.0] - 2026-06-05

### Added
- **Learning loop — the QA process gets smarter run-over-run from past checklists/reports (no model
  training).** New `scripts/learned-checks.sh` maintains a growing, project-level store
  (`<test-docs>/learned-checks.md`) of checks distilled from **real outcomes**: a defect that escaped a
  GO, or a killer item that proved its worth across runs. The loop:
  - **Write (step 12):** an escape / recurring killer item is distilled into a learned-check row
    (`learned-checks.sh add`), alongside the existing escaped-defects log.
  - **Read (step 5):** the checklist build pulls the rows matching the changed components
    (`learned-checks.sh match`) and folds every match in — so a check that caught a bug re-enters every
    relevant future run instead of being re-derived from a blank slate.
  - **Enforce (step 6.5):** the independent completeness review is given the matching learned checks and
    flags any not folded into the checklist.
  This is **in-context learning + a curated store**, not fine-tuning — plain markdown + `grep`, no
  embeddings (add those only if the store outgrows keyword `match`). See `references/learned-checks.md`.
  - **Backfill from history:** `learned-checks.sh scan <test-docs-path>` mines the *existing* corpus of
    past reports (every `## Found bugs` block) for candidates, so the store can be seeded from history in
    one pass rather than only learning from new runs forward; you then curate the recurring/escaped ones
    into `add`. 18 tests total.
  - **`/learned-backfill` skill** — a one-shot command that wraps the backfill end-to-end: resolve the
    test-docs path → `scan` → curate the recurring/GO-escaped candidates → **pause for your approval** →
    `add`. "Learn from old data" in a single invocation; run once, then the going-forward loop continues.

## [2.20.0] - 2026-06-05

### Added
- **System input-guidelines gate (`verify-context.sh`) — the front-loaded steps become non-skippable
  invariants, not prose.** The manifest opens with a `## Context` block the agent fills by running the
  *tools*, and the gate fails closed (and the merge-gate hook re-checks) unless each block has real
  content: **`Discussion`** = the *fetched* GitHub PR + Jira comments (guideline 1 — read the comments,
  not "I read them"); **`Prior tests`** = a `FRESH`/`RE-TEST` basis from `prior-tests.sh` (guideline 4 —
  a re-test builds on the old runs); **`Research (Exa)`** = the Exa findings (guideline 2 — always
  research; journey-rooting in `verify-coverage.sh` enforces "user-flow first, code-branches under it").
  Guideline 3 (never skip a checklist item) is the manifest/coverage/required gates already in this
  release. `CONTEXT-OK` is now required for a clean GO and is enforced at the merge wall. 8 tests.
  **Honest limit:** guarantees the inputs were *gathered and present*, not that the agent *absorbed*
  them — that stays the human approval gate.
- **Merge-gate hook — enforcement moves OUT of the agent's step list, so a checklist item can't be
  skipped even if the agent skips the gate.** The step-9 gates only bind if the agent remembers to run
  them; a negligent agent could skip the gate itself. This ships a **PreToolUse hook**
  (`hooks/hooks.json` → `scripts/finalize-gate.sh`) that Claude Code fires *before* a branch-finalizing
  command (`git merge` / `git push` / `gh pr merge`) and **blocks it with exit code 2** unless
  `CONTEXT-OK` + `REPORT-OK` + `COVERAGE-OK` all pass. It's outside the agent's token stream — the
  agent cannot talk past it (per Anthropic issue #39851: prose "NEVER skip" is bypassable; an exit-2
  PreToolUse hook is the only reliable Claude Code block). It is a **no-op unless a QA run is in
  progress**: the skill writes a run-state file (`.claude/qa-run.json`, manifest + report paths) at
  steps 7/9, and the hook only engages when that file exists — so ordinary pushes outside a QA run are
  never touched. Once a run is started, its branch cannot be merged with a skipped/not-executed
  checklist item, ungathered context, or an incomplete report. 8 hook tests.
  - **Disclosure:** this plugin now ships a hook that can block `git merge`/`push`/`gh pr merge` while a
    QA run is active. If your project merges via PR/CI rather than locally, retarget the matcher in
    `hooks/hooks.json` (documented in `scripts/finalize-gate.sh`).
  - **Honest limit:** guarantees an active QA run can't be merged until the gates are green; a fully
    adversarial agent deleting `.claude/qa-run.json` is out of scope (forbidden at the prompt level) —
    this stops the *negligent* skip, which is the actual recurring failure.
- Fixed `verify-coverage.sh` to locate the manifest's Journey column by header (was positional col-2),
  so it survives the new `Must` column.

## [2.19.0] - 2026-06-04

### Added
- **Frozen checklist manifest + `verify-coverage.sh` — kills the two recurring escapes: skipped
  items and code-rooted checklists.** Both are *structural* set-membership checks (not the semantic
  parsing reverted in 2.18.0), so they bind reliably:
  - The approved checklist is emitted as a **frozen manifest** ([checklist-manifest-template.md]) —
    **journeys defined first** (named actor → action → observable outcome), then **items each with a
    stable ID and a journey ref**. Frozen at step-7 approval; it's the contract.
  - `scripts/verify-coverage.sh <manifest> <report>` set-diffs item IDs: **any approved ID with no
    result row in the report fails the verdict** (a skipped item can't go silently missing), and **any
    item with no journey / a manifest with no journeys fails** (a checklist built from code concerns
    instead of user journeys is rejected by construction). Drift (rows added during the run) is a NOTE,
    not a failure. The report's `#` column reuses the manifest IDs verbatim so the diff matches.
  - Wired into steps 6 (emit manifest), 7 (freeze on approval), 9 (run alongside `verify-report.sh`;
    `COVERAGE-OK` is now required for a clean GO). 8 new tests.
  - **Honest limit:** this guarantees no item *disappears* and the checklist *is* journey-rooted; it
    does not prove a `pass` is truthful or a journey is genuine — that stays the evidence self-audit +
    the step-6.5 independent reviewer + the human verdict.
- **Every approved checklist item is non-skippable (no "important vs optional" tier).** Rather than a
  per-item must-pass flag, `verify-coverage.sh` now fails the verdict if any approved manifest item is
  **missing a result row OR marked `not executed`** — once a check is in the approved contract it must be
  run (or `blocked` with a documented attempt), never silently skipped. Pure structural set-membership +
  status check (no semantic parsing); the manifest is approved by the user, so the contract is theirs.
  Backed by a 4-agent research fan-out (orchestration / aviation+surgical checklists / policy-as-code /
  LLM reliability) that converged: a step is never skipped only when something *outside the LLM's tokens*
  blocks progress without a proof artifact — prose never binds (the hard block is the merge-gate hook,
  below). **Honest limit:** guarantees a checklist item is *present and executed*, not that its `pass` is
  truthful — that stays the step-8.5 independent re-run + the human verdict.
- **Independent re-execution of the critical path (step 8.5) — unbiased corroboration of a `pass`.**
  A fresh blind subagent re-executes the critical-path / money-state items from the frozen manifest
  (commands only — no sight of the primary run's results or reasoning) and returns raw outputs; each
  critical `pass` must be **corroborated by the independent re-run** (outputs agree), or the
  discrepancy is a **GAP** that blocks a clean GO. New report section *Independent re-execution*, and
  the verdict now requires critical-path corroboration. **This is strong corroboration, not a hard
  guarantee** (both are LLMs) — the only hard guarantee is a runnable black-box acceptance test for
  the flow (green/red by code), which supersedes this step where it exists; that bridge is the next
  step (needs staging access).

## [2.18.0] - 2026-06-04

### Changed
- **Reverted the script-level enforcement gates added in 2.17.0; kept their principles as prose.**
  An independent audit found the 2.17.0 approach net-negative: making `verify-report.sh` parse
  markdown tables to enforce *semantic* QA rules (evidence-gate, clean-GO self-audit, Research ledger,
  Trigger column) was **brittle and gave false confidence** — verdict detection keyed on a `**Verdict:**`
  line the template doesn't force (so the clean-GO gates silently no-op on the template's own shape),
  substring matches like `ev ~ /api/` fired on "r**api**d", and column reads were positional. It also
  **re-grew the "wall of prose"** the 243→111 consolidation removed (the same rule restated 4–7×) and
  forced **mandatory Research-ledger + Trigger columns onto every report**, contradicting the skill's own
  right-size principle. So `verify-report.sh` returns to its honest role — checking that a report is
  **structurally complete** (nothing blank/placeholder), not semantically correct — and the four
  principles are kept as **one prose anchor each**, not a bash gate:
  - **A user-facing change isn't closed by green code checks.** Mandatory core: a runtime/user-facing AC
    is closed on a live observation (`observed-data`/`api`/`log`), never on `code-read`/`unit:mocked`/`repl`
    alone (the evidence-gate + self-audit prose already in step 9 carry this).
  - **`repl`/`cli`/DB are supporting tools, not the flow-driver.** Trigger the action via the real
    entry point (UI / API as a client); never reconstruct the whole flow in `repl` (a proxy).
  - **Surfacing is not a resolution (no punt).** An approved check is executed, or `blocked` after a
    documented attempt; you ask for access to *finish* it, not for permission to ship the gap; a
    `blocked`/unrun critical-path/AC item is ⛔ NO-GO, never a deferral (deferral is for a *defect*).
  - **Research is mined into checks.** Drill the specifics with follow-up searches; disposition every
    surfaced scenario to a check or an explicit `rejected: <reason>`; step-6.5's independent review flags
    a finding that became neither.
  Net diff vs 2.17.0: **+36 / −335 lines**; `verify-report.sh` 201→95, test-report-template 182→174.

## [2.17.0] - 2026-06-04

### Changed
- **Two core rules turned from prose into mechanical gates in `verify-report.sh` — so they can't
  be skipped under "the report looks done" pressure.** Both rules already existed as guidance; they
  now fail the report closed:
  - **A user-facing change can't reach GO on green code checks.** The AC traceability evidence-gate
    is now script-enforced: an AC row marked `pass` while its Evidence is only `code-read`/`unit:mocked`
    fails the report — a runtime/user-facing AC's verdict must rest on a real observation
    (`observed-data`/`api`/`log`), never on supporting unit/repl/code checks alone. The
    live-observation clause is also written into the **non-overridable mandatory core** (step 6), and a
    clean ✅ GO now requires a **filled Pre-verdict evidence self-audit** (every `pass` row quotes its
    raw output) — both checked by the script.
  - **Research must be mined into checks, not run-and-summarized.** New **Research ledger** section
    (replaces the loose "Best practices applied" bullet list): every concrete scenario a search surfaced
    is dispositioned to a checklist item or an explicit `rejected: <reason>`. `verify-report.sh` fails a
    report whose ledger is missing, has an unfilled row, or lists no dispositioned finding (unless research
    was genuinely skipped on a bare install).
- **`qa-research` no longer treats research as one broad pass.** Added a **drill-the-specifics** step
  (a first search surfaces *names* — a mechanism, a class, a known failure mode — each gets a follow-up
  search to nail the concrete scenario) and changed the done-when: every surfaced scenario is either an
  observable `check:` or an explicit `rejected: <reason>` — silently dropping a concrete scenario, or
  pasting one summary line, is a failed research pass. Step 6.5's independent completeness review now also
  flags any research finding that became neither a check nor a recorded reject.
- Added 8 `verify-report.sh` test cases covering the new gates (evidence-gate pass/fail, self-audit
  presence + empty-quote, research-ledger missing / summary-only / placeholder).
- **`repl`/`cli`/DB are supporting tools, not the flow-driver — we are manual testers (now a hard gate).** The
  user's action is triggered through the **real entry point** (UI, or the API as a client); `repl`
  is for setting up preconditions, reading the resulting state, and isolated assists. **The whole flow
  is never reconstructed in `repl`** — calling an internal service/method stands in for the user
  (a proxy for the code path), not the user journey, so it can't close a user-facing AC. If the flow
  is API-drivable, drive it via the API yourself and let `repl` help. Enforced by a new **`Trigger`
  column** (`ui`/`api`/`command`/`db`/`n-a`) on the report's checklist results table: `verify-report.sh`
  **fails** any `pass` row with `Trigger=repl`, and fails a checklist missing the column outright.
  Also reclassified in the Principles + step 8 (5-part execution record) and named in the proxy rule.

## [2.16.0] - 2026-06-04

### Changed
- **Consolidated `test-iteration` SKILL.md (243 → 111 lines, ~9k → ~3.1k tokens).** Sixteen
  releases had grown the skill into ~12 overlapping principles and two huge steps; a wall of prose
  is harder for a model to honor under pressure, not easier. Merged the integrity cluster
  (falsify / coverage-by-execution / no-proxy / no-assumed-equivalence / live≠historical /
  honest-ledger / raw-observation) into a single **"Coverage is what you executed and observed"**
  principle, tightened steps 5 and 8, and leaned on the **scripts** (`verify-report.sh` et al.) as
  the real enforcement rather than repeating their rationale in prose. **Every gate, script, and
  rule is preserved** (verified); behaviour is unchanged. Also folds in **"read the task's
  discussion before analysing it"** as a Principle (was only reachable via step 1's full cycle, so
  ad-hoc bug-theorising skipped it).
- **Test on freshly-created subjects, not reused fixtures.** A live journey must be run on a
  newly-created subject (register a new user / create new data per scenario), not an old reused
  test account — a reused fixture carries accumulated state and hidden coupling and skips the real
  creation path; a fresh one isolates the action's effect and exercises produce-then-consume cleanly.

## [2.15.0] - 2026-06-04

### Added
- **Live journey ≠ validating against existing data (produce vs consume).** step 5 now states:
  validating a read-only feature over accumulated/historical data tests only the **consuming** half
  (does the code read/count correctly), not the **producing** half (does the user's action create
  the right state across **every** store). A journey is covered only by performing the action
  and tracing it end-to-end, or by justifying the production leg out-of-scope with evidence;
  "validated on existing data" is a proxy that silently drops the production leg → record the
  journey as `blocked`, not pass.

## [2.14.0] - 2026-06-04

### Added
- **Honest coverage ledger + no clean GO over an incomplete run.** Prevents a report presenting
  "objectively confirmed / clean" while several approved checks are unrun (the unrun work buried
  as a footnote). Now the report **leads with a coverage ledger**
  (`approved N · executed X · blocked Y · not-run Z`) before any conclusion, and `verify-report.sh`
  **fails a clean `✅ GO` that still has `not executed` rows** — unrun items must be deferred-with-
  reason (→ GO-with-deferrals) or run.
- **Work around an environment limit before accepting `blocked` (step 8).** "No data for this type
  in the window" / "no test DB" is not a stopping point — first try to make it runnable (find a
  historical period with the data, another account/seed, a read-replica) and document the attempt;
  only then is the item `blocked`.

## [2.13.1] - 2026-06-04

### Fixed
- `example-cycle.md` (the worked example) still showed the old bullet checklist with no journey —
  now consistent with 2.13.0: leads with a **User journey (the spine)** row and renders the checks
  as a **table**, so the golden example matches the directive it illustrates.

## [2.13.0] - 2026-06-04

### Changed
- **Checklist is now tabular.** The manual-checklist template's test sections (Smoke, Adversarial,
  Functional, code/security risks, Edge/negative, UX/UI, Performance, Regression) and the
  preconditions block are **tables, one row per check** — columns **# · What to check · How to run
  (exact command/UI steps/API call) · Expected · Risk · Trace** — instead of a prose bullet list
  with `→ steps → expected`. Scannable, and it forces every column (method/expected/risk/trace)
  to be filled per row. Step 6 now instructs building the checklist as tables. At execution the
  report results table extends each row with `Result · Evidence · Actual raw output`.
- **Checklist is organized BY user journey, not by code concern.** Hardens against building a
  checklist structured by *code concern* — "filters", "type mapping", "the window", "the
  optimization" — i.e. testing the code, not the feature.
  Now step 5 makes journey-first the **primary structure**: identify the user(s) — often layered
  (the end-user whose actions create the data **and** the downstream consumer of the output, e.g.
  an analyst) — and build each journey end-to-end (*actor → action → what it produces → run the
  feature → observable outcome*); technical/code-branch checks fold in as **sub-checks of a
  journey**, not standalone items. New **User journeys (the spine)** section leads the checklist
  template; a checklist organized by code concern is called out as the smell that you tested the
  code, not the feature.

## [2.12.0] - 2026-06-04

### Added
- **Adversarial-by-default testing — falsify, don't confirm.** Counters the default of confirming
  the dev's happy path on clean data (branch-by-branch), which lets interaction bugs (e.g. a
  stale-snapshot race) pass every branch in isolation while a blocker sits next to them. Now: a
  new Principle — **test to FALSIFY,
  start from "how does this lose/corrupt the user's money/data?", and run the dangerous conditions
  first** (stale cache, concurrent action in the window, negative/boundary, compensation/retry
  mid-run, out-of-order/duplicate/partial failure). Step 5 **enumerates failure modes first**
  (Exa-sourced), each becoming a high-priority adversarial check ordered before happy-path items.
  New **Adversarial / failure-mode** checklist section (run before Functional). For a money/state
  change this is mandatory — **no adversarial items = a coverage gap and a NO-GO trigger**;
  confirming each branch on clean data is not coverage.
- **Coverage is earned by execution, not reasoning (enumerate every flow).** Hardens against the
  same pattern one level up: declaring the sweep "done" before exhausting scenarios and substituting
  reasoning for a run (e.g. "operation B is just operation A"). New Principle — a coverage/
  equivalence claim is a hypothesis until executed; **no assumed equivalence between flows**
  ("X reduces to Y" must be proven via the same code path, with evidence, or both are run); the
  sweep is "done" only when the enumerated set is exhausted by execution, and finding a blocker
  doesn't end it. Step 5 now **enumerates every flow/entry point** that exercises a shared change;
  the report carries a **Flows / entry points** table (`executed` / `equivalent` / `assumed=GAP`)
  and a flow left on assumption is a NO-GO.
- **Exact repro steps per bug, enforced.** Every found bug must carry **copy-pasteable repro steps
  from a clean start** (the literal commands/requests/clicks, not a mechanism summary). `verify-report.sh`
  now **fails the report** if any bug block lacks a real numbered repro step.
- **Domain-neutral templates.** Removed project-specific examples from the generic skill content —
  the skill is distributed for any project, so step 5 and the report template use neutral
  placeholders ("list the operations THIS project has that reach the changed code"). Domain
  specifics stay in the payments pack and the worked example, where they belong.

## [2.11.0] - 2026-06-04

### Added
- **One hard boundary: never upload a file to the server** — prevents the agent `scp`/`docker cp`'ing
  probe/harness script files onto a staging container on its own initiative. The rule is precise:
  **everything a tester does is allowed**
  (`repl`, `cli`, DB changes, queries, running commands directly on the non-prod env to
  set up state, exercise the feature, and observe) — the **only** prohibition is putting a file
  onto the server/container (`scp`/`docker cp`/deploying a script/harness/probe file). Run the
  logic as a direct command instead. `test-iteration` Principles + step 8 + the evidence-gate
  now state this single rule. (Production stays fully off-limits — separate boundary.)
- **Checklist-item integrity (no proxy, no self-authorized scope cuts)** — prevents the agent
  **deciding on its own not to run an approved checklist item** (e.g. a hard-to-reproduce race),
  substituting a weaker *mechanism* proof and citing a prior cycle's "can't reproduce" as
  justification. Step 8 now states: the approved checklist is
  the contract — **do every item**; an item is `pass` only on evidence for *that* item (a
  mechanism observation does not close a scenario item — no pass-by-proxy); a hard-to-reproduce
  item (race/timing/load) must first be **attempted for real** with a safe setup
  (`Queue::fake()`/`Event::fake()`, deterministic state injection, two processes), and only if
  genuinely impossible is marked **`blocked` + surfaced to the user** — never silently downgraded;
  a prior cycle's "couldn't reproduce" carries forward as the **same open gap**, not permission to
  skip. The step-9 self-audit now requires the quote to prove the item's **own** claim.
- **Regimented actions + per-item execution record, enforced by a script.** Every checklist item
  must now state its **exact method** (the precise command / UI steps / API call) at build time
  (step 6), and at execution (step 8) the agent records a four-part **execution record** per item —
  **`how run`** (the *verbatim* command/steps actually used), `raw output`, `evidence type`, `bucket`.
  New report column **`How run`**. New gate script **`scripts/verify-report.sh`** (run in step 9
  before the verdict) **fails the report closed** if any item's execution record or the
  `Prior-test basis` line is blank or a placeholder — so a hand-waved/rushed report can't reach a
  verdict. It checks structure (nothing left blank), not truthfulness (the self-audit covers that).

## [2.10.0] - 2026-06-04

Hardens against `test-iteration` skipping step 1's prior-test check (prose got jumped 1→2) and
never reading the ticket's comment thread, where the whole re-test signal lives. Turns "gather
the task's test history" from prose into mechanical steps.

### Added
- **`scripts/prior-tests.sh`** + tests — deterministically lists prior test docs for a task
  (filename or content match) at the CLAUDE.md docs path; prints `PRIOR-DOCS` / `NONE` /
  `DOCS-PATH-MISSING`. The prior-test gate now **runs this script** instead of relying on the
  model to remember to look.

### Changed
- **`test-iteration` step 1 prior-test gate** now gathers the task's history from three sources
  as run-the-step actions: (1) `prior-tests.sh` for saved docs, (2) the Jira **discussion**
  (QA findings / dev "fixed/pushed" / reviewer blockers / status), (3) **PR review comments**
  (`gh pr view --comments`, bots skimmed). If any shows prior findings → analyze them first,
  diff tested-commit↔HEAD, re-verify on the current build. Done-when requires the script was run
  and the discussion + PR comments were read.
- **`jira-context`** no longer skips comments wholesale. It now pulls the **signal comments**
  (QA findings, dev fix-confirmations, reviewer decisions, status transitions; bot noise skimmed)
  and sets a **`re-test` flag** when the status is *Awaiting/Returned testing* — pulling comments
  is then mandatory. New `status`, `re-test`, and `discussion` fields in the output block.
- **Terminal `Prior-test basis` gate (fail-closed).** The script lives inside step 1, which a
  rushed run can jump — so the report now carries a **required `Prior-test basis` line**
  (`FRESH` / `RE-TEST of <doc> on <commit>`). A clean ✅ GO is **forbidden while it is empty**, and
  an empty value is a NO-GO trigger. It can't be filled honestly without having run the gate — so
  a skipped step 1 fails closed at verdict time, not silently.

## [2.9.0] - 2026-06-03

### Added
- **Hard "never test against production" boundary.** New principle + step-8 entry criterion in
  `test-iteration`: all testing (data, writes, queries, side effects, observations) runs on
  **staging / non-prod** only; the production database is off-limits — no writes, no reads, no
  test data, ever. If only prod is available, the skill stops and tells the user. The evidence-gate's
  "can't write ≠ can't observe" read-only fallback is clarified to apply to the test env only,
  never prod (removing the earlier "prod DB" example that contradicted this). The principle also
  states: treat every handed-to-you access/credential/URL as non-prod, and a request that appears
  to require editing production is a misread — stop and confirm, never act on it.

## [2.8.0] - 2026-06-03

### Added
- **Prior-test gate** (`test-iteration` step 1): if the task was already tested, don't start
  from a clean slate. Step 1 now reads the **test-docs path stated directly in `CLAUDE.md`**,
  looks there (and on the ticket) for an existing report/checklist for the same key/branch, and
  if one records bugs, begins by analyzing it — prior bugs become priority re-checks (re-verified
  on the *current* build, evidence-gate; "fixed but not re-verified" = open), their components
  become hotspots + a regression pass, and the run continues round-tracking instead of
  re-discovering known issues.

## [2.7.0] - 2026-06-03

Self-consistency pass — the QA plugin now tests its own deterministic scripts and
fixes a packaging drift.

### Fixed
- `marketplace.json` plugin description omitted **`jira-context`** (a skill since 2.1.0)
  and the `jira` tag — marketplace users saw an incomplete skill list. Corrected.

### Added
- **Tests for `verify-deploy.sh`** (`scripts/tests/verify-deploy.test.sh`): match / short-hash
  match / wrong-build mismatch / unreachable / case-insensitive — asserts the exit-code contract
  (0/1/2) via `file://` fixtures.
- **Tests for `branch-diff.sh`** (`scripts/tests/branch-diff.test.sh`): base auto-detection,
  explicit base, unknown-branch error, and `base: UNKNOWN` — against throwaway origin+clone repos.
- **`scripts/tests/run-all.sh`** — runs every `*.test.sh` and exits non-zero if any suite fails.
- `jira-key.test.sh`: added **precedence** (branch key beats commit key) and long-prefix cases —
  the documented "branch name wins" rule was previously unverified. Now 10 cases.

### Changed
- `jira-context`: the acceptance-criteria lookup is now an **ordered, bounded source chain**
  (description → AC custom field → checklist-app → linked story), stopping at the first concrete
  source and recording `ac-source:` in the output — replacing the vague "soft fallback" prose so
  it degrades deterministically and a thin source is visible, not hidden.

## [2.6.0] - 2026-06-03

Pays down integration debt — the composed sub-skills now feed the hardened orchestrator
instead of lagging behind it.

### Changed
- `branch-review`: risk H/M/L is anchored to the shared impact×likelihood rubric (not a gut
  call); a confirmed **defect** now carries an ISTQB **severity** (blocker/major/minor); a
  high-risk correctness/security finding flags its component `hotspot:<area>`. Output format
  extended with `sev:` and `hotspot:` fields.
- `qa-research`: recommendations must now be **evidence-checkable** — each ships an observable
  `check:` signal and an `evidence:` type (`observed-data`/`api-response`/`log`/`static`), so it
  slots straight into the evidence-gate. A recommendation that can only be "confirmed" by reading
  code, or can't be made observable, is dropped rather than shipped as a vibe.
- `test-iteration` step 5 now consumes `branch-review`'s `hotspot:` flags when up-weighting risk,
  alongside the escaped-defects log and memory hotspots.

## [2.5.0] - 2026-06-03

Deepens test design with six sourced additions (cross-checked via Exa against OWASP,
Microsoft Globalization, ISTQB, SBTM, and defect-escape literature).

### Added
- **Domain checklist packs** (`references/domain-packs/`): reusable, sourced check sets for
  payments, auth-sessions, forms, file-upload, search, i18n-l10n — pulled in triage (step 5)
  when the diff touches that domain, folded into the tailored checklist (not run whole). Catch
  domain traps the generic negative set misses (webhook-retry double-charge, session not
  regenerated on login, magic-byte upload bypass, locale fallback, etc.).
- **Severity/Priority rubric** in the report template (ISTQB: severity = technical impact set
  by QA, priority = business urgency set by PO; independent axes) — mirrors the risk rubric.
- **Exploratory charter** (`references/exploratory-charter.md`): SBTM charter → SFDIPOT →
  FEW HICCUPPS → debrief, invoked by the step-1 exploratory gate so an AC-less run is
  structured, not ad-hoc (still capped at `⚠️ GO (exploratory)`).
- **Flaky-result protocol** (`references/flaky-protocol.md`): a new `flaky` bucket (distinct
  from pass/fail) for results that flip on the same build; flip-rate detection, bounded
  re-observation (a retried pass is telemetry, not health), quarantine with owner + ≤30-day
  expiry; a `flaky` critical-path result is a gap that blocks a clean GO.
- **Test-data preconditions** as a first-class checklist block (step 6): derive per-item
  account/flag/seed/fixture needs up front, since most `blocked` results are really unready data.
- **Escaped-defects loop** (lite, step 12 + `references/escaped-defects.md`): when a defect
  escapes a GO build, capture it with a root-cause "why not caught" category, add a regression
  check, and up-weight the component as a hotspot in future triage — the one step that makes the
  process smarter over time. Deliberately lightweight (log + memory note), measured by version.

## [2.4.0] - 2026-06-03

Evidence-gates the verdict — turns "objective verification" from a principle the model
can rationalize past into a gate it cannot pass without a raw observation. Motivated by a
real corner-cut: an AC marked covered on a green mocked unit test, with no observed path
to the actual data.

### Added
- **Evidence type on every result** (step 8): each checklist result is tagged
  `observed-data` / `api-response` / `log` / `code-read` / `unit:mocked` / `unit:integration`,
  with the raw line quoted (not paraphrased). New `Evidence` column in checklist results
  and the AC traceability matrix.
- **Evidence-gate (gate 1)**: a runtime-behaviour AC marked `pass` on `code-read` or
  `unit:mocked` alone is a **GAP**, not a pass — needs ≥1 `observed-data`/`api`/`log`.
- **Mock-aware coverage (gate 4)**: an AC covered only by mocked tests requires ≥1 real-data
  observation of the *same* behaviour (the mock↔reality match verified at least once) — a
  green mock proves the code agrees with itself, not that the feature works on real data.
- **"Can't write" ≠ "can't observe" (gate 2, step 8)**: an environment constraint excuses
  only the blocked write; a read-only observation must be attempted before citing it.
- **Pre-verdict evidence self-audit (gate 3, step 9)**: before any verdict, every AC and
  critical-path pass must quote the raw output that proves it; nothing to quote → GAP, and a
  clean ✅ GO is forbidden while any such row is empty. Scoped to AC + critical-path to stay
  practical. New self-audit table in the report template; new NO-GO trigger.
- `jira-context`: each AC is now tagged `runtime` or `static`, feeding the evidence-gate
  (only `runtime` AC require observed evidence).

### Changed
- New principle: "a ✅ needs a raw observation, not a slogan" — mechanical gates over
  motivational lines, because no instruction binds under "the report looks done" pressure
  unless it's unpassable without proof.
- `example-cycle.md` exercises the gate (AC2 `runtime` closed on the actual localStorage
  line, which is what caught the full-PAN bug a mocked test would miss).
- Grounded the design against sources (Exa): adopted established terms (test-oracle
  problem, structural-vs-behavioural gap, contract testing) and cited the independent
  "required-evidence-field survives deadline pressure" conclusion in step 9.

## [2.3.0] - 2026-06-03

Makes the checklist itself objectively verifiable — closes structural gaps where the
mechanism trusted a single unaudited pass.

### Added
- **Independent completeness review (step 6.5)**: before the user sees it, the checklist
  is audited by a fresh `general-purpose` subagent given only the inputs (diff, AC,
  code→item map, checklist, exit criteria) and asked *what is missing or unfounded* —
  objective verification, not self-grading. Max 2 rounds; self-review fallback if no
  subagent capability exists.
- **Symmetric (two-axis) orphan detection**: a new changed-code↔tests matrix mirrors the
  AC↔tests matrix, so a changed symbol/branch with no covering item is caught the same way
  an uncovered AC is. Triage (step 5) now builds a `changed-code → item` map.
- **Blast-radius analysis** in triage: `git grep` callers of each changed export and derive
  regression items from real call-sites (covers bugs in unchanged-but-dependent code).
- **Risk rubric** (impact × likelihood table) so H/M/L is anchored, not a gut call.

### Changed
- **Mandatory exit-criteria core (locked)**: 5 criteria (0 blocker/major, smoke pass,
  critical-path 100%, every explicit AC covered & passing, security closed/mitigated)
  can no longer be weakened or removed — by QA or by the user; only stricter additions
  are allowed. Report exit table tags each criterion `core`/`proj`.
- **AC-missing hard gate (step 1)**: when AC are absent and can't be supplied, the run is
  flagged `exploratory — requirements unverified` and the verdict is capped at
  `⚠️ GO (exploratory)` — never a clean `✅ GO`.
- **No silent skips of applicable checks (step 8)**: an applicable check that couldn't be
  run is `blocked` (a surfaced gap), never `not executed`; `N/A` requires a recorded
  reason. A blocked critical-path check now blocks a clean GO.
- `example-cycle.md` updated to exercise the new mechanism (6.5 review catching a missing
  logout branch, code-coverage matrix, locked core).

## [2.2.0] - 2026-06-03

### Added
- Checklist template: dedicated **UX/UI checks** (responsive, visual consistency,
  interaction states, user feedback, accessibility) and **Performance checks**
  (load/API time, CLS, behaviour under load) sections, the latter referencing the
  web CWV thresholds.
- `test-iteration` triage (step 5): explicit **code-derived check extraction** —
  enumerate conditional branches, flags/state, code-visible edge cases, persistence
  (localStorage/cookies/cache), and shared-component backward compatibility from the
  diff, treating the implementation as ground truth over the ticket prose.
- **Jira ↔ code reconciliation**: discrepancies between the ticket and the
  implementation are logged as risks and surfaced as an **Open questions for PO /
  discrepancies** block in the test report template.
- **Right-sizing / "Scope & tailoring"**: the checklist template and `test-iteration`
  step 6 now match test depth to the change — sections are selected by what the diff
  touches; skipped ones are marked `N/A — <reason>` instead of being silently dropped
  (Smoke and Regression are never skipped).
- **How-to-measure pointers** for the UX/UI and Performance checks (Lighthouse /
  PageSpeed, axe, DevTools Network, keyboard pass, `prefers-reduced-motion` emulation).
- **Re-test round tracking**: `Round` column in checklist results and
  `Found in round` / `Fix verified in round` + `Build verified against` on each defect,
  so fixes are re-tested against a new build, not the one that failed.
- **`test-iteration` step 11 (optional)**: post a concise QA summary back to the Jira
  ticket via the Atlassian MCP — outward-facing write, gated on explicit user confirmation.
- `references/example-cycle.md` — a compact, end-to-end worked example (tailored scope,
  code-derived checks, AC traceability, NO-GO → re-test → GO) showing the shape of good output.

## [2.1.0] - 2026-06-02

### Added
- `jira-context` skill: resolves the Jira key for a branch (deterministic
  `scripts/jira-key.sh`: branch → PR → commits) and pulls the ticket's summary,
  acceptance criteria, and bug repro into a structured context block. Atlassian
  MCP optional; degrades to manual paste.
- `scripts/jira-key.sh` + `scripts/tests/jira-key.test.sh` — read-only issue-key
  resolver (official format `[A-Z][A-Z]+-[0-9]+`) with self-contained tests.
- Traceability matrix (AC ↔ tests ↔ defects) with two-way orphan detection in the
  test report template.

### Changed
- `test-iteration` now derives what to test from Jira acceptance criteria (the diff
  is secondary), requires measurable/binary exit criteria with validation commands,
  and derives the verdict fail-closed against them (steps 1, 5, 6, 9).

## [2.0.0] - 2026-06-01

### Added
- `scripts/branch-diff.sh` — deterministic fetch/checkout/base-resolution/diff,
  read-only against history. Removes model guessing of git state and the base branch.
- `scripts/verify-deploy.sh` — confirms THIS branch's commit is the build deployed
  to staging before testing, so a verdict can't be based on the wrong build.
- `branch-review` skill — standalone code + security review of a branch's diff,
  deduplicated and risk-ranked.
- `qa-research` skill — standalone, sourced best-practices research turned into
  concrete checks.

### Changed
- **Decomposed the mega-skill.** `test-iteration` is now a thin orchestrator that
  composes `branch-review` and `qa-research` instead of inlining everything
  (single-responsibility; the sub-skills are reusable on their own).
- **Truly tool-agnostic.** Every fallback chain now ends on something available on
  a bare Claude Code install: review → `general-purpose` subagent; research →
  `WebSearch`. No more "double bottom" where the last fallback might also be absent.
- Deterministic git/deploy steps moved from model instructions to `scripts/`, with
  an inline git fallback when `${CLAUDE_PLUGIN_ROOT}` is unavailable (manual install).

### Migration
- Invoke as `/qa-skill:test-iteration`, `/qa-skill:branch-review`,
  `/qa-skill:qa-research`. `test-iteration` behaviour is unchanged for users;
  internals are now delegated. Major bump for the structural change.

## [1.1.0] - 2026-06-01

### Changed
- Workflow logic fixes for verdict reliability:
  - Exit criteria are now fixed and approved BEFORE testing (step 7-8) instead of
    being invented at report time — the verdict is measured against fixed thresholds.
  - Approval step now covers both the checklist AND the exit criteria.
  - Step 9 verifies entry criteria first — most importantly that **this branch's
    commit is actually deployed to staging** — before any testing, so the verdict
    can't be based on the wrong build.
  - Base branch is taken from `CLAUDE.md`, or confirmed with the user — no guessing.
  - Added an explicit triage step (dedup + risk-rank) between review/research and
    the checklist; research recommendations must become concrete checks.
  - Added a re-test loop (step 11): after NO-GO/deferrals, re-run only failed/blocked
    items plus regression and re-derive the verdict — true iteration.
  - Verdict is consistently three-state (GO / GO-with-deferrals / NO-GO) throughout.
- Report template: tool-agnostic section headings (no hardcoded "ruflo"/"Exa").
- Checklist template: added an exit-criteria block (approved with the checklist).

## [1.0.0] - 2026-06-01

### Added
- `test-iteration` skill: takes a git branch through a full pre-merge QA cycle
  (project context, code & security review, best-practices research, manual test
  checklist, staging run, and a go/no-go report).
- Reference templates: `manual-checklist-template.md` (entry criteria, risk-based
  scoring, traceability, negative checklist) and `test-report-template.md`
  (GO / GO-with-deferrals / NO-GO verdict, exit criteria, pass/fail/blocked/
  not-executed buckets, expanded bug report, sign-off).
- Plugin packaging: `.claude-plugin/plugin.json` and `.claude-plugin/marketplace.json`
  for installation via `/plugin marketplace add` + `/plugin install`.
- Tool-dependency fallbacks (ruflo → built-in `/code-review` / `/security-review`,
  Exa → `context7` / `WebSearch`), so the skill degrades gracefully instead of failing.
- `LICENSE` (MIT), `.gitignore`, and this changelog.

### Notes
- All content is in English for public distribution.
- `install.sh` (bash symlink) is kept as a fallback for manual install on macOS/Linux;
  the plugin/marketplace flow is the recommended, cross-platform path.
