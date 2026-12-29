#!/usr/bin/env bash
# PreToolUse hook handler — the HARD, agent-proof enforcement of the QA gates.
#
# The verdict gates (verify-context / verify-report / verify-coverage) used to run at step 9,
# i.e. the agent had to remember to run them — so a negligent agent could skip the gate itself.
# This handler moves enforcement OUT of the agent's step list: Claude Code fires it BEFORE the
# irreversible action (a `git merge` / `git push`), and `exit 2` blocks that action when a QA run
# is in progress but its gates aren't green. The agent cannot talk past it — it's outside the
# token stream.
#
# Wiring: hooks/hooks.json registers this on PreToolUse(Bash). It is a no-op unless (a) the command
# is a git merge/push (or gh pr merge) AND (b) a QA run-state file exists (written by test-iteration at
# steps 7 & 9) AND (c) the command operates on the run-state's OWN branch — a push/merge of a DIFFERENT
# branch in the same working copy is allowed (it is not this run's concern; we only relax when we can
# prove a different branch, never opening a bypass). So it never interferes with unrelated pushes — it
# only guarantees that, once a QA run is started, you cannot merge THAT branch without CONTEXT-OK +
# REPORT-OK + COVERAGE-OK and, when JSON sidecars are present, SIDECARS-OK (md/json item IDs agree) +
# EVIDENCE-OK.
#
# Run-state files (written by the skill), one per task: $CLAUDE_PROJECT_DIR/.claude/qa-runs/<task>.json;
# the legacy single $CLAUDE_PROJECT_DIR/.claude/qa-run.json still counts. $QA_RUN_STATE pins one file.
# Legacy minimum:
#   { "manifest": "<abs path>", "report": "<abs path>", "branch": "<name>" }
# Richer sidecar-aware shape (backward-compatible):
#   {
#     "schemaVersion": 1,
#     "runId": "...",
#     "status": "approved|running|retesting|...",
#     "manifest": "<abs path>",
#     "manifestMd": "<abs path>",
#     "manifestJson": "<abs path>",
#     "report": "<abs path>",
#     "reportMd": "<abs path>",
#     "reportJson": "<abs path>",
#     "surfaces": "<abs path>",   # frozen changed-surfaces.sh list -> enables the Test-Gap (GAP) gate
#     "knowledge": "<abs path>",  # qa-knowledge.md -> enables the Learned-risk (LEARNED) gate (needs surfaces too)
#     "journal": "<abs path>",    # journal.md -> enables the run-journal (JOURNAL) gate; declared = must exist
#     "stand": "<abs path>",      # gates/stand.json -> enables the STAND gate (one build, proven logins); declared = must exist
#     "history": "<abs path>",    # gates/history.json -> enables the HISTORY gate (past bugs answered, no silently cut re-test)
#     "freeze": "<abs path>",     # gates/freeze.json -> enables the FREEZE gate (critical items and exit criteria as frozen)
#     "branch": "<name>",
#     "merged": "<shared branch>@<commit>",   # the task is already in it -> this run blocks nothing
#     "gates": {"context":"pending|green|red", ...}
#   }
#
# A push from a detached HEAD that contains the QA branch counts as this run's: that is how a test merge
# (qa-bundle.sh scratch-merge) would land without naming the branch.
#
# A complete report isn't permission: with green gates and a NO-GO verdict, taking the branch into another one
# (git merge, gh pr merge, push HEAD:<other>) is blocked; pushing fixes to the branch itself is not.
#
# Pushing the task branch to its own name lands nothing, so it passes at any point of the run (own_push). Why: a
# deploy needed the branch on the server, the gate asked for a checklist first, and the session moved the run-state
# away to get the push through.
#
# Exit: 0 = allow (not our concern / gates green) · 2 = BLOCK (gates red / report missing mid-run).
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --check <run-state>: run one run's gates outside a hook (run-finish.sh), whatever the branch. Same exits.
check=""
if [ "${1:-}" = "--check" ]; then check="${2:?usage: finalize-gate.sh --check <run-state>}"; fi

# --- read the PreToolUse event ---
input="$([ -n "$check" ] || cat 2>/dev/null || true)"
cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null || true)"
cwd="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null || true)"

# Only engage on a branch-finalizing action. Allow `git [global-opts] push|merge` — so
# `git -C <dir> push`, `git -c k=v push`, `git --no-pager push` are NOT a silent bypass — plus
# `gh pr merge`. Anything else: allow.
git_push_merge='(^|[^[:alnum:]])git([[:space:]]+--?[A-Za-z][^[:space:]]*([[:space:]]+[^-][^[:space:]]*)?)*[[:space:]]+(push|merge)([^[:alnum:]-]|$)'   # not merge-base / merge-tree: they only read history
gh_pr_merge='(^|[^[:alnum:]])gh[[:space:]]+pr[[:space:]]+merge([^[:alnum:]]|$)'
[ -n "$check" ] || grep -qE "$git_push_merge|$gh_pr_merge" <<< "$cmd" || exit 0

# --- locate the QA run-states ---
# One run-state per task: $proj/.claude/qa-runs/<task>.json, so several QA runs (one per session) can
# share a working copy. The legacy single file $proj/.claude/qa-run.json still counts. $QA_RUN_STATE
# pins exactly one file. Each run is checked on its own; any run that guards the command's branch and
# isn't green blocks.
proj="${CLAUDE_PROJECT_DIR:-${cwd:-$PWD}}"
states=()
if [ -n "$check" ]; then
  states+=("$check")
elif [ -n "${QA_RUN_STATE:-}" ]; then
  [ -f "$QA_RUN_STATE" ] && states+=("$QA_RUN_STATE")
else
  [ -f "$proj/.claude/qa-run.json" ] && states+=("$proj/.claude/qa-run.json")
  for s in "$proj"/.claude/qa-runs/*.json; do [ -f "$s" ] && states+=("$s"); done
fi

# No QA run in progress -> this hook is a QA gate, not a general merge policy. Allow.
[ "${#states[@]}" -gt 0 ] || exit 0

# The round's verdict word (GO / NO-GO) from report.json, else from the markdown report's verdict block.
verdict_of() {   # <report.json> <report.md>
  local v=""
  [ -n "$1" ] && [ -f "$1" ] && v="$(jq -r '.verdict | if type == "object" then ((.label // .value // "") | tostring) else (. // "") end' "$1" 2>/dev/null || true)"
  [ -n "$v" ] || v="$(awk '/^\*\*(Verdict|Вердикт):?\*\*/ {line=$0; exit} /^##+ +(Verdict|Вердикт)/ {n=4} n>0 {block=block $0 "\n"; n--} END {print (line != "" ? line : block)}' "$2" 2>/dev/null)"
  v="$(printf '%s' "$v" | tr '[:lower:]_' '[:upper:]-')"
  [[ "$v" =~ (^|[^A-Z])(NO[-\ ]?GO|GO)([^A-Z]|$) ]] && printf '%s\n' "${BASH_REMATCH[2]}"
}
# Does the command take the QA branch INTO another one? After a NO-GO that is what must not happen; pushing
# fixes to the branch itself, or merging the base branch into it, is how the next round gets there.
lands_branch() {   # <qa-branch> <current-branch>
  grep -qE "$gh_pr_merge" <<< "$cmd" && return 0
  if grep -qE '(^|[^[:alnum:]])git([[:space:]]+--?[A-Za-z][^[:space:]]*([[:space:]]+[^-][^[:space:]]*)?)*[[:space:]]+merge([^[:alnum:]-]|$)' <<< "$cmd"; then
    [ -n "$1" ] && [ "$1" = "$2" ] && ! grep -qF -- "$1" <<< "$cmd" && ! grep -qE '(checkout|switch)[[:space:]]' <<< "$cmd" || return 0
  fi
  local dst
  while IFS= read -r dst; do
    dst="${dst#*:}"; dst="${dst#refs/heads/}"
    [ -n "$dst" ] && [ "$dst" != "$1" ] && return 0
  done < <(tr '[:space:]' '\n' <<< "$cmd" | awk -v b="$1" '{t=$0; gsub(/["'"'"'+]/,"",t)} index(t,"HEAD:")==1 || (b!="" && index(t,b ":")==1) || (b!="" && index(t,"refs/heads/" b ":")==1) {print t}')
  return 1
}

# A push from a detached HEAD that already contains the QA branch (a scratch merge) names no branch, yet lands it.
pushes_detached() {   # <qa-branch> <dir>
  grep -qE '[[:space:]]push([^[:alnum:]-]|$)' <<< "$cmd" || return 1
  local d ref
  while IFS= read -r d; do
    d="${d#[\"\']}"; d="${d%[\"\']}"
    case "$d" in /*) ;; *) d="${cwd:-$PWD}/$d" ;; esac
    [ "$(git -C "$d" rev-parse --abbrev-ref HEAD 2>/dev/null)" = "HEAD" ] || continue
    for ref in "refs/heads/$1" "refs/remotes/origin/$1"; do
      git -C "$d" merge-base --is-ancestor "$ref" refs/remotes/origin/HEAD 2>/dev/null && continue   # already in the default branch
      git -C "$d" merge-base --is-ancestor "$ref" HEAD 2>/dev/null && return 0
    done
  done < <(printf '%s\n' "$2"; grep -oE '(^|[;&|[:space:]])cd[[:space:]]+[^;&|[:space:]]+' <<< "$cmd" | sed -E 's/.*cd[[:space:]]+//')
  return 1
}

# Is every push in the command proven to go to the QA branch's own name, with nothing merged on the way? Anything
# that can't be read literally (a variable in the target, --all, a merge, a nested shell) is "no": the gates decide.
own_push() {   # <qa-branch> <dir>
  [ -n "$1" ] && ! grep -qE "$gh_pr_merge" <<< "$cmd" || return 1
  QA_CMD="$cmd" python3 -I - "$1" "$2" <<'PY' 2>/dev/null
import os, re, shlex, subprocess, sys
branch, cwd = sys.argv[1:]
cmd = os.environ['QA_CMD'].replace('\\\n', ' ')
def no(): sys.exit(1)
def git(where, *a):
    return subprocess.run(['git', '-C', where, *a], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout.strip()

# A shared branch tested on its own: pushing it is landing.
if re.match(r'(main|master|trunk|develop(ment)?|dev|stag(e|ing)|prod(uction)?|releases?)$|release[/-]', branch, re.I):
    no()

lex = shlex.shlex(cmd, posix=True, punctuation_chars=';&|<>()\n')
lex.whitespace, lex.whitespace_split, lex.commenters = ' \t\r', True, ''
segments, skip = [[]], False
for t in lex:                       # an unbalanced quote raises -> exit 1
    if t and not t.strip(';&|<>()\n'):
        if '<' in t or '>' in t:    # a redirection: drop its number and its target
            if segments[-1] and segments[-1][-1].isdigit(): segments[-1].pop()
            skip = True
        else:
            segments.append([]); skip = False
    elif skip: skip = False
    else: segments[-1].append(t)

QUIET = {'-u', '--set-upstream', '-f', '--force', '--force-with-lease', '--force-if-includes', '--no-verify', '-q', '--quiet',
         '-v', '--verbose', '--progress', '--porcelain', '-n', '--dry-run'}
moves = re.search(r'(^|[\s;&|(])(pushd|popd|checkout|switch|config|branch|symbolic-ref|remote)(\s|$)', cmd)
if len(re.findall(r'(?:^|[\s;&|(])cd(?=\s|$)', cmd)) > 1 or re.search(r'\([^)]*\bcd\s', cmd): moves = True
names, pushes = {}, 0
def value(t):      # $NAME set earlier in the command to plain text; anything else stays as written
    return re.sub(r'\$(?:(\w+)|\{(\w+)\})', lambda m: names.get(m.group(1) or m.group(2), m.group(0)), t)
for seg in segments:
    while seg and re.match(r'[A-Za-z_]\w*=', seg[0]):
        if seg[0].startswith('GIT_'): no()
        k, _, v = seg[0].partition('='); names[k] = value(v)
        seg = seg[1:]
    if seg and seg[0] == 'cd':
        cwd = os.path.join(cwd, value(seg[1])) if len(seg) == 2 else ''
    if not seg or seg[0] != 'git':
        continue
    i, where, plain = 1, cwd, True
    while i < len(seg) and seg[i].startswith('-'):
        if seg[i] == '-C' and i + 1 < len(seg): where = os.path.join(where, value(seg[i + 1])); i += 2
        elif seg[i] == '-c': plain = False; i += 2
        elif seg[i] in ('--no-pager', '-P'): i += 1
        else: no()
    if i >= len(seg) or seg[i] != 'push':
        continue
    pushes += 1
    args = []
    for a in seg[i + 1:]:
        if a in QUIET or a.startswith('--force-with-lease='): continue
        if a.startswith('-'): no()
        args.append(a)
    specs = args[1:]
    if os.path.isdir(where) and branch in git(where, 'for-each-ref', '--format=%(symref:lstrip=3)', 'refs/remotes/*/HEAD').splitlines(): no()
    if any(':' not in s for s in specs) or not specs:     # git works out the target itself: its settings count
        if not plain or moves or not os.path.isdir(where): no()
        current = git(where, 'symbolic-ref', '--short', 'HEAD')
        remote = value(args[0]) if args else git(where, 'config', f'branch.{current}.pushRemote') or git(where, 'config', 'remote.pushDefault') \
            or git(where, 'config', f'branch.{current}.remote') or 'origin'
        mode = git(where, 'config', 'push.default') or 'simple'
        if git(where, 'config', '--get-all', f'remote.{remote}.push') or git(where, 'config', f'remote.{remote}.mirror'): no()
        if mode in ('upstream', 'tracking', 'matching') or (not specs and (mode not in ('simple', 'current') or current != branch)): no()
        if 'HEAD' in specs or '+HEAD' in specs:
            if current != branch: no()
    for s in specs:
        src, colon, dst = s.lstrip('+').partition(':')
        if colon and not src: no()                        # deletes the branch
        dst = dst if colon else (branch if src == 'HEAD' else src)
        if dst.startswith('refs/heads/'): dst = dst[len('refs/heads/'):]
        if dst != branch: no()
# Every push / merge the gate sees in the text must be one read above: a nested shell or a merge isn't.
seen = re.findall(r'(?:^|[^A-Za-z0-9])git(?:\s+--?[A-Za-z]\S*(?:\s+[^-\s]\S*)?)*\s+(?:push|merge)(?![A-Za-z0-9-])', cmd)
sys.exit(0 if pushes and len(seen) == pushes else 1)
PY
}

check_state() {
  local state="$1"
  manifest="$(jq -r '.manifestMd // .manifest // empty' "$state" 2>/dev/null || true)"
  report="$(jq -r '.reportMd // .report // empty' "$state" 2>/dev/null || true)"
  manifest_json="$(jq -r '.manifestJson // empty' "$state" 2>/dev/null || true)"
  report_json="$(jq -r '.reportJson // empty' "$state" 2>/dev/null || true)"
  surfaces="$(jq -r '.surfaces // empty' "$state" 2>/dev/null || true)"
  knowledge="$(jq -r '.knowledge // empty' "$state" 2>/dev/null || true)"
  journal="$(jq -r '.journal // empty' "$state" 2>/dev/null || true)"
  stand="$(jq -r '.stand // empty' "$state" 2>/dev/null || true)"
  schema_version="$(jq -r '.schemaVersion // empty' "$state" 2>/dev/null || true)"
  state_branch="$(jq -r '.branch // empty' "$state" 2>/dev/null || true)"

  # --- scope the gate to the QA run's OWN branch ---
  # This gate guards ONE branch's QA run (state.branch). A push/merge operating on a DIFFERENT branch in
  # the same working copy is not this run's concern — blocking it is a false positive. Resolve the branch
  # the command operates on and, ONLY when we're confident it's a different branch, allow. We never relax
  # when the command could touch the QA branch (its HEAD is the QA branch, or the QA branch is named in
  # the command) — so this strictly removes false blocks without opening a bypass. A legacy state with no
  # `branch`, or an undeterminable current branch, leaves behaviour unchanged (enforce).
  repo_dir="${cwd:-$PWD}"
  case "$cmd" in
    *" -C "*) repo_dir="$(printf '%s' "$cmd" | sed -E 's/.*[[:space:]]-C[[:space:]]+([^[:space:]]+).*/\1/')";;
  esac
  if grep -qE "$gh_pr_merge" <<< "$cmd"; then
    pr_num="$(printf '%s' "$cmd" | sed -E 's/.*gh[[:space:]]+pr[[:space:]]+merge[[:space:]]+#?([0-9]+).*/\1/')"
    cur_branch="$( (cd "$repo_dir" 2>/dev/null && gh pr view "$pr_num" --json headRefName -q .headRefName) 2>/dev/null || true)"
  else
    cur_branch="$(git -C "$repo_dir" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
  fi
  # A run still planning whose branch isn't known yet can't say which push is its own — don't block everyone's.
  if [ -z "$check" ] && [ -z "$state_branch" ] && [ "$(jq -r '.status // empty' "$state" 2>/dev/null)" = "planning" ]; then
    exit 0
  fi
  if [ -z "$check" ] && [ -n "$state_branch" ] && [ -n "$cur_branch" ] && [ "$cur_branch" != "$state_branch" ] \
     && ! grep -qF "$state_branch" <<< "$cmd" && ! pushes_detached "$state_branch" "$repo_dir"; then
    exit 0   # operating on a different branch than this QA run — not our concern
  fi

  [ -z "$check" ] && own_push "$state_branch" "${cwd:-$PWD}" && exit 0

  # The task is already in a shared branch (qa-bundle.sh state set merged=<branch>@<commit>): nothing is left to
  # keep out of it, and guarding the shared branch would block everyone else's work. Checked again here — the
  # commit must really be there. The verdict itself is not affected.
  merged="$(jq -r '.merged // empty' "$state" 2>/dev/null || true)"
  if [ -z "$check" ] && [[ "$merged" =~ ^([^-@][^@]*)@([0-9A-Za-z]+)$ ]]; then
    for ref in "refs/remotes/origin/${BASH_REMATCH[1]}" "refs/heads/${BASH_REMATCH[1]}"; do
      git -C "$(dirname "$state")" merge-base --is-ancestor "${merged##*@}" "$ref" 2>/dev/null && exit 0
    done
  fi

  block() { echo "⛔ $([ -n "$check" ] && echo "QA GATES RED" || echo "MERGE BLOCKED by QA gate"): $*" >&2; echo "   (QA run: $state)" >&2; exit 2; }

  # The way out for "see the two branches work together": a merge nobody can push by accident.
  if [ -z "$check" ] && grep -qE '[[:space:]]merge([^[:alnum:]-]|$)' <<< "$cmd" && ! grep -qE "$gh_pr_merge" <<< "$cmd"; then
    trap '[ "$?" -eq 2 ] && echo "   Only testing the branches together? $here/qa-bundle.sh scratch-merge <repo> <task> <commit> <branch>... does it in a throwaway worktree" >&2' EXIT
  fi

  if [ -z "$check" ] && [ -n "$state_branch" ] && grep -qE '[[:space:]]push([^[:alnum:]-]|$)' <<< "$cmd"; then
    trap '[ "$?" -eq 2 ] && echo "   Only updating the task branch on the server? Write the target out, on its own line: git push <remote> <commit>:refs/heads/$state_branch — that passes. Never move or edit the run-state to get a push through" >&2' EXIT
  fi

  [ -n "$manifest" ] && [ -f "$manifest" ] || block "QA run on branch '${state_branch:-?}' has no frozen checklist manifest — approve one (step 7) before merging"
  [ -n "$report" ] && [ -f "$report" ] || block "QA run on branch '${state_branch:-?}' has no test report yet (you are on '${cur_branch:-?}') — finish it, or clear $state if that run was abandoned"

  # A SIDECAR-AWARE run-state (schemaVersion set, or any sidecar path declared) MUST carry both JSON
  # sidecars + the artifacts index and pass EVIDENCE-OK. Keying "run the evidence gate" on BOTH
  # sidecars being non-empty let an empty reportJson silently opt out of the evidence gate mid-run —
  # and the agent writes this file. So once a structured run is started, an absent/empty sidecar is a
  # BLOCK, not a skip. A legacy {manifest,report,branch} state has none of these and legitimately skips.
  sidecar_aware=0
  if [ -n "$schema_version" ] || [ -n "$manifest_json" ] || [ -n "$report_json" ]; then
    sidecar_aware=1
  fi

  # --- run the gates; any red blocks the merge ---
  fails=""
  "$here/verify-context.sh"  "$manifest"             >/dev/null 2>&1 || fails="$fails CONTEXT"
  "$here/verify-report.sh"   "$report"               >/dev/null 2>&1 || fails="$fails REPORT"
  "$here/verify-coverage.sh" "$manifest" "$report"  >/dev/null 2>&1 || fails="$fails COVERAGE"
  # Test-Gap gate — only when the run-state froze a surfaces list (backward-compatible: a legacy run
  # without `.surfaces` skips GAP, exactly like the sidecar gates). When present, every changed
  # behaviour-surface must map to a covering item or a reasoned N/A, or the merge is blocked.
  if [ -n "$surfaces" ] && [ -f "$surfaces" ]; then
    "$here/verify-gap.sh" "$manifest" "$surfaces" >/dev/null 2>&1 || fails="$fails GAP"
  fi
  # Learned-risk gate — only when the run-state points at a knowledge base AND a surfaces list exist
  # (backward-compatible: absent either one skips LEARNED). A changed component with a known recurring
  # risk must be addressed in the manifest's ## Learned risks section.
  if [ -n "$knowledge" ] && [ -f "$knowledge" ] && [ -n "$surfaces" ] && [ -f "$surfaces" ]; then
    "$here/verify-learned.sh" "$manifest" "$knowledge" "$surfaces" >/dev/null 2>&1 || fails="$fails LEARNED"
  fi
  # Run-journal gate — only when the run-state declares a journal (legacy runs skip). Once declared,
  # a missing file BLOCKS rather than skips: the agent writes this state, so "file gone" can't be an opt-out.
  if [ -n "$journal" ]; then
    [ -f "$journal" ] || block "run-state declares a journal but $journal is missing — restore it (resume point + stand data) before merging"
    "$here/verify-journal.sh" "$journal" >/dev/null 2>&1 || fails="$fails JOURNAL"
  fi
  if [ "$sidecar_aware" -eq 1 ]; then
    [ -n "$manifest_json" ] && [ -f "$manifest_json" ] || block "sidecar-aware QA run but manifestJson is empty/missing on disk — regenerate the bundle (the evidence gate can't be skipped once a structured run is started)"
    [ -n "$report_json" ] && [ -f "$report_json" ] || block "sidecar-aware QA run but reportJson is empty/missing on disk — regenerate the bundle (the evidence gate can't be skipped once a structured run is started)"
    artifacts_json="$(jq -r '.artifactsIndexJson // empty' "$state" 2>/dev/null || true)"
    [ -n "$artifacts_json" ] && [ -f "$artifacts_json" ] || block "artifactsIndexJson is required for a sidecar-aware run — regenerate the bundle before merging"
    # md-only gates and the json-only evidence gate read different files — cross-check they agree first,
    # so neither can pass on a picture the other doesn't share (out-of-sync item IDs across md/json).
    "$here/verify-sidecars.sh" "$manifest" "$manifest_json" "$report" "$report_json" >/dev/null 2>&1 || fails="$fails SIDECARS"
    "$here/verify-evidence.sh" "$manifest_json" "$report_json" "$artifacts_json" >/dev/null 2>&1 || fails="$fails EVIDENCE"
  fi

  # Stand gate — only when the run-state declares it (legacy runs skip); a missing file is red, not a skip.
  if [ -n "$stand" ]; then
    "$here/verify-stand.sh" "$state" >/dev/null 2>&1 || fails="$fails STAND"
  fi

  # Verdict gate — runs started on 2.78.2 or later (their run-state declares `finish`).
  finish="$(jq -r '.finish // empty' "$state" 2>/dev/null || true)"
  if [ -n "$finish" ]; then
    "$here/verify-verdict.sh" "$state" >/dev/null 2>&1 || fails="$fails VERDICT"
  fi

  # History gate — runs started on 2.79.1 or later (their run-state declares `history`).
  history="$(jq -r '.history // empty' "$state" 2>/dev/null || true)"
  if [ -n "$history" ]; then
    "$here/verify-history.sh" "$state" >/dev/null 2>&1 || fails="$fails HISTORY"
  fi

  # Freeze gate — runs started on 2.80.0 or later (their run-state declares `freeze`).
  freeze="$(jq -r '.freeze // empty' "$state" 2>/dev/null || true)"
  if [ -n "$freeze" ]; then
    "$here/verify-freeze.sh" "$state" >/dev/null 2>&1 || fails="$fails FREEZE"
  fi

  if [ -n "$fails" ]; then
    block "gate(s) not green:$fails — run them to see why (context not gathered, a dropped or not-executed checklist item, an incomplete report, invalid structured evidence, a build/login that wasn't checked, a verdict its records don't support, a past bug nobody answered, a re-test that dropped scenarios, or a critical item changed after the freeze). Fix and re-verify before merging."
  fi

  if [ -z "$check" ] && [[ "$(verdict_of "$report_json" "$report")" == NO* ]] && lands_branch "$state_branch" "$cur_branch"; then
    block "the verdict of this QA run is NO-GO — fix the findings and re-test (pushing fixes to '${state_branch:-the branch}' is allowed). Merging anyway is the user's decision: they do it themselves, in their own terminal or on GitHub"
  fi

  # Green gates mean the report is complete; whether the branch may land is the verdict's call.
  local mark="✅" outcome="merge allowed"
  [[ "$(verdict_of "$report_json" "$report")" == NO* ]] && { mark="⛔"; outcome="the report is complete, but the verdict is NO-GO: don't merge"; }
  echo "$mark QA gates green (CONTEXT-OK · REPORT-OK · COVERAGE-OK${surfaces:+ · GAP-OK}${knowledge:+ · LEARNED-OK}${journal:+ · JOURNAL-OK}${stand:+ · STAND-OK}${finish:+ · VERDICT-OK}${history:+ · HISTORY-OK}${freeze:+ · FREEZE-OK}${manifest_json:+ · SIDECARS-OK · EVIDENCE-OK}) — $outcome." >&2
  exit 0
}

# Each check runs in a subshell: `exit 0` there = "not this run's concern / green", `exit 2` = block.
for s in "${states[@]}"; do
  ( check_state "$s" )
  [ "$?" -eq 2 ] && exit 2
done
exit 0
