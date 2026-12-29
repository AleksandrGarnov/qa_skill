#!/usr/bin/env bash
# Stop hook: closes a QA round when the session ends its turn with a report on disk.
#
# Why: the gates and the cost row used to depend on the session remembering step 9 (spawn the reporter, run
# the gates, record the cost). A real light run wrote its own report, announced GO and skipped all three.
#
# For each run-state this session works on (only those that declare `finish`, written by qa-bundle.sh init):
#   1. no report with a verdict written since the round started, or agents still running -> nothing. A stub (the
#      plan step makes one for verify-coverage.sh) isn't a finished round: a real one used up the only reminder;
#   2. gates not green -> sends the session back ONCE per round with what is missing;
#   3. otherwise saves the report's bugs to <test-docs>/found-bugs.md (learned-checks.sh harvest), so the next run
#      on the same files knows them, records the round's cost (run-cost.sh record --once) and shows both lines.
#   A round that ended early (`early` in the run-state) with a NO-GO has no full checklist to pass: it needs a verdict
#   and a bug block, then its bugs and its cost are saved. `status=verdict` without a report is sent back once: a real
#   round was announced and closed without one, so its bugs were lost and the next round couldn't open.
#   A run the user stopped (`stoppedAt` in the run-state) has no gates to pass: only its cost is recorded.
# What was done is kept in <bundle>/gates/finish.json. A user who stops the run anyway isn't held: the second
# stop always goes through (the merge-gate hook still guards the branch).
#
# Usage: run-finish.sh   # Stop event JSON on stdin (hooks/hooks.json). Always exits 0.
set -uo pipefail
QA_HOOK_EVENT="$(cat 2>/dev/null || true)"; export QA_HOOK_EVENT
QA_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; export QA_SCRIPTS

python3 -I - <<'PY' 2>/dev/null
import glob, json, os, re, subprocess, sys, time

e = json.loads(os.environ.get('QA_HOOK_EVENT') or '{}')
here = os.environ['QA_SCRIPTS']
proj = os.environ.get('CLAUDE_PROJECT_DIR') or e.get('cwd') or '.'
transcript = os.path.expanduser(e.get('transcript_path') or '')
agents = [t for t in e.get('background_tasks') or [] if t.get('type') in ('subagent', 'workflow', 'teammate')]
if agents or not os.path.isfile(transcript):
    sys.exit(0)   # agents are still working: the turn's end isn't the round's end

def load(path):
    try:
        with open(path, encoding='utf-8') as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}

VERDICT = re.compile(r'(?:verdict|вердикт)[^\w<"]*(?:NO[- ]?GO|GO(?![A-Za-z]))(?!\s*[/|])', re.I)   # not the template's "GO / … / NO-GO"

def has_verdict(paths):
    for p in paths:
        if p.endswith('.json'):
            v = load(p)
            v = v.get('verdict') if isinstance(v, dict) else None
            v = (v.get('label') or v.get('value')) if isinstance(v, dict) else v
            if re.search(r'(?<![A-Z])GO(?![A-Z])', str(v or '').upper().replace('_', ' ')):
                return True
        else:
            with open(p, encoding='utf-8', errors='replace') as f:
                if VERDICT.search(f.read()):
                    return True
    return False

def no_go(paths):
    """The first readable verdict is NO-GO: report.json first, as everywhere else."""
    for p in sorted(paths, key=lambda p: not p.endswith('.json')):
        if p.endswith('.json'):
            v = load(p); v = v.get('verdict') if isinstance(v, dict) else None
            text = str((v.get('label') or v.get('value')) if isinstance(v, dict) else v or '')
        else:
            with open(p, encoding='utf-8', errors='replace') as f:
                m = VERDICT.search(f.read()); text = m.group(0) if m else ''
        if text.strip():
            return bool(re.search(r'NO[-_ ]?GO', text, re.I))
    return False

BUG = re.compile(r'(?ms)^### +\S+ +[—–-]+ +\S.*?\*\*Fingerprint')   # what learned-checks.sh harvest reads

def ours(bundle, state):
    if os.path.basename(transcript)[:-len('.jsonl')] in (state.get('sessions') or []):
        return True
    r = subprocess.run(['bash', f'{here}/run-cost.sh', 'owns', transcript, bundle], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return r.returncode == 0

def save(path, marker):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(marker, f, indent=2); f.write('\n')

lines, reasons = [], []
for path in sorted(glob.glob(os.path.join(proj, '.claude', 'qa-runs', '*.json'))):
    state = load(path)
    bundle, marker_path = state.get('bundleDir'), state.get('finish')
    if not bundle or not marker_path:
        continue
    rnd = str(state.get('currentRound') or 'R1')
    files = [p for p in (os.path.join(bundle, 'report.md'), os.path.join(bundle, 'report.json')) if os.path.isfile(p)]
    reports = [os.path.getmtime(p) for p in files]
    reported = bool(reports) and max(reports) >= float(state.get('roundStartedAt') or 0) and has_verdict(files)
    stopped = float(state.get('stoppedAt') or 0)
    stopped = stopped if not reported or stopped >= max(reports) else 0   # a verdict written after the stop counts
    if not reported and not stopped:
        announced = float(state.get('verdictAt') or 0)
        marker = load(marker_path); mine = marker.setdefault(rnd, {})
        if announced and announced >= float(state.get('roundStartedAt') or 0) and not mine.get('reportAskedAt') and not e.get('stop_hook_active') and ours(bundle, state):
            mine['reportAskedAt'] = int(time.time()); save(marker_path, marker)
            reasons.append(f"QA run {state.get('runId')} ({rnd}) has status=verdict but no report: its bugs aren't remembered, its cost has no verdict "
                           f"and the next round can't open. Finish step 9 (phase-3-verdict.md). The round ended at a NO-GO before the whole checklist ran → "
                           f"the short report (*A round that ends early*), after qa-bundle.sh state set {path} early=\"<why, the user's words>\". "
                           "Only what was really run goes in. This reminder comes once per round.")
        continue
    closed = stopped or max(reports)
    marker = load(marker_path)
    mine = marker.setdefault(rnd, {})
    if mine.get('costAt', 0) >= closed or not ours(bundle, state):
        continue
    if not stopped and not mine.get('askedAt') and not e.get('stop_hook_active'):
        early = state.get('early') and no_go(files)
        if early:
            md = os.path.join(bundle, 'report.md')
            if not (os.path.isfile(md) and BUG.search(open(md, encoding='utf-8', errors='replace').read())):
                mine['askedAt'] = int(time.time())
                reasons.append(f"QA run {state.get('runId')} ({rnd}) ended early with a NO-GO, but report.md has no bug block (`### <id> — <title>` with a "
                               "**Fingerprint**), so what stopped it won't be remembered. Add one per defect you saw (phase-3-verdict.md, *A round that ends "
                               "early*). This reminder comes once per round.")
        g = None if early else subprocess.run(['bash', f'{here}/finalize-gate.sh', '--check', path], stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
        if g and g.returncode == 2:
            mine['askedAt'] = int(time.time())
            reasons.append(f"QA run {state.get('runId')} ({rnd}) has a report, but its gates aren't green:\n{g.stderr.strip()}\n"
                           f"Finish step 9 (phase-3-verdict.md): spawn qa-skill:qa-reporter with the run-state {path}, or fix the report, its JSON "
                           "sidecars and the manifest from evidence that already exists, then run the gates. Don't invent a check that wasn't made: run it "
                           "now or report it as not executed. If the verdict changes, tell the user. This reminder comes once per round.")
    if not reasons:
        md, runs = os.path.join(bundle, 'report.md'), os.path.dirname(os.path.dirname(bundle.rstrip('/')))
        if not stopped and os.path.isfile(md) and os.path.basename(runs) == 'runs':
            h = subprocess.run(['bash', f'{here}/learned-checks.sh', 'harvest', os.path.join(os.path.dirname(runs), 'found-bugs.md'), md,
                                state.get('surfaces') or os.path.join(bundle, 'surfaces.txt')],
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
            if h.returncode == 0 and ' 0 new' not in h.stdout:
                lines.append(h.stdout.strip())
        c = subprocess.run(['bash', f'{here}/run-cost.sh', 'record', path, '--once', '--projects-root', os.path.dirname(os.path.dirname(transcript))],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        if c.returncode == 0:
            mine['costAt'] = time.time()
            if 'already recorded' not in c.stdout:
                lines.append(c.stdout.strip())
    save(marker_path, marker)

out = {}
if reasons:
    out = {'decision': 'block', 'reason': '\n\n'.join(reasons)}
if lines:
    out['systemMessage'] = '\n'.join(lines)
if out:
    print(json.dumps(out, ensure_ascii=False))
PY
exit 0
