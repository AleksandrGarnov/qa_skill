#!/usr/bin/env bash
# Canonical QA bundle paths + active run-state validation.
# Keeps per-run markdown and JSON sidecars co-located under one stable bundle dir.
set -uo pipefail

cmd="${1:-}"
[ -n "$cmd" ] || { echo "usage: qa-bundle.sh init|next-round|paths|state|state-path|runs|log|resume|worktree|scratch-merge|worktree-remove ..." >&2; exit 2; }

slugify() {
  printf '%s' "$1" \
    | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//; s/-{2,}/-/g'
}

json_escape() {
  python3 - <<'PY' "$1"
import json, sys
print(json.dumps(sys.argv[1]))
PY
}

print_paths() {
  local docs_dir="$1" task_id="$2" run_id="$3"
  local docs_abs task_slug run_slug bundle_dir manifest_md manifest_json report_md report_json artifacts_json gates_dir artifacts_dir surfaces_txt

  docs_abs="$(cd "$docs_dir" 2>/dev/null && pwd)" || return 1
  task_slug="$(slugify "$task_id")"
  run_slug="$(slugify "$run_id")"
  bundle_dir="$docs_abs/runs/$task_slug/$run_slug"
  manifest_md="$bundle_dir/manifest.md"
  manifest_json="$bundle_dir/manifest.json"
  report_md="$bundle_dir/report.md"
  report_json="$bundle_dir/report.json"
  artifacts_json="$bundle_dir/artifacts.json"
  surfaces_txt="$bundle_dir/surfaces.txt"
  journal_md="$bundle_dir/journal.md"
  gates_dir="$bundle_dir/gates"
  artifacts_dir="$bundle_dir/artifacts"

  printf 'BUNDLE-DIR: %s\n' "$bundle_dir"
  printf 'MANIFEST-MD: %s\n' "$manifest_md"
  printf 'MANIFEST-JSON: %s\n' "$manifest_json"
  printf 'REPORT-MD: %s\n' "$report_md"
  printf 'REPORT-JSON: %s\n' "$report_json"
  printf 'ARTIFACTS-JSON: %s\n' "$artifacts_json"
  printf 'SURFACES: %s\n' "$surfaces_txt"
  printf 'JOURNAL-MD: %s\n' "$journal_md"
  printf 'STAND-JSON: %s\n' "$gates_dir/stand.json"
  printf 'GATES-DIR: %s\n' "$gates_dir"
  printf 'ARTIFACTS-DIR: %s\n' "$artifacts_dir"
}

# The run-state exists from the bundle's first minute, not from the freeze: the merge gate, the cost record
# and the end-of-run check all hang on it, and a real run that skipped the freeze step had none of them.
project_of() {   # the project whose .claude holds the run-states, from the docs dir
  case "$1" in
    */.claude/*) printf '%s\n' "${1%%/.claude/*}" ;;
    *) printf '%s\n' "${CLAUDE_PROJECT_DIR:-$(git -C "$1" rev-parse --show-toplevel 2>/dev/null || true)}" ;;
  esac
}
write_state() {   # <docs-dir> <task> <run-id> <branch> <paths>
  local docs_abs proj branch="$4" state found guess=""
  docs_abs="$(cd "$1" && pwd)"; proj="$(project_of "$docs_abs")"
  [ -n "$proj" ] || { echo "STATE-SKIPPED: no project dir for $docs_abs (set CLAUDE_PROJECT_DIR)" >&2; return 0; }
  if [ -z "$branch" ]; then   # not given: the only branch that carries the task key, if there is exactly one
    found="$(git -C "$proj" for-each-ref --format='%(refname)' refs/heads refs/remotes 2>/dev/null \
      | sed -E 's#^refs/heads/##; s#^refs/remotes/[^/]+/##' | sort -u \
      | grep -iE "(^|[^[:alnum:]])$(printf '%s' "$2" | sed -E 's/[^[:alnum:]-]/./g')([^0-9]|\$)" || true)"
    [ -n "$found" ] && [ "$(wc -l <<< "$found" | tr -d ' ')" = 1 ] && guess="$found"
  fi
  state="$(bash "$0" state-path "$proj" "$2")"
  python3 -I - "$state" "$3" "$branch" "$docs_abs/qa-knowledge.md" "$5" "$guess" <<'PY' || return 1
import json, os, re, sys, time
state_path, run_id, branch, knowledge, paths, guess = sys.argv[1:]
p = dict(l.split(': ', 1) for l in paths.splitlines() if ': ' in l)
try:
    old = json.load(open(state_path, encoding='utf-8'))
except (OSError, ValueError):
    old = {}
# The sessions that work on the task: run-cost.sh and run-finish.sh know their runs by it, also when the task was
# queued with an ordinary message in another task's session.
session = os.environ.get('CLAUDE_CODE_SESSION_ID') or ''
sessions = [s for s in old.get('sessions') or [] if s != session] + ([session] if session else [])
if old.get('bundleDir') == p['BUNDLE-DIR']:
    if ((branch or guess) and not old.get('branch')) or sessions != (old.get('sessions') or []):
        old['branch'] = old.get('branch') or branch or guess
        old['sessions'] = sessions
        json.dump(old, open(state_path, 'w', encoding='utf-8'), ensure_ascii=False, indent=2)
    raise SystemExit(0)
m = re.search(r'(?:^|[^a-z0-9])r(\d+)(?![a-z0-9])', run_id.lower())
new = {
    'schemaVersion': 1, 'runId': run_id, 'status': 'planning', 'branch': branch or old.get('branch') or guess,
    'bundleDir': p['BUNDLE-DIR'], 'manifest': p['MANIFEST-MD'], 'manifestMd': p['MANIFEST-MD'], 'manifestJson': p['MANIFEST-JSON'],
    'report': p['REPORT-MD'], 'reportMd': p['REPORT-MD'], 'reportJson': p['REPORT-JSON'], 'artifactsIndexJson': p['ARTIFACTS-JSON'],
    'surfaces': p['SURFACES'], 'knowledge': knowledge if os.path.isfile(knowledge) else '', 'journal': p['JOURNAL-MD'],
    'stand': p['STAND-JSON'], 'finish': os.path.join(p['GATES-DIR'], 'finish.json'),
    'history': os.path.join(p['GATES-DIR'], 'history.json'), 'freeze': os.path.join(p['GATES-DIR'], 'freeze.json'),
    'currentRound': 'R' + (m.group(1) if m else '1'), 'roundStartedAt': int(time.time()), 'sessions': sessions,
    'gates': dict.fromkeys(('context', 'coverage', 'report', 'evidence', 'gap', 'learned'), 'pending'),
}
os.makedirs(os.path.dirname(state_path), exist_ok=True)
with open(state_path, 'w', encoding='utf-8') as f:
    json.dump(new, f, ensure_ascii=False, indent=2); f.write('\n')
PY
  printf 'RUN-STATE: %s\n' "$state"
}

case "$cmd" in
  init)
    docs_dir="${2:-}"
    task_id="${3:-}"
    run_id="${4:-}"; branch="${5:-}"
    [ -n "$docs_dir" ] && [ -n "$task_id" ] && [ -n "$run_id" ] || {
      echo "usage: qa-bundle.sh init <docs-dir> <task-id> <run-id> [branch]" >&2
      exit 2
    }
    mkdir -p "$docs_dir" || exit 1
    # QA run files stay local: never staged by a `git add -A`, never pushed. Use the repo's local exclude
    # file (not .gitignore — that would be a change to the project itself).
    if top="$(git -C "$docs_dir" rev-parse --show-toplevel 2>/dev/null)"; then
      ex="$(git -C "$top" rev-parse --git-path info/exclude 2>/dev/null)"
      case "$ex" in /*) ;; *) ex="$top/$ex";; esac
      docs_rel="$(cd "$docs_dir" && pwd -P)"; top_real="$(cd "$top" && pwd -P)"; docs_rel="${docs_rel#"$top_real"/}"
      mkdir -p "$(dirname "$ex")"
      for pat in "$docs_rel/" ".claude/qa-runs/" ".claude/qa-run.json"; do
        [ "$pat" = "/" ] && continue
        git -C "$top" check-ignore -q "${pat%/}" 2>/dev/null && continue
        grep -qxF "$pat" "$ex" 2>/dev/null || printf '%s\n' "$pat" >> "$ex"
      done
    fi
    paths="$(print_paths "$docs_dir" "$task_id" "$run_id")" || exit 1
    bundle_dir="$(printf '%s\n' "$paths" | sed -n 's/^BUNDLE-DIR: //p')"
    [ -d "$bundle_dir" ] && fresh=0 || fresh=1
    artifacts_json="$(printf '%s\n' "$paths" | sed -n 's/^ARTIFACTS-JSON: //p')"
    gates_dir="$(printf '%s\n' "$paths" | sed -n 's/^GATES-DIR: //p')"
    artifacts_dir="$(printf '%s\n' "$paths" | sed -n 's/^ARTIFACTS-DIR: //p')"
    mkdir -p "$bundle_dir" "$gates_dir" "$artifacts_dir" "$artifacts_dir/logs" "$artifacts_dir/api" "$artifacts_dir/screenshots" "$artifacts_dir/notes" || exit 1
    if [ ! -f "$artifacts_json" ]; then
      printf '{\n  "artifacts": []\n}\n' > "$artifacts_json"
    fi
    journal_md="$(printf '%s\n' "$paths" | sed -n 's/^JOURNAL-MD: //p')"
    # seed the run journal (never overwrite: it is the run's memory across sessions)
    if [ ! -f "$journal_md" ]; then
      printf '# Run journal — %s / %s\n## Resume here\n<round · last completed step/item · next step · what it waits on>\n## Left on stand\n| What | Where / id | Created (step / item) | Status |\n|---|---|---|---|\n## Log (append-only, UTC)\n' "$task_id" "$run_id" > "$journal_md"
    fi
    printf '%s\n' "$paths"
    # A finished run's old bundle, opened again, never takes the task's state back from a newer run.
    proj="$(project_of "$(cd "$docs_dir" && pwd)")"
    proj_state="${proj:+$(bash "$0" state-path "$proj" "$task_id")}"
    if [ "$fresh" = 1 ] || [ -z "$proj_state" ] || [ ! -f "$proj_state" ] || grep -qF "\"$bundle_dir\"" "$proj_state"; then
      write_state "$docs_dir" "$task_id" "$run_id" "$branch" "$paths" || exit 1
    else
      echo "STATE-KEPT: $proj_state belongs to another run of this task — not replaced (this bundle existed before)" >&2
    fi
    ;;
  next-round)
    # A new round = a new bundle: this version's gates all apply, the previous round's report stays as it was, and the
    # history gate can compare the two checklists. Why: a real R2 went on in the R1 bundle, made by an older version,
    # and ran without the freeze gate. Carried over: the checklist (boxes unticked; the user's changes and scope cuts
    # belong to the old round), the brief, batch prompts, what is still on the stand, the server's address.
    state_file="${2:-}"
    [ -f "$state_file" ] || { echo "usage: qa-bundle.sh next-round <run-state>" >&2; exit 2; }
    state_file="$(cd "$(dirname "$state_file")" && pwd)/$(basename "$state_file")"
    got="$(python3 -I - "$state_file" <<'PY'
import json, os, re, sys
try:
    s = json.load(open(sys.argv[1], encoding='utf-8'))
except ValueError as e:
    print(f'NEXT-ROUND-FAIL: unreadable run-state: {e}', file=sys.stderr); raise SystemExit(1)
b = (s.get('bundleDir') or '').rstrip('/')
if not os.path.isdir(b):
    print('NEXT-ROUND-FAIL: the run-state names no existing bundle — start with init', file=sys.stderr); raise SystemExit(1)
if not any(s.get(k) and os.path.isfile(s[k]) for k in ('reportJson', 'reportMd')):
    print(f'NEXT-ROUND-FAIL: {s.get("runId")} has no report yet — finish this round first', file=sys.stderr); raise SystemExit(1)
task_dir = os.path.dirname(b)
names = os.listdir(task_dir) + [str(s.get('currentRound') or '')]
nums = [int(m) for n in names for m in re.findall(r'(?:^|[^a-z0-9])r(\d{1,3})(?![a-z0-9])', n.lower())]
for v in (b, os.path.dirname(os.path.dirname(task_dir)), os.path.basename(task_dir), max(nums or [1]) + 1,
          s.get('branch') or '', s.get('standAddress') or '', s.get('standQueue') or ''):
    print(v)
PY
)" || exit 1
    { read -r prev; read -r docs_dir; read -r task_id; read -r n; read -r branch; read -r address; read -r queue; } <<< "$got"
    out="$(CLAUDE_PROJECT_DIR="${state_file%/.claude/qa-runs/*}" bash "$0" init "$docs_dir" "$task_id" "$task_id-r$n" "$branch")" || exit 1
    printf '%s\n' "$out"
    new="$(sed -n 's/^BUNDLE-DIR: //p' <<< "$out")"
    python3 -I - "$prev" "$new" <<'PY' || exit 1
import os, re, shutil, sys
prev, new = sys.argv[1:]
def read(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        return f.read()
carried = []
for name in ('manifest.json', 'recon.md', 'prompts'):
    src, dst = os.path.join(prev, name), os.path.join(new, name)
    if os.path.exists(src) and not os.path.exists(dst):
        (shutil.copytree if os.path.isdir(src) else shutil.copyfile)(src, dst); carried.append(name)
src, dst = os.path.join(prev, 'manifest.md'), os.path.join(new, 'manifest.md')
if os.path.isfile(src) and not os.path.exists(dst):
    old_round = re.compile(r'(?i)^\W*(changed after freeze:|re-?test scope\W+reduced by user)')
    text = ''.join(re.sub(r'^(\s*[-*] )\[[xX]\]', r'\1[ ]', l) for l in read(src).splitlines(True) if not old_round.match(l))
    with open(dst, 'w', encoding='utf-8') as f:
        f.write(text)
    carried.insert(0, 'manifest.md')
journal, old = os.path.join(new, 'journal.md'), os.path.join(prev, 'journal.md')
if os.path.isfile(old):
    m = re.search(r'(?ms)^## Left on stand[^\n]*\n(.*?)(?=^## |\Z)', read(old))
    rows = [l for l in (m.group(1) if m else '').splitlines() if l.startswith('|')][2:]
    rows = [l for l in rows if not re.match(r'(?i)(reverted|removed)', l.strip().strip('|').split('|')[-1].strip())]
    text = read(journal).rstrip('\n')
    if rows:
        text = text.replace('|---|---|---|---|\n', '|---|---|---|---|\n' + '\n'.join(rows) + '\n', 1); carried.append(f'{len(rows)} row(s) left on the stand')
    with open(journal, 'w', encoding='utf-8') as f:
        f.write(text + f'\n- continues {prev} — earlier answers are in its journal.md\n')
print(f'PREVIOUS-BUNDLE: {prev}')
print('CARRIED: ' + (', '.join(carried) or 'nothing'))
PY
    new_state="$(sed -n 's/^RUN-STATE: //p' <<< "$out")"
    [ -z "$address" ] || bash "$0" state set "$new_state" standAddress="$address" >/dev/null
    [ -z "$queue" ] || bash "$0" state set "$new_state" standQueue="$queue" >/dev/null
    ;;
  paths)
    docs_dir="${2:-}"
    task_id="${3:-}"
    run_id="${4:-}"
    [ -n "$docs_dir" ] && [ -n "$task_id" ] && [ -n "$run_id" ] || {
      echo "usage: qa-bundle.sh paths <docs-dir> <task-id> <run-id>" >&2
      exit 2
    }
    print_paths "$docs_dir" "$task_id" "$run_id"
    ;;
  state)
    subcmd="${2:-}"
    case "$subcmd" in
      validate)
        state_file="${3:-}"
        [ -n "$state_file" ] || { echo "usage: qa-bundle.sh state validate <qa-run.json>" >&2; exit 2; }
        [ -f "$state_file" ] || { echo "STATE-MISSING: $state_file" >&2; exit 1; }
        python3 - <<'PY' "$state_file"
import json, sys
from pathlib import Path

state = json.loads(Path(sys.argv[1]).read_text(encoding='utf-8'))
required = {
    'schemaVersion', 'runId', 'status', 'branch', 'bundleDir',
    'manifest', 'manifestMd', 'manifestJson',
    'report', 'reportMd', 'reportJson',
    'artifactsIndexJson', 'currentRound', 'gates'
}
missing = sorted(k for k in required if not state.get(k))
if missing:
    print('STATE-FAIL: missing required field(s): ' + ', '.join(missing))
    raise SystemExit(1)

gates = state.get('gates') or {}
missing_gates = [k for k in ('context', 'coverage', 'report', 'evidence') if not gates.get(k)]
if missing_gates:
    print('STATE-FAIL: missing gate status(es): ' + ', '.join(missing_gates))
    raise SystemExit(1)

print('STATE-OK: active run-state is complete')
PY
        ;;
      set)
        # state set <run-state> key=value …  — status, branch, currentRound, verdict, surfaces, knowledge,
        # gates.<name>, merged, standQueue, standAddress (stand-queue.sh). A new currentRound also restarts the round's clock;
        # refused once the bundle's checklist is frozen or reported: the next round gets its own bundle (next-round).
        # merged=<shared-branch>@<commit>: the task is already in that branch, so the merge gate has nothing to
        # guard. Accepted only when the commit really is in the branch; a new round or another branch clears it.
        # stopped=<the user's words>: the run ends without a verdict for now. run-finish.sh then records its cost; the
        # status stays, so the run resumes where it was. Setting a status or a round again clears it.
        # early=<why the round ends at NO-GO before the whole checklist ran, the user's words included>: a short report is
        # enough for the Stop hook (run-finish.sh); the merge gate still sees an unfinished run. Status planning or
        # running, or a new round, clears it.
        # The first status after `planning` freezes the checklist: a copy for verify-freeze.sh, never overwritten.
        state_file="${3:-}"
        [ -f "$state_file" ] && [ $# -ge 4 ] || { echo "usage: qa-bundle.sh state set <run-state> key=value …" >&2; exit 2; }
        shift 3
        python3 -I - "$state_file" "$@" <<'PY'
import fcntl, ipaddress, json, os, subprocess, sys, time
path, pairs = sys.argv[1], sys.argv[2:]
fcntl.flock(os.open(os.path.dirname(os.path.abspath(path)), os.O_RDONLY), fcntl.LOCK_EX)   # parallel calls write this file; held until exit
state = json.load(open(path, encoding='utf-8'))
session = os.environ.get('CLAUDE_CODE_SESSION_ID')
if session and session not in (state.get('sessions') or []) and any(p.split('=')[0] in ('status', 'currentRound', 'stopped') for p in pairs):
    state['sessions'] = (state.get('sessions') or []) + [session]   # a run resumed in a new session
for pair in pairs:
    key, eq, value = pair.partition('=')
    top, _, name = key.partition('.')
    if not eq or not (key in ('status', 'branch', 'currentRound', 'verdict', 'surfaces', 'knowledge', 'merged', 'standQueue', 'standAddress', 'stopped', 'early') or (top == 'gates' and name)):
        print(f'STATE-FAIL: cannot set {pair!r}', file=sys.stderr); raise SystemExit(2)
    if key == 'currentRound' and value != state.get('currentRound'):
        if any(state.get(k) and os.path.isfile(state[k]) for k in ('freeze', 'reportJson')):
            print(f'STATE-FAIL: {state.get("runId")} already has a frozen checklist or a report — a new round opens its own bundle: qa-bundle.sh next-round {path}', file=sys.stderr); raise SystemExit(1)
        state['roundStartedAt'] = int(time.time())
        state.pop('merged', None)
    if key in ('status', 'currentRound', 'stopped'):
        state.pop('stopped', None); state.pop('stoppedAt', None)
    if key == 'currentRound' or (key == 'status' and value in ('planning', 'running')):
        state.pop('early', None)
    if key == 'status':
        state.pop('verdictAt', None)
        if value == 'verdict':
            state['verdictAt'] = int(time.time())
    if key == 'early' and not value.strip():
        state.pop('early', None); continue
    if key == 'stopped':
        if value.strip():
            state['stopped'], state['stoppedAt'] = value.strip(), int(time.time())
        continue
    if key == 'branch' and value != state.get('branch'):
        state.pop('merged', None)
    if key == 'standAddress' and value:
        try:
            value = str(ipaddress.ip_address(value))
        except ValueError:
            print(f"STATE-FAIL: standAddress={value!r} — expected the server's IP address (names differ between projects on one server)", file=sys.stderr); raise SystemExit(2)
    if key == 'merged':
        name, _, commit = value.rpartition('@')
        inside = name and commit and not (name + commit).startswith('-') and any(subprocess.run(
            ['git', '-C', os.path.dirname(os.path.abspath(path)), 'merge-base', '--is-ancestor', commit, ref],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
            for ref in (f'refs/remotes/origin/{name}', f'refs/heads/{name}'))
        if not inside:
            print(f'STATE-FAIL: {value!r} — expected <branch>@<commit> with the commit already in that branch (git fetch first?)', file=sys.stderr); raise SystemExit(1)
    if top == 'gates':
        state.setdefault('gates', {})[name] = value
    else:
        state[key] = value
tmp = path + '.tmp'
with open(tmp, 'w', encoding='utf-8') as f:
    json.dump(state, f, ensure_ascii=False, indent=2); f.write('\n')
os.replace(tmp, path)
print('STATE-SET: ' + ' '.join(pairs))
PY
        rc=$?; [ "$rc" = 0 ] || exit "$rc"
        # The start of the run is where this gets forgotten: a real run worked 40 minutes with an empty resume point.
        journal="$(jq -r 'select(.status != "planning") | .journal // empty' "$state_file" 2>/dev/null)"
        if [ -n "$journal" ] && [ -f "$journal" ] && grep -q '^FAIL:.*Resume here' <<< "$(bash "$(dirname "$0")/verify-journal.sh" "$journal")"; then
          echo "RESUME-EMPTY: write \`## Resume here\` in $journal now (round · last done · next step · waits on) — a new session has nothing else to continue from"
        fi
        bash "$(dirname "$0")/verify-freeze.sh" --take "$state_file"
        ;;
      *)
        echo "usage: qa-bundle.sh state validate|set <run-state> …" >&2
        exit 2
        ;;
    esac
    ;;
  log)
    # One line for the journal's log, stamped with the real UTC time. A real run typed the times itself and was more
    # than an hour ahead by the end, so its NOISE windows and the order of events couldn't be trusted.
    state_file="${2:-}"; text="${*:3}"
    [ -n "$state_file" ] && [ -n "$text" ] || { echo "usage: qa-bundle.sh log <run-state> <text>" >&2; exit 2; }
    journal="$(jq -r '.journal // empty' "$state_file" 2>/dev/null)"
    [ -n "$journal" ] && [ -f "$journal" ] || { echo "LOG-FAIL: $state_file names no journal on disk" >&2; exit 1; }
    [ -z "$(tail -c 1 "$journal")" ] || echo >> "$journal"
    printf -- '- %s %s\n' "$(date -u +%Y-%m-%dT%H:%MZ)" "$(tr '\n' ' ' <<< "$text" | sed 's/ *$//')" >> "$journal"
    echo "LOGGED: $(tail -n 1 "$journal" | cut -c1-120)"
    ;;
  resume)
    # The whole restart packet for a fresh session, in one call: run-state + paths + the journal's
    # `## Resume here` and `## Left on stand` (never the append-only log — it is evidence, not context).
    # A session resumed from this packet starts at a few KB instead of re-reading the whole run.
    state_file="${2:-}"
    [ -n "$state_file" ] || { echo "usage: qa-bundle.sh resume <qa-run.json>" >&2; exit 2; }
    [ -f "$state_file" ] || { echo "RESUME-NONE: no active run-state at $state_file — this is a fresh run"; exit 1; }
    python3 - <<'PY' "$state_file"
import json, sys
from pathlib import Path

try:
    state = json.loads(Path(sys.argv[1]).read_text(encoding='utf-8'))
except (OSError, ValueError) as e:
    print(f'RESUME-FAIL: unreadable run-state: {e}')
    raise SystemExit(1)

print(f"RUN: {state.get('runId', '?')} · branch {state.get('branch', '?')} · round {state.get('currentRound', '?')} · status {state.get('status', '?')}")
if state.get('stopped'):
    print(f"STOPPED BY THE USER: {state['stopped']}")
if state.get('early'):
    print(f"ENDED EARLY: {state['early']} — the checklist wasn't run in full")
for key, label in (('bundleDir', 'BUNDLE-DIR'), ('manifestMd', 'MANIFEST-MD'), ('manifestJson', 'MANIFEST-JSON'),
                   ('reportMd', 'REPORT-MD'), ('reportJson', 'REPORT-JSON'), ('artifactsIndexJson', 'ARTIFACTS-JSON'),
                   ('surfaces', 'SURFACES'), ('knowledge', 'KNOWLEDGE'), ('journal', 'JOURNAL-MD'), ('stand', 'STAND-JSON')):
    if state.get(key):
        print(f'{label}: {state[key]}')
gates = state.get('gates') or {}
if gates:
    print('GATES: ' + ' '.join(f'{k}={v}' for k, v in gates.items()))

journal = state.get('journal')
if not journal or not Path(journal).is_file():
    print(f'RESUME-FAIL: run-state declares no readable journal ({journal or "unset"}) — nothing to resume from')
    raise SystemExit(1)

keep = False
for line in Path(journal).read_text(encoding='utf-8', errors='replace').splitlines():
    if line.startswith('## '):
        h = line.lower()
        keep = 'resume' in h or 'left on stand' in h
        if keep:
            print('--- journal: ' + line[3:].strip())
        continue
    if keep and line.strip():
        print(line)
PY
    ;;
  state-path)
    # The run-state of one task: <project>/.claude/qa-runs/<task-slug>.json — one file per task, so
    # several runs (one per session) share a working copy without reading each other's state.
    proj_dir="${2:-}"; task_id="${3:-}"
    [ -n "$proj_dir" ] && [ -n "$task_id" ] || { echo "usage: qa-bundle.sh state-path <project-dir> <task-id>" >&2; exit 2; }
    slug="$(slugify "$task_id")"
    per_task="${proj_dir%/}/.claude/qa-runs/$slug.json"
    legacy="${proj_dir%/}/.claude/qa-run.json"
    # A run started before per-task states keeps its legacy file until it ends: use it if it is this task's.
    if [ ! -f "$per_task" ] && [ -f "$legacy" ] \
       && python3 -c 'import json,sys; s=json.load(open(sys.argv[1])); sys.exit(0 if str(s.get("runId","")).lower().startswith(sys.argv[2]+"-") else 1)' "$legacy" "$slug" 2>/dev/null; then
      printf '%s\n' "$legacy"
    else
      printf '%s\n' "$per_task"
    fi
    ;;
  runs)
    # Every run-state in the project (qa-runs/*.json + the legacy qa-run.json), one line each.
    proj_dir="${2:-}"
    [ -n "$proj_dir" ] || { echo "usage: qa-bundle.sh runs <project-dir>" >&2; exit 2; }
    python3 - <<'PY' "${proj_dir%/}"
import glob, json, os, sys
proj = sys.argv[1]
files = sorted(glob.glob(os.path.join(proj, '.claude', 'qa-runs', '*.json')))
legacy = os.path.join(proj, '.claude', 'qa-run.json')
if os.path.isfile(legacy):
    files.append(legacy)
if not files:
    print('RUNS-NONE')
for f in files:
    try:
        s = json.load(open(f, encoding='utf-8'))
    except (OSError, ValueError):
        print(f'? · unreadable · {f}'); continue
    print(f"{s.get('runId', '?')} · branch {s.get('branch', '?')} · round {s.get('currentRound', '?')} · status {s.get('status', '?')}{' (stopped)' if s.get('stopped') else ''} · {f}")
PY
    ;;
  worktree)
    # A private, detached checkout of the task's commit for reading code. Parallel runs share the main
    # working copy, so none of them may checkout/pull there; each reads its own commit here instead.
    repo_dir="${2:-}"; task_id="${3:-}"; commit="${4:-}"
    [ -n "$repo_dir" ] && [ -n "$task_id" ] && [ -n "$commit" ] || { echo "usage: qa-bundle.sh worktree <repo-dir> <task-id> <commit>" >&2; exit 2; }
    base="${QA_WORKTREES:-${TMPDIR:-/tmp}/qa-worktrees}"
    wt="${base%/}/$(basename "$(cd "$repo_dir" && pwd)")-$(slugify "$task_id")"
    mkdir -p "$base" || exit 1
    if [ -d "$wt" ]; then
      git -C "$wt" checkout -q --detach "$commit" || exit 1
    else
      git -C "$repo_dir" worktree add -q --detach "$wt" "$commit" || exit 1
    fi
    printf 'WORKTREE: %s\n' "$wt"
    ;;
  scratch-merge)
    # The task's commit merged with other branches, for running tests on the result: always a detached worktree of
    # its own, no branch moves and nothing is pushed, so it needs no verdict (finalize-gate.sh guards the push).
    repo_dir="${2:-}"; task_id="${3:-}"; commit="${4:-}"
    [ $# -ge 5 ] || { echo "usage: qa-bundle.sh scratch-merge <repo-dir> <task-id> <commit> <branch>..." >&2; exit 2; }
    shift 4
    base="${QA_WORKTREES:-${TMPDIR:-/tmp}/qa-worktrees}"
    wt="${base%/}/$(basename "$(cd "$repo_dir" && pwd)")-$(slugify "$task_id")-merged"
    mkdir -p "$base" || exit 1
    if [ -d "$wt" ]; then
      git -C "$wt" checkout -q --detach "$commit" || exit 1
    else
      git -C "$repo_dir" worktree add -q --detach "$wt" "$commit" || exit 1
    fi
    for other in "$@"; do
      git -C "$wt" -c user.name=qa -c user.email=qa@localhost -c commit.gpgsign=false -c core.hooksPath=/dev/null \
        merge -q --no-edit --no-ff "$other" >&2 && continue
      conflicts="$(git -C "$wt" diff --name-only --diff-filter=U | tr '\n' ' ')"
      git -C "$wt" merge --abort 2>/dev/null
      echo "SCRATCH-MERGE-FAILED: $other${conflicts:+ conflicts in: $conflicts}"
      exit 1
    done
    printf 'WORKTREE: %s\nMERGED: %s = %s + %s\n' "$wt" "$(git -C "$wt" rev-parse --short HEAD)" "$commit" "$*"
    ;;
  worktree-remove)
    repo_dir="${2:-}"; task_id="${3:-}"
    [ -n "$repo_dir" ] && [ -n "$task_id" ] || { echo "usage: qa-bundle.sh worktree-remove <repo-dir> <task-id>" >&2; exit 2; }
    base="${QA_WORKTREES:-${TMPDIR:-/tmp}/qa-worktrees}"
    wt="${base%/}/$(basename "$(cd "$repo_dir" && pwd)")-$(slugify "$task_id")"
    if [ -d "$wt-merged" ]; then
      git -C "$repo_dir" worktree remove --force "$wt-merged" && echo "WORKTREE-REMOVED: $wt-merged"
    fi
    [ -d "$wt" ] || { echo "WORKTREE-NONE: $wt"; exit 0; }
    git -C "$repo_dir" worktree remove --force "$wt" && echo "WORKTREE-REMOVED: $wt"
    ;;
  *)
    echo "unknown command: $cmd (use init|paths|state|state-path|runs|log|resume|worktree|scratch-merge|worktree-remove)" >&2
    exit 2
    ;;
esac
