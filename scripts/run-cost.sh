#!/usr/bin/env bash
# Personal cost ledger — what each QA iteration cost, for the operator only.
#
# Reads the Claude Code transcripts (main session + every subagent) of the sessions that worked on the
# run's task, sums the API usage since the previous ledger row for that task, prices it at Anthropic API
# list prices and appends one row to a ledger kept OUTSIDE the project (default ~/.qa-skill/cost-ledger.md),
# so it never lands in a report, a ticket comment or a PR. On a subscription the $ figure is the
# API-equivalent cost — the trend matters, not the bill.
#
# Usage:
#   run-cost.sh record <run-state.json> [--once] [--ledger F] [--projects-root D] [--now ISO]   # append one row
#       --once: no second row for a round whose report hasn't changed since its row — safe to repeat.
#       A run the user stopped (`qa-bundle.sh state set … stopped=…`) gets a row too, with `stopped` as its verdict.
#       A session that ran several tasks is split between them: each API call is billed to the task it worked on.
#       Work after the verdict (a changed report) gets its own row, and the line ends with the round's total.
#   run-cost.sh owns <transcript> <bundle-dir>   # exit 0 when that session runs the bundle's task (run-finish.sh)
#   run-cost.sh hook    # SubagentStop hook (hooks.json): event JSON on stdin; when the qa-reporter agent
#                       # finishes with a verdict, records the round and shows the COST line. Always exits 0.
#   run-cost.sh list [--ledger F]                                                      # print the ledger (or NONE)
set -uo pipefail

cmd="${1:-}"
[ -n "$cmd" ] || { echo "usage: run-cost.sh record <run-state.json> [...] | hook | owns <transcript> <bundle> | list [--ledger F]" >&2; exit 2; }
shift
[ "$cmd" = "hook" ] && { QA_HOOK_EVENT="$(cat)"; export QA_HOOK_EVENT; }   # the heredoc below takes stdin

python3 - "$cmd" "$@" <<'PY'
import contextlib, datetime as dt, glob, io, json, os, re, sys

# $/MTok: input, output, cache read. Cache writes: 5m = 1.25x input, 1h = 2x input.
# Source: platform.claude.com/docs/en/about-claude/pricing, checked 2026-12-23. A model is priced only on an
# exact name (a date suffix aside): a new version must show up as unpriced, not borrow its predecessor's price.
PRICES = {
    "claude-fable-5-2": (8.0, 40.0, 0.20),
    "claude-mythos-5-2": (8.0, 40.0, 0.20),
    "claude-fable-5-1": (10.0, 50.0, 0.25),
    "claude-mythos-5-1": (10.0, 50.0, 0.25),
    "claude-fable-5": (10.0, 50.0, 1.0),
    "claude-mythos-5": (10.0, 50.0, 1.0),
    "claude-opus-5-6": (4.0, 20.0, 0.20),
    "claude-opus-5-5": (4.0, 20.0, 0.20),
    "claude-opus-5": (5.0, 25.0, 0.50),
    "claude-opus-4-8": (5.0, 25.0, 0.50),
    "claude-opus-4-7": (5.0, 25.0, 0.50),
    "claude-opus-4-6": (5.0, 25.0, 0.50),
    "claude-opus-4-5": (5.0, 25.0, 0.50),
    "claude-opus-4-1": (15.0, 75.0, 1.50),
    "claude-sonnet-5-6": (2.0, 10.0, 0.10),
    "claude-sonnet-5-5": (2.0, 10.0, 0.10),
    "claude-sonnet-5": (2.0, 10.0, 0.20),
    "claude-sonnet-4-6": (3.0, 15.0, 0.30),
    "claude-sonnet-4-5": (3.0, 15.0, 0.30),
    "claude-haiku-5-5": (0.10, 0.50, 0.01),
    "claude-haiku-4-5": (1.0, 5.0, 0.10),
}
LONG_PROMPT = {"claude-haiku-5-5": (100_000, (0.50, 2.50, 0.05))}   # dearer when the prompt is longer than this
HEADER = """# QA cost ledger (personal)
> One row per QA iteration: what the main session and its subagents spent since the previous row for the
> same task. $ = Anthropic API list prices (API-equivalent on a subscription). Written by `run-cost.sh record`;
> not part of any report. "Peak ctx" is the largest main-session context — the number that drives cost.
> "Duration" is wall-clock from the round's start (its test-iteration call) to the row (the time budget: light ≤ 15 min, normal ≤ 30, complex ≤ 40).

| Date | Task | Run · round | Verdict | API calls main / sub | Peak ctx | Tokens main / sub | ≈ $ | Until | Duration |
|------|------|-------------|---------|----------------------|----------|-------------------|-----|-------|----------|
"""

def die(msg, code=2):
    print(msg, file=sys.stderr); sys.exit(code)

def parse_ts(s):
    return dt.datetime.fromisoformat(s.replace("Z", "+00:00"))

def opts(args):
    out, pos, i = {}, [], 0
    while i < len(args):
        if args[i] == "--once":
            out["once"] = True; i += 1
        elif args[i].startswith("--"):
            if i + 1 >= len(args): die(f"missing value for {args[i]}")
            out[args[i][2:]] = args[i + 1]; i += 2
        else:
            pos.append(args[i]); i += 1
    return out, pos

def price_of(model, prompt=0):
    key = re.sub(r"(-\d{8})?(\[\w+\])?$", "", model)
    limit, dearer = LONG_PROMPT.get(key, (None, None))
    return dearer if limit and prompt > limit else PRICES.get(key)

def cost(u, model):
    p = price_of(model, ctx(u))
    if p is None:
        return None
    inp, out, read = p
    cc = u.get("cache_creation") or {}
    w1h = cc.get("ephemeral_1h_input_tokens", 0) or 0
    w5m = (u.get("cache_creation_input_tokens", 0) or 0) - w1h
    return (u.get("input_tokens", 0) * inp + u.get("output_tokens", 0) * out
            + u.get("cache_read_input_tokens", 0) * read
            + w5m * inp * 1.25 + w1h * inp * 2) / 1e6

def usage_in(path, since, until, mine=None):
    """Unique API calls (by message id) in one transcript inside (since, until]."""
    calls = {}
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if '"usage"' not in line:
                continue
            try:
                d = json.loads(line)
            except ValueError:
                continue
            m = d.get("message") or {}
            if d.get("type") != "assistant" or "usage" not in m or m.get("model") in (None, "<synthetic>"):
                continue
            ts = d.get("timestamp")
            if not ts:
                continue
            t = parse_ts(ts)
            if (since and t <= since) or t > until:
                continue
            if mine and not mine(m.get("id") or ts):
                continue
            calls[m.get("id") or ts] = (m["usage"], m["model"], t)
    return list(calls.values())

def ctx(u):
    return sum(u.get(k, 0) or 0 for k in ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"))

def total(u):
    return ctx(u) + (u.get("output_tokens", 0) or 0)

def last_until(ledger, task):
    if not os.path.exists(ledger):
        return None
    last = None
    for row in open(ledger, encoding="utf-8"):
        cells = [c.strip() for c in row.strip().strip("|").split("|")]
        if len(cells) >= 9 and cells[1] == task and re.match(r"\d{4}-\d\d-\d\dT", cells[8]):
            last = parse_ts(cells[8])
    return last

def report_file(bundle):
    return next((p for p in (os.path.join(bundle, n) for n in ("report.json", "report.md")) if os.path.isfile(p)), "")

def recorded(ledger, task, closed):
    """The task's last row if nothing closed the round since: its report changed, or the user stopped the run."""
    last = None
    if os.path.exists(ledger):
        for row in open(ledger, encoding="utf-8"):
            cells = [c.strip() for c in row.strip().strip("|").split("|")]
            if len(cells) >= 9 and cells[1] == task:
                last = cells
    if not last or not re.match(r"\d{4}-\d\d-\d\dT", last[8]) or not closed:
        return None
    return last if parse_ts(last[8]).timestamp() >= int(closed) else None

def round_total(ledger, task, run):
    """" · round total ≈ $25.12 (20.68 + 4.44)" once the round has more than one row: work after the verdict."""
    spent = []
    for row in open(ledger, encoding="utf-8"):
        cells = [c.strip() for c in row.strip().strip("|").split("|")]
        if len(cells) >= 9 and cells[1] == task and cells[2] == run and re.fullmatch(r"[\d.]+\*?", cells[7]):
            spent.append(cells[7])
    if len(spent) < 2:
        return ""
    star = "*" if any(s.endswith("*") for s in spent) else ""
    return f" · round total ≈ ${sum(float(s.rstrip('*')) for s in spent):.2f}{star} ({' + '.join(spent)})"

def asked_task(args, task_dir, task):
    """The task a test-iteration call is for: the first one its text names. Later ones are only mentioned — a real call
    pasted a comment ending "fixed separately in <other task>", and that task paid for the whole session."""
    runs, task = os.path.dirname(task_dir), task.lower()
    known = {task} | {d.lower() for d in (os.listdir(runs) if os.path.isdir(runs) else [])}
    series = re.match(r"(.*\D)\d+$", task)     # PAY-7 -> any PAY-<n>, with or without a run of its own
    names = sorted(map(re.escape, known), key=len, reverse=True) + ([re.escape(series.group(1)) + r"\d+"] if series else [])
    m = re.search(r"(?<![a-z0-9])(" + "|".join(names) + r")(?![0-9])", args.lower())
    return m.group(1) if m else None

def own_session(text, task_dir, task):
    """A session counts for the task if its test-iteration invocation is for the task (asked_task), or — when it was
    invoked without a task (a resume) — if its own tool calls touched the task's runs dir. A bare mention is
    not enough: Claude Code logs file edits made by OTHER sessions in the same working tree into this one."""
    named, touched, starts = [], False, []
    for line in text.splitlines():
        try:
            d = json.loads(line)
        except ValueError:
            continue
        content = (d.get("message") or {}).get("content")
        if d.get("type") == "user" and isinstance(content, str) and "test-iteration</command-name>" in content:
            m = re.search(r"<command-args>(.*?)</command-args>", content, re.S)
            if m and m.group(1).strip():
                named.append(asked_task(m.group(1), task_dir, task) == task.lower())
                if named[-1] and d.get("timestamp"):
                    starts.append(parse_ts(d["timestamp"]))
        elif d.get("type") == "assistant" and isinstance(content, list):
            for b in content:
                if b.get("type") == "tool_use" and task_dir in json.dumps(b.get("input"), ensure_ascii=False):
                    touched = True
    if named:
        return any(named), starts
    return touched, starts

def session_files(projects_root, project_dir, task_dir, task, listed=()):
    escaped = re.sub(r"[^A-Za-z0-9]", "-", project_dir) if project_dir else ""
    dirs = [os.path.join(projects_root, escaped)] if escaped and os.path.isdir(os.path.join(projects_root, escaped)) \
        else sorted(glob.glob(os.path.join(projects_root, "*")))
    task_b = task.lower().encode()
    for d in dirs:
        for main in glob.glob(os.path.join(d, "*.jsonl")):
            with open(main, "rb") as f:
                raw = f.read()
            sid = os.path.basename(main)[:-6]
            if task_b not in raw.lower() and sid not in listed:
                continue
            mine, starts = own_session(raw.decode("utf-8", "replace"), task_dir, task)
            if mine or sid in listed:
                yield main, sorted(glob.glob(os.path.join(main[:-6], "subagents", "*.jsonl"))), starts

def tasks_of(sid, state_path, project_dir):
    """The tasks whose run-state lists this session (qa-bundle.sh writes it): more than one = a queue of tasks."""
    found = set()
    for d in {os.path.dirname(os.path.abspath(state_path)), os.path.join(project_dir, ".claude", "qa-runs")}:
        for p in glob.glob(os.path.join(d, "*.json")):
            try:
                s = json.load(open(p, encoding="utf-8"))
                if sid in (s.get("sessions") or []):
                    found.add(os.path.basename(os.path.dirname(s["bundleDir"].rstrip("/"))))
            except (OSError, ValueError, KeyError, TypeError, AttributeError):
                continue
    return found

def split_by_task(main, subs, tasks):
    """Whose work each API call was, in a session that ran several tasks: (call key -> task, subagent file -> task).
    The main session works on a task from the moment it names it in a call or the user does; an agent belongs to the
    first task its prompt names. Text naming several tasks (a summary, a listing) doesn't switch."""
    key = re.compile(r"(?<![a-z0-9])(" + "|".join(sorted(map(re.escape, tasks), key=len, reverse=True)) + r")(?![0-9])")
    def text_of(content):
        return content if isinstance(content, str) else "\n".join(str(b.get("text") or "") for b in content or [] if isinstance(b, dict))
    now, calls, line = None, {}, []
    with open(main, encoding="utf-8", errors="replace") as f:
        for raw in f:
            try:
                d = json.loads(raw)
            except ValueError:
                continue
            m, ts = d.get("message") or {}, d.get("timestamp")
            content = m.get("content")
            if d.get("type") == "user":
                named = key.findall(text_of(content).lower())
            elif d.get("type") == "assistant":
                named = [t for b in (content if isinstance(content, list) else []) if b.get("type") == "tool_use"
                         for t in key.findall(json.dumps(b.get("input"), ensure_ascii=False).lower())[:1 if b.get("name") in ("Agent", "Task", "Skill") else None]]
            else:
                continue
            if len(set(named)) == 1 and named[0] != now:
                now = named[0]
                if ts:
                    line.append((parse_ts(ts), now))
            if d.get("type") == "assistant" and (m.get("id") or ts):
                calls[m.get("id") or ts] = now
    first = line[0][1] if line else None
    calls = {k: v or first for k, v in calls.items()}
    agents = {}
    for s in subs:
        prompt, ts = "", None
        with open(s, encoding="utf-8", errors="replace") as f:
            for raw in f:
                try:
                    d = json.loads(raw)
                except ValueError:
                    continue
                if d.get("type") in ("user", "assistant"):
                    prompt, ts = text_of((d.get("message") or {}).get("content")).lower(), d.get("timestamp")
                    break
        m = key.search(prompt)
        agents[s] = m.group(1) if m else next((t for at, t in reversed(line) if ts and at <= parse_ts(ts)), first)
    return calls, agents

def run_start(bundle, starts, round_started=0):
    """No previous row for the task: start at the invocation that began THIS run — the latest
    test-iteration call naming the task made before the run's bundle was created — not at the task's first
    ever session (a re-test's first row would otherwise carry every earlier round)."""
    try:
        st = os.stat(bundle)
        born = dt.datetime.fromtimestamp(getattr(st, "st_birthtime", st.st_mtime), dt.timezone.utc)
    except OSError:
        return None
    if round_started:   # no call for this round near its start (a queued task, or only an old round's call): its own clock
        clock = dt.datetime.fromtimestamp(round_started, dt.timezone.utc)
        if not any(clock - dt.timedelta(hours=1) <= s <= clock + dt.timedelta(minutes=5) for s in starts):
            return clock
    before = [s for s in starts if s <= born + dt.timedelta(minutes=5)]
    return max(before) - dt.timedelta(seconds=1) if before else None

def fmt_m(n):
    return f"{n / 1e6:.1f}M" if n >= 1e5 else f"{n / 1e3:.0f}k"

def record(o, pos):
    if not pos:
        die("usage: run-cost.sh record <run-state.json> [--ledger F] [--projects-root D] [--now ISO]")
    try:
        state = json.load(open(pos[0], encoding="utf-8"))
    except (OSError, ValueError) as e:
        die(f"cannot read run-state {pos[0]}: {e}")
    bundle = state.get("bundleDir") or ""
    if not bundle:
        die("run-state has no bundleDir")
    task_dir = os.path.dirname(bundle.rstrip("/"))
    task = os.path.basename(task_dir)
    run = f"{state.get('runId', '?')} · {state.get('currentRound', '?')}"
    verdict = "—"
    try:
        v = json.load(open(os.path.join(bundle, "report.json"), encoding="utf-8")).get("verdict") or "—"
        # report.json may carry the verdict as an object ({value, label, reason, …}) — keep one short label
        verdict = (v.get("label") or v.get("value") or "—") if isinstance(v, dict) else str(v)
        verdict = verdict.replace("|", "/").strip()
    except (OSError, ValueError):   # no JSON sidecar: the verdict line of the markdown report
        try:
            m = re.search(r"\*\*(?:Verdict|Вердикт):?\*\*:?\s*(.+)", open(os.path.join(bundle, "report.md"), encoding="utf-8").read())
            word = m and re.search(r"NO-GO|GO with deferrals|GO", m.group(1))
            verdict = word.group(0) if word else "—"
        except OSError:
            pass
    report = report_file(bundle)
    closed = os.stat(report).st_mtime if report else 0
    stopped = state.get("stoppedAt") or 0
    if stopped and (verdict == "—" or stopped >= closed):   # ended by the user, no verdict since
        verdict, closed = "stopped", stopped
    ledger = o["ledger"]
    until = parse_ts(o["now"]) if "now" in o else dt.datetime.now(dt.timezone.utc)
    if o.get("once"):
        row = recorded(ledger, task, closed)
        if row:
            print(f"COST: {task} {row[2]} ≈ ${row[7]}" + (f" · {row[9]}" if len(row) > 9 else "") + f" (already recorded){round_total(ledger, task, row[2])} -> {ledger}")
            return
    since = billed = last_until(ledger, task)
    project_dir = os.environ.get("CLAUDE_PROJECT_DIR") or (bundle.split("/.claude/")[0] if "/.claude/" in bundle else "")
    root = o.get("projects-root") or os.path.join(os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude"), "projects")

    listed = state.get("sessions") or []
    found = list(session_files(root, project_dir, task_dir, task, listed))
    starts = [s for _, _, ss in found for s in ss if s <= until]
    began = run_start(bundle, starts, float(state.get("roundStartedAt") or 0))
    if since is None:
        since = began
        if began and began not in [s - dt.timedelta(seconds=1) for s in starts]:
            since = began - dt.timedelta(minutes=10)   # the brief is ordered a little before the round's clock starts

    main_calls, sub_calls, sessions = [], [], 0
    for main, subs, _ in found:
        tasks = tasks_of(os.path.basename(main)[:-6], pos[0], project_dir) | {task}
        calls, agents = split_by_task(main, subs, tasks) if len(tasks) > 1 else ({}, {})
        start = since if len(tasks) < 2 else billed   # split by task: what was done for a queued task before its clock started is its own too
        got = usage_in(main, start, until, (lambda k: calls.get(k) == task) if len(tasks) > 1 else None)
        sessions += 1 if got else 0
        main_calls += got
        for s in subs:
            if len(tasks) > 1 and agents[s] != task:
                continue
            sub_calls += usage_in(s, start, until)
    if not main_calls and not sub_calls:
        die(f"NO-USAGE: no transcript activity for {task} since {since or 'the start'}", 1)

    dollars, unpriced = 0.0, set()
    for u, m, _ in main_calls + sub_calls:
        c = cost(u, m)
        if c is None:
            unpriced.add(m)
        else:
            dollars += c
    peak = max((ctx(u) for u, _, _ in main_calls), default=0)
    tok_main = sum(total(u) for u, _, _ in main_calls)
    tok_sub = sum(total(u) for u, _, _ in sub_calls)
    # The round's start: the call that began this run; for a later round in the same bundle, the first call
    # after the previous row. Talk about the last verdict is paid for in this row but isn't the round's time.
    if began is None or (since and began < since):
        began = min((s for s in starts if since is None or s > since), default=None)
    first = began or min(c[2] for c in main_calls + sub_calls)
    mins = int((until - first).total_seconds() // 60)
    dur = f"{mins // 60}h{mins % 60:02d}m" if mins >= 60 else f"{mins}m"
    usd = f"{dollars:.2f}" + ("*" if unpriced else "")
    row = (f"| {until.date()} | {task} | {run} | {verdict} | {len(main_calls)} / {len(sub_calls)} | {fmt_m(peak)} "
           f"| {fmt_m(tok_main)} / {fmt_m(tok_sub)} | {usd} | {until.strftime('%Y-%m-%dT%H:%M:%SZ')} | {dur} |\n")

    os.makedirs(os.path.dirname(os.path.abspath(ledger)), exist_ok=True)
    new = not os.path.exists(ledger)
    with open(ledger, "a", encoding="utf-8") as f:
        if new:
            f.write(HEADER)
        f.write(row)
    note = f" (unpriced models: {', '.join(sorted(unpriced))})" if unpriced else ""
    print(f"COST: {task} {run} ≈ ${usd} · {dur} · calls {len(main_calls)}/{len(sub_calls)} · peak ctx {fmt_m(peak)} "
          f"· sessions {sessions}{note}{round_total(ledger, task, run)} -> {ledger}")

def hook(o):
    """SubagentStop: find the run-state named in the reporter's prompt and record the round once."""
    e = json.loads(os.environ.get("QA_HOOK_EVENT") or "{}")
    if str(e.get("agent_type") or "").split(":")[-1] != "qa-reporter":
        return
    with open(os.path.expanduser(e["agent_transcript_path"]), encoding="utf-8", errors="replace") as f:
        content = (json.loads(f.readline()).get("message") or {}).get("content")
    prompt = content if isinstance(content, str) else "\n".join(b.get("text", "") for b in content or [])
    state = None
    for m in re.finditer(r"(?=(/[^\n\"'`]*?\.claude/qa-run(?:s/[\w.-]+?)?\.json))", prompt):
        if os.path.isfile(m.group(1)):
            state = m.group(1); break
    if not state:   # named by its bundle only
        for f in glob.glob(os.path.join(e.get("cwd") or ".", ".claude", "qa-runs", "*.json")):
            b = json.load(open(f, encoding="utf-8")).get("bundleDir")
            if b and re.search(re.escape(b.rstrip("/")) + r"(?![\w-])", prompt):
                state = f; break
    if not state:
        return
    bundle = json.load(open(state, encoding="utf-8")).get("bundleDir") or ""
    if not json.load(open(os.path.join(bundle, "report.json"), encoding="utf-8")).get("verdict"):
        return   # stopped before a verdict: the next reporter's row covers it
    o["once"] = True
    if e.get("transcript_path"):
        o.setdefault("projects-root", os.path.dirname(os.path.dirname(os.path.expanduser(e["transcript_path"]))))
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        record(o, [state])
    print(json.dumps({"systemMessage": out.getvalue().strip()}, ensure_ascii=False))

cmd, args = sys.argv[1], sys.argv[2:]
o, pos = opts(args)
o.setdefault("ledger", os.environ.get("QA_COST_LEDGER") or os.path.expanduser("~/.qa-skill/cost-ledger.md"))
if cmd == "record":
    record(o, pos)
elif cmd == "owns":
    text = open(pos[0], encoding="utf-8", errors="replace").read()
    task_dir = os.path.dirname(pos[1].rstrip("/"))
    ran = "test-iteration</command-name>" in text or re.search(r'"skill": ?"(?:qa-skill:)?test-iteration"', text)
    sys.exit(0 if ran and own_session(text, task_dir, os.path.basename(task_dir))[0] else 1)
elif cmd == "hook":
    try:
        hook(o)
    except (Exception, SystemExit):
        pass   # bookkeeping never gets in the way of a run; the session's own `record --once` reports errors
    sys.exit(0)
elif cmd == "list":
    if os.path.exists(o["ledger"]):
        sys.stdout.write(open(o["ledger"], encoding="utf-8").read())
    else:
        print("NONE")
else:
    die(f"unknown command: {cmd}")
PY
