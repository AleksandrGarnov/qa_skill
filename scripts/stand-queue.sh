#!/usr/bin/env bash
# One queue per stand for the check batches of ALL QA runs on this machine, whatever project they test.
#
# Why: every run counted only its own batches ("2 at once on a shared stand"), so three runs put six on the same
# server; answers slowed down and each run took longer. Runs can't see each other, the hook can.
#
# As a PreToolUse hook it holds a batch agent's first command until the stand has a free place: no tokens are spent
# while waiting. Places: 2 qa-executor batches + 1 qa-reexecutor on the shared stand (3 + 1 while no other run is on
# that server; back to 2 as its batches end once one comes), 4 + 2 on a run's own stand.
# A free place goes to the waiting run that holds the fewest, then to whoever came first. SubagentStop frees it;
# an agent silent for 15 minutes loses it. Waited 9 minutes -> the call is refused with "repeat it".
# A run that holds nothing on a shared stand and has waited 3 minutes gets one place over the limit (one per server):
# another run's long batches must not hold up a one-minute check.
# A batch that doesn't touch the stand (CI, production reads) has the line `STAND: none` in its spawn prompt: no place, no wait.
#
# Which stand: runs wait for each other only on the same server, `standAddress=<its IP>` in the run-state
# (`qa-bundle.sh state set <run-state> standAddress=<ip>`). An address, not a name: two projects on one server must
# meet here. A run without one could be on any server, so it waits for everybody and everybody for it.
# `standQueue=<name>` is for a stand no other project uses. The address is stronger than the name: runs on one server
# see each other in any queue, and with company there the shared stand's limits apply to the named queue too.
# Any error lets the call through: the queue saves time, it isn't a gate.
#
# Usage: stand-queue.sh hook      # PreToolUse / SubagentStop event JSON on stdin (hooks/hooks.json)
#        stand-queue.sh status    # who is on each stand, who waits, seconds per call by number of neighbours
#   QA_STAND_QUEUE_DIR=<dir> (default ~/.qa-skill/stand-queue) · QA_STAND_WAIT=<seconds> (default 540) · QA_STAND_EXTRA=<seconds> (default 180)
set -uo pipefail
mode="${1:-hook}"
if [ "$mode" = hook ]; then
  QA_HOOK_EVENT="$(cat 2>/dev/null || true)"
  [[ "$QA_HOOK_EVENT" == *qa-executor* || "$QA_HOOK_EVENT" == *qa-reexecutor* ]] || exit 0
  export QA_HOOK_EVENT
elif [ "$mode" != status ]; then
  echo "usage: stand-queue.sh hook|status" >&2; exit 2
fi

python3 -I - "$mode" <<'PY'
import fcntl, glob, json, os, re, sys, time
mode = sys.argv[1]
root = os.environ.get('QA_STAND_QUEUE_DIR') or os.path.expanduser('~/.qa-skill/stand-queue')
SHARED, SILENT, GONE = 'shared', 900, 20      # GONE: a waiting hook that stopped refreshing was cancelled
LIMITS = {True: {'qa-executor': 2, 'qa-reexecutor': 1}, False: {'qa-executor': 4, 'qa-reexecutor': 2}}

def load(path):
    try:
        with open(path, encoding='utf-8') as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}

class Queue:
    """<name>.json under a lock; written back when the block ends."""
    def __init__(self, name):
        self.path = os.path.join(root, name + '.json')
    def __enter__(self):
        self.all = open(os.path.join(root, 'all.lock'), 'w')      # places are counted across the queues
        fcntl.flock(self.all, fcntl.LOCK_EX)
        self.lock = open(self.path + '.lock', 'w')                 # older versions of the plugin take only this one
        fcntl.flock(self.lock, fcntl.LOCK_EX)
        d, now = load(self.path), time.time()
        self.on = {k: v for k, v in (d.get('on') or {}).items() if now - v['seen'] < SILENT}
        self.wait = {k: v for k, v in (d.get('wait') or {}).items() if now - v['seen'] < GONE}
        return self
    def __exit__(self, *exc):
        tmp = self.path + '.tmp'
        with open(tmp, 'w', encoding='utf-8') as f:
            json.dump({'on': self.on, 'wait': self.wait}, f)
        os.replace(tmp, self.path); self.lock.close(); self.all.close()

def meet(a, b):
    """Can these two load the same server? An unknown address can be any."""
    a, b = a.get('address'), b.get('address')
    return not a or not b or a == b

def elsewhere(name, me):
    """(working, waiting) on the same server in the other queues."""
    now, out = time.time(), []
    for group, ttl in (('on', SILENT), ('wait', GONE)):
        out.append({k: v for n in names() if n != name for k, v in (load(os.path.join(root, n + '.json')).get(group) or {}).items()
                    if me['address'] and v.get('address') == me['address'] and now - v['seen'] < ttl})
    return out

def names():
    return sorted(os.path.basename(p)[:-5] for p in glob.glob(os.path.join(root, '*.json')))

def status():
    now = time.time()
    for n in names():
        with Queue(n) as q:
            print(f'STAND {n}: {len(q.on)} working, {len(q.wait)} waiting')
            for mark, group in (('on', q.on), ('waits', q.wait)):
                for v in sorted(group.values(), key=lambda v: v['since']):
                    print(f"  {mark:5} {v['run']} · {v['type']} · {int(now - v['since']) // 60} min" + (f" · {v['address']}" if v.get('address') else ''))
    speed = {}
    try:
        for l in open(os.path.join(root, 'log.jsonl'), encoding='utf-8'):
            r = json.loads(l)
            if r.get('calls', 0) >= 3:
                speed.setdefault((r['stand'], r['neighbours']), []).append(r['seconds'] / r['calls'])
    except (OSError, ValueError):
        pass
    for (stand, nb), v in sorted(speed.items()):
        v.sort(); print(f'SPEED {stand}: {nb} neighbour(s) -> {v[len(v) // 2]:.0f} s per call (median of {len(v)} batches)')
    if not names():
        print('NONE')

def run_of(e, agent):
    """(run id, queue name, server address) of the run whose bundle the agent's prompt names first; None: no stand."""
    t = os.path.expanduser(e.get('transcript_path') or '')
    first = ''
    for p in (e.get('agent_transcript_path') or '', os.path.join(t[:-6], 'subagents', f'agent-{agent}.jsonl'), t):
        if f'agent-{agent}' in os.path.basename(p) and os.path.isfile(p):
            with open(p, encoding='utf-8') as f:
                first = json.dumps(json.loads(f.readline()), ensure_ascii=False)
            break
    if re.search(r'(?:"|\\n)STAND: none\b', first):
        return None
    found = []                                # a prompt may also name an older run's files: open runs first, then by position
    proj = os.environ.get('CLAUDE_PROJECT_DIR') or e.get('cwd') or '.'
    for p in glob.glob(os.path.join(proj, '.claude', 'qa-runs', '*.json')):
        s = load(p)
        b = s.get('bundleDir') or ''
        m = b and re.search(re.escape('/'.join(b.rstrip('/').split('/')[-2:])) + r'(?![\w-])', first)
        if m:
            found.append((s.get('status') == 'verdict', m.start(), s.get('runId') or os.path.basename(b), re.sub(r'[^\w.-]', '-', s.get('standQueue') or '') or SHARED, str(s.get('standAddress') or '')))
    if found:
        return min(found)[2:]
    return (e.get('session_id') or 'unknown')[:8], SHARED, ''

def hook():
    e = json.loads(os.environ['QA_HOOK_EVENT'])
    agent, kind = e.get('agent_id') or '', (e.get('agent_type') or '').split(':')[-1]
    if kind not in LIMITS[True] or not re.fullmatch(r'[\w-]{2,}', agent):
        return 0
    os.makedirs(root, exist_ok=True)
    if e.get('hook_event_name') == 'SubagentStop':
        for n in names():
            with Queue(n) as q:
                v = q.on.pop(agent, None); q.wait.pop(agent, None)
            if v:
                with open(os.path.join(root, 'log.jsonl'), 'a', encoding='utf-8') as f:
                    f.write(json.dumps({'at': int(time.time()), 'stand': n + (f":{v['address']}" if v.get('address') else ''), 'run': v['run'], 'type': kind, 'waited': v['waited'],
                                        'seconds': int(time.time() - v['since']), 'calls': v['calls'], 'neighbours': v['neighbours']}) + '\n')
        return 0
    for n in names():                         # already on a stand: just refresh
        with Queue(n) as q:
            if agent in q.on:
                q.on[agent].update(seen=time.time(), calls=q.on[agent]['calls'] + 1,
                                   neighbours=max(q.on[agent]['neighbours'], sum(meet(v, q.on[agent]) for v in q.on.values()) - 1 + len(elsewhere(n, q.on[agent])[0])))
                return 0
    who = run_of(e, agent)
    if who is None:
        return 0
    run, name, address = who
    patience = float(os.environ.get('QA_STAND_EXTRA') or 180)
    until = time.time() + float(os.environ.get('QA_STAND_WAIT') or 540)
    while True:
        with Queue(name) as q:
            now = time.time()
            if agent in q.on:                 # a parallel call of the same agent got the place
                return 0
            me = q.wait.setdefault(agent, {'run': run, 'type': kind, 'since': now, 'address': address})
            me['seen'] = now
            on, wait = elsewhere(name, me)
            shared = name == SHARED or any(v['run'] != run for v in [*on.values(), *wait.values()])
            on = [v for v in q.on.values() if meet(v, me)] + list(on.values())
            wait = {**wait, **{k: v for k, v in q.wait.items() if meet(v, me)}}
            alone = all(v['run'] == run for v in [*on, *wait.values()])
            limit = LIMITS[shared][kind] + (shared and alone and kind == 'qa-executor')
            busy = [v for v in on if v['type'] == kind]
            held = lambda v: sum(b['run'] == v['run'] for b in busy)
            first = min((k for k, v in wait.items() if v['type'] == kind), key=lambda k: (held(wait[k]), wait[k]['since']))
            extra = (len(busy) >= limit and shared and held(me) == 0 and now - me['since'] >= patience
                     and not any(v.get('extra') for v in on))
            if (len(busy) < limit or extra) and first == agent:
                del q.wait[agent]
                q.on[agent] = {'run': run, 'type': kind, 'since': now, 'seen': now, 'calls': 1, 'address': address,
                               'waited': int(now - me['since']), 'neighbours': len(on), 'extra': extra}
                return 0
            others = ', '.join(sorted({v['run'] for v in busy}))
            if now >= until:
                me['seen'] = now + 120        # keeps its turn while the agent repeats the call
                print(f"⏳ The stand is busy ({others}): this call was not run. You keep your place in the queue. Repeat the same "
                      "call; it will wait again. This isn't a failure and not a reason to mark items blocked.", file=sys.stderr)
                return 2
        time.sleep(min(2, max(0.05, until - time.time())))

try:
    code = status() if mode == 'status' else hook()
except BrokenPipeError:
    code = 0
except Exception as x:
    if mode == 'status':
        raise
    code = 0
sys.exit(code or 0)
PY
