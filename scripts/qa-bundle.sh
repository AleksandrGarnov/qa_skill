#!/usr/bin/env bash
# Canonical QA bundle paths + active run-state validation.
# Keeps per-run markdown and JSON sidecars co-located under one stable bundle dir.
set -uo pipefail

cmd="${1:-}"
[ -n "$cmd" ] || { echo "usage: qa-bundle.sh init|paths|state|state-path|runs|resume|worktree|worktree-remove ..." >&2; exit 2; }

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

case "$cmd" in
  init)
    docs_dir="${2:-}"
    task_id="${3:-}"
    run_id="${4:-}"
    [ -n "$docs_dir" ] && [ -n "$task_id" ] && [ -n "$run_id" ] || {
      echo "usage: qa-bundle.sh init <docs-dir> <task-id> <run-id>" >&2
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
      *)
        echo "usage: qa-bundle.sh state validate <qa-run.json>" >&2
        exit 2
        ;;
    esac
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
for line in Path(journal).read_text(encoding='utf-8').splitlines():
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
    print(f"{s.get('runId', '?')} · branch {s.get('branch', '?')} · round {s.get('currentRound', '?')} · status {s.get('status', '?')} · {f}")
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
  worktree-remove)
    repo_dir="${2:-}"; task_id="${3:-}"
    [ -n "$repo_dir" ] && [ -n "$task_id" ] || { echo "usage: qa-bundle.sh worktree-remove <repo-dir> <task-id>" >&2; exit 2; }
    base="${QA_WORKTREES:-${TMPDIR:-/tmp}/qa-worktrees}"
    wt="${base%/}/$(basename "$(cd "$repo_dir" && pwd)")-$(slugify "$task_id")"
    [ -d "$wt" ] || { echo "WORKTREE-NONE: $wt"; exit 0; }
    git -C "$repo_dir" worktree remove --force "$wt" && echo "WORKTREE-REMOVED: $wt"
    ;;
  *)
    echo "unknown command: $cmd (use init|paths|state|state-path|runs|resume|worktree|worktree-remove)" >&2
    exit 2
    ;;
esac
