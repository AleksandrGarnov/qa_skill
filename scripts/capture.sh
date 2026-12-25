#!/usr/bin/env bash
# Run a command, keep its FULL output in the bundle as an artifact, print only a short view.
#
# Why: every turn of a session re-sends everything already in it. A 50 KB API response or page dump
# read once is paid for again on every later turn of the run. The evidence still has to exist in full
# (report.json references it by artifactRef), but the model only needs the lines that prove the claim.
#
# Usage: capture.sh <bundle-dir> <artifact-id> [--kind K] [--head N] [--grep REGEX] [--width W] [--base COMMIT] [--off-stand] [--timeout SECONDS] -- <command...>
#   --kind   api | logs | db | page | notes (default notes) — subfolder under <bundle>/artifacts/
#   --head   lines to print (default 30); with --grep, the cap on matching lines printed
#   --grep   print only lines matching this extended regex (plus the match count)
#   --width  max characters printed per line (default 400) — one-line JSON bodies stay readable
#   --timeout  stop the command and everything it started after this many seconds: exit 124, what it printed is kept
#            and registered (macOS has no `timeout`)
#   --base   the output comes from a build WITHOUT the change (this commit), taken to compare with: the stand gate
#            doesn't date the round by it, and it can't carry a pass on its own
#   --off-stand  the output doesn't come from the stand (CI status, git, a read of production): the stand gate doesn't
#            compare its time with the build and login checks
# For pipes or redirects, pass a shell: -- bash -c 'curl -s … | jq .'
#
# Output: `ARTIFACT: <id> · <path> · exit <rc> · <lines> lines / <bytes> bytes`, the short view, and
# `… N more lines in <path>` when truncated. The artifact is registered in <bundle>/artifacts.json
# (id, path, kind, command, exitCode, capturedAt, bytes) so report.json can cite it by id.
# Saving an output made earlier (`cat result.out`, also inside bash -c) adds `producedAt`, the oldest such file's
# modification time, and prints a PRODUCED line: the stand gate counts the evidence from then, not from the copy.
# Files tracked by git are source, not output, and don't count.
# Once the checklist is frozen it also prints `NOT PROVEN YET: …` while the round has no OK start check of the build or
# of a login the item needs (any login of the manifest, when the id doesn't name an item): the stand gate won't count
# this output for them.
# Exit: the command's own exit code; 2 on a usage error or an artifact id that already exists.
set -uo pipefail

usage() { echo "usage: capture.sh <bundle-dir> <artifact-id> [--kind K] [--head N] [--grep REGEX] [--width W] [--base COMMIT] [--off-stand] [--timeout SECONDS] -- <command...>" >&2; exit 2; }

bundle="${1:-}"; id="${2:-}"
[ -n "$bundle" ] && [ -n "$id" ] || usage
shift 2
kind="notes"; head_n=30; pattern=""; width=400; base=""; limit=0; off=""
while [ $# -gt 0 ]; do
  case "$1" in
    --kind)  kind="${2:-}"; shift 2 ;;
    --head)  head_n="${2:-}"; shift 2 ;;
    --grep)  pattern="${2:-}"; shift 2 ;;
    --width) width="${2:-}"; shift 2 ;;
    --off-stand) off=1; shift ;;
    --timeout) limit="${2:-}"; shift 2 ;;
    --base)  base="${2:-}"; [[ "$base" =~ ^[0-9a-f]{7,40}$ ]] || { echo "capture.sh: --base needs the commit the compared build was made from (7-40 hex digits)" >&2; exit 2; }; shift 2 ;;
    --) shift; break ;;
    *) usage ;;
  esac
done
[ $# -gt 0 ] || usage
case "$kind" in api|logs|db|page|notes) ;; *) echo "capture.sh: --kind must be api|logs|db|page|notes" >&2; exit 2 ;; esac
case "$head_n$width" in *[!0-9]*) echo "capture.sh: --head/--width must be numbers" >&2; exit 2 ;; esac
case "$limit" in ""|*[!0-9]*) echo "capture.sh: --timeout must be whole seconds" >&2; exit 2 ;; esac
case "$id" in *[!A-Za-z0-9._-]*) echo "capture.sh: artifact id may use only letters, digits, . _ -" >&2; exit 2 ;; esac
[ -d "$bundle" ] || { echo "capture.sh: no bundle dir $bundle (run qa-bundle.sh init first)" >&2; exit 2; }

index="$bundle/artifacts.json"
if [ -f "$index" ] && python3 -I -c 'import json,sys; a=json.load(open(sys.argv[1])); sys.exit(0 if any(x.get("id")==sys.argv[2] for x in a.get("artifacts",[])) else 1)' "$index" "$id"; then
  echo "capture.sh: artifact '$id' already exists in $index — evidence is never overwritten; use a new id (e.g. $id-r2)" >&2
  exit 2
fi

dir="$bundle/artifacts/$kind"
mkdir -p "$dir" || exit 2
out="$dir/$id.txt"
if [ "$limit" -gt 0 ]; then
  # its own process group, so a hung ssh or a child of the script goes too
  python3 -I -c '
import os, signal, subprocess, sys
try:
    p = subprocess.Popen(sys.argv[2:], start_new_session=True)
except OSError as e:
    print(e, file=sys.stderr); sys.exit(127)
def stop(*_):
    try: os.killpg(p.pid, signal.SIGKILL)
    except OSError: pass
for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
    signal.signal(s, lambda n, _: (stop(), sys.exit(128 + n)))
try:
    rc = p.wait(int(sys.argv[1]))
except subprocess.TimeoutExpired:
    stop(); p.wait(); sys.exit(124)
sys.exit(rc if rc >= 0 else 128 - rc)' "$limit" "$@" > "$out" 2>&1
else
  "$@" > "$out" 2>&1
fi
rc=$?
if [ "$limit" -gt 0 ] && [ "$rc" = 124 ]; then echo "TIMED OUT: stopped after ${limit} s — the output is partial, not evidence of an absence"; fi

lines="$(wc -l < "$out" | tr -d ' ')"
[ -s "$out" ] && [ -n "$(tail -c1 "$out")" ] && lines=$((lines+1))   # count a last line without newline
bytes="$(wc -c < "$out" | tr -d ' ')"

python3 -I - "$index" "$id" "$out" "$kind" "$rc" "$bytes" "$base" "$off" "$*" "$@" <<'PY' || { echo "capture.sh: could not register the artifact in $index" >&2; exit 2; }
import fcntl, json, sys, os, tempfile, datetime, glob, shlex, subprocess
VIEWERS = {'cat', 'head', 'tail', 'grep', 'egrep', 'rg', 'jq', 'sed', 'awk', 'cut', 'sort'}
NEUTRAL = {'echo', 'printf', 'true', ':'}

def saved_files(argv):
    """Local files a command only prints; [] when any part of it does something else (a real run)."""
    if len(argv) >= 3 and os.path.basename(argv[0]) in ('bash', 'sh', 'zsh') and argv[1] in ('-c', '-lc'):
        try:
            lex = shlex.shlex(argv[2].replace('\n', ' ; '), posix=True, punctuation_chars=True)
            lex.whitespace_split = True
            tokens = list(lex)
        except ValueError:
            return []
    else:
        tokens = list(argv)
        if any(set(t) <= set('();<>|&') for t in tokens if t):
            return []
    parts, skip = [[]], False
    for t in tokens:
        if skip:
            skip = False
        elif t and set(t) <= set('();<>|&'):
            if '>' in t:
                skip = True            # a redirect's target isn't input
            elif '<' not in t:
                parts.append([])
        else:
            parts[-1].append(t)
    cwd, files = os.getcwd(), []
    for part in filter(None, parts):
        name = os.path.basename(part[0])
        if name == 'cd' and len(part) == 2:
            cwd = os.path.join(cwd, os.path.expanduser(part[1]))
        elif name in VIEWERS:
            for arg in part[1:]:
                path = os.path.join(cwd, os.path.expanduser(arg))
                files += [f for f in ([path] if os.path.isfile(path) else glob.glob(path)) if os.path.isfile(f)]
        elif name not in NEUTRAL:
            return []
    return files

def tracked(path):
    try:
        return subprocess.run(['git', '-C', os.path.dirname(path) or '.', 'ls-files', '--error-unmatch', '--', os.path.basename(path)],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    except OSError:
        return False

def stamp(t):
    return t.astimezone(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')

index, aid, path, kind, rc, size, base, off, cmd = sys.argv[1:10]
fcntl.flock(os.open(os.path.dirname(os.path.abspath(index)), os.O_RDONLY), fcntl.LOCK_EX)   # parallel calls write this file; held until exit
data = json.load(open(index, encoding='utf-8')) if os.path.exists(index) else {'artifacts': []}
now = datetime.datetime.now(datetime.timezone.utc)
produced = [os.path.getmtime(f) for f in saved_files(sys.argv[10:]) if not tracked(f)]
extra = {**({'base': base} if base else {}), **({'offStand': True} if off else {})}
if produced and now.timestamp() - min(produced) > 5:
    extra['producedAt'] = stamp(datetime.datetime.fromtimestamp(min(produced), datetime.timezone.utc))
    print(f"PRODUCED: {extra['producedAt']} — an output saved earlier; as evidence it counts from then, not from now")
data.setdefault('artifacts', []).append({
    'id': aid, 'path': path, 'kind': kind, 'command': cmd, 'exitCode': int(rc),
    'capturedAt': stamp(now), 'bytes': int(size), **extra,
})
# a command may carry broken UTF-8 (macOS bash 3.2 `printf %q` on a non-ASCII path): record it with '?', never lose the record
text = (json.dumps(data, ensure_ascii=False, indent=2) + '\n').encode('utf-8', 'replace')
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(index))
with os.fdopen(fd, 'wb') as f:
    f.write(text)
os.replace(tmp, index)
PY

# the stand gate compares times only at the end of the run; say it at the first check, while a re-run costs seconds
if [ -z "$base$off" ] && [ -f "$bundle/gates/freeze.json" ] && [ -f "$bundle/manifest.json" ]; then
  python3 -I - "$bundle" "$id" <<'PY' 2>/dev/null
import json, os, re, sys
bundle, aid = sys.argv[1:3]
items = {str(i.get('id')): i for i in json.load(open(f'{bundle}/manifest.json', encoding='utf-8')).get('items') or []}
path = f'{bundle}/gates/stand.json'
stand = json.load(open(path, encoding='utf-8')) if os.path.exists(path) else {}
rounds = [str(r.get('round')) for r in stand.get('deploy') or []]
def ok(kind):
    return [r for r in stand.get(kind) or [] if rounds and str(r.get('round')) == rounds[-1] and r.get('phase') == 'start' and r.get('status') == 'ok']
def names(ids, ref):
    """Same rule as in verify-stand.sh."""
    found = [(m.start(), -len(i), i) for i in ids for m in [re.search(rf'(?:^|(?<=[-_.])){re.escape(i)}[a-z]?(?=[-_.]|$)', ref)]
             if m and not (m.start() and re.fullmatch(r'R\d+', i))]
    return min(found)[2] if found else None
item_id = names(items, aid)
need = []
for item in [items[item_id]] if item_id else items.values():
    raw = item.get('authRole')
    need += [str(r) for r in (raw if isinstance(raw, list) else [raw]) if str(r or '').strip().lower() not in ('', 'none')]
good = {r.get('role') for r in ok('auth')}
missing = ([] if ok('deploy') else ['the build (verify-deploy.sh --phase start)'])
logins = [r for r in dict.fromkeys(need) if r not in good]
if logins:
    missing.append(f'login {", ".join(logins)} (auth-probe.sh)')
if missing:
    print(f'NOT PROVEN YET: {" · ".join(missing)} — this output won\'t count for them; record the check first, then run the item')
PY
fi
echo "ARTIFACT: $id · $out · exit $rc · $lines lines / $bytes bytes"
clip() { cut -c "1-$width"; }
if [ -n "$pattern" ]; then
  matches="$(grep -cE -- "$pattern" "$out")"
  echo "MATCHES: $matches (pattern: $pattern)"
  grep -nE -- "$pattern" "$out" | head -n "$head_n" | clip
  [ "$matches" -gt "$head_n" ] && echo "… $((matches - head_n)) more matching lines in $out"
else
  head -n "$head_n" "$out" | clip
  [ "$lines" -gt "$head_n" ] && echo "… $((lines - head_n)) more lines in $out"
fi
exit "$rc"
