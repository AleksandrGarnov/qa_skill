#!/usr/bin/env bash
# Run a command, keep its FULL output in the bundle as an artifact, print only a short view.
#
# Why: every turn of a session re-sends everything already in it. A 50 KB API response or page dump
# read once is paid for again on every later turn of the run. The evidence still has to exist in full
# (report.json references it by artifactRef), but the model only needs the lines that prove the claim.
#
# Usage: capture.sh <bundle-dir> <artifact-id> [--kind K] [--head N] [--grep REGEX] [--width W] -- <command...>
#   --kind   api | logs | db | page | notes (default notes) — subfolder under <bundle>/artifacts/
#   --head   lines to print (default 30); with --grep, the cap on matching lines printed
#   --grep   print only lines matching this extended regex (plus the match count)
#   --width  max characters printed per line (default 400) — one-line JSON bodies stay readable
# For pipes or redirects, pass a shell: -- bash -c 'curl -s … | jq .'
#
# Output: `ARTIFACT: <id> · <path> · exit <rc> · <lines> lines / <bytes> bytes`, the short view, and
# `… N more lines in <path>` when truncated. The artifact is registered in <bundle>/artifacts.json
# (id, path, kind, command, exitCode, capturedAt, bytes) so report.json can cite it by id.
# Exit: the command's own exit code; 2 on a usage error or an artifact id that already exists.
set -uo pipefail

usage() { echo "usage: capture.sh <bundle-dir> <artifact-id> [--kind K] [--head N] [--grep REGEX] [--width W] -- <command...>" >&2; exit 2; }

bundle="${1:-}"; id="${2:-}"
[ -n "$bundle" ] && [ -n "$id" ] || usage
shift 2
kind="notes"; head_n=30; pattern=""; width=400
while [ $# -gt 0 ]; do
  case "$1" in
    --kind)  kind="${2:-}"; shift 2 ;;
    --head)  head_n="${2:-}"; shift 2 ;;
    --grep)  pattern="${2:-}"; shift 2 ;;
    --width) width="${2:-}"; shift 2 ;;
    --) shift; break ;;
    *) usage ;;
  esac
done
[ $# -gt 0 ] || usage
case "$kind" in api|logs|db|page|notes) ;; *) echo "capture.sh: --kind must be api|logs|db|page|notes" >&2; exit 2 ;; esac
case "$head_n$width" in *[!0-9]*) echo "capture.sh: --head/--width must be numbers" >&2; exit 2 ;; esac
case "$id" in *[!A-Za-z0-9._-]*) echo "capture.sh: artifact id may use only letters, digits, . _ -" >&2; exit 2 ;; esac
[ -d "$bundle" ] || { echo "capture.sh: no bundle dir $bundle (run qa-bundle.sh init first)" >&2; exit 2; }

index="$bundle/artifacts.json"
[ -f "$index" ] || printf '{\n  "artifacts": []\n}\n' > "$index"
if python3 -I -c 'import json,sys; a=json.load(open(sys.argv[1])); sys.exit(0 if any(x.get("id")==sys.argv[2] for x in a.get("artifacts",[])) else 1)' "$index" "$id"; then
  echo "capture.sh: artifact '$id' already exists in $index — evidence is never overwritten; use a new id (e.g. $id-r2)" >&2
  exit 2
fi

dir="$bundle/artifacts/$kind"
mkdir -p "$dir" || exit 2
out="$dir/$id.txt"
"$@" > "$out" 2>&1
rc=$?

lines="$(wc -l < "$out" | tr -d ' ')"
[ -s "$out" ] && [ -n "$(tail -c1 "$out")" ] && lines=$((lines+1))   # count a last line without newline
bytes="$(wc -c < "$out" | tr -d ' ')"

python3 -I - "$index" "$id" "$out" "$kind" "$rc" "$bytes" "$*" <<'PY' || { echo "capture.sh: could not register the artifact in $index" >&2; exit 2; }
import json, sys, os, tempfile, datetime
index, aid, path, kind, rc, size, cmd = sys.argv[1:8]
data = json.load(open(index, encoding='utf-8'))
data.setdefault('artifacts', []).append({
    'id': aid, 'path': path, 'kind': kind, 'command': cmd, 'exitCode': int(rc),
    'capturedAt': datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'), 'bytes': int(size),
})
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(index))
with os.fdopen(fd, 'w', encoding='utf-8') as f:
    json.dump(data, f, ensure_ascii=False, indent=2); f.write('\n')
os.replace(tmp, index)
PY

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
