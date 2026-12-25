#!/usr/bin/env bash
# Append one stand check to <bundle>/gates/stand.json — the file verify-stand.sh reads.
# Called by verify-deploy.sh and auth-probe.sh, never by hand: the record is made by the check itself.
#
# Usage: stand-record.sh <bundle-dir> <deploy|auth> key=value...
# Records are append-only and get a UTC `checkedAt`. Exit: 0 written · 2 usage / unreadable file.
set -uo pipefail

bundle="${1:-}"; kind="${2:-}"
case "$kind" in deploy|auth) ;; *) echo "usage: stand-record.sh <bundle-dir> <deploy|auth> key=value..." >&2; exit 2 ;; esac
[ -d "$bundle" ] || { echo "stand-record.sh: no bundle dir $bundle (run qa-bundle.sh init first)" >&2; exit 2; }
shift 2
mkdir -p "$bundle/gates" || exit 2

python3 -I - "$bundle/gates/stand.json" "$kind" "$@" <<'PY'
import datetime, fcntl, json, os, sys, tempfile
path, kind, pairs = sys.argv[1], sys.argv[2], sys.argv[3:]
fcntl.flock(os.open(os.path.dirname(os.path.abspath(path)), os.O_RDONLY), fcntl.LOCK_EX)   # parallel calls write this file; held until exit
data = {'deploy': [], 'auth': []}
if os.path.exists(path):
    try:
        data = json.load(open(path, encoding='utf-8'))
    except ValueError as e:
        print(f'stand-record.sh: unreadable {path}: {e}', file=sys.stderr)
        raise SystemExit(2)
rec = dict(p.split('=', 1) for p in pairs)
rec['checkedAt'] = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
data.setdefault(kind, []).append(rec)
text = (json.dumps(data, ensure_ascii=False, indent=2) + '\n').encode('utf-8', 'replace')   # broken UTF-8 in a value must not lose the record
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
with os.fdopen(fd, 'wb') as f:
    f.write(text)
os.replace(tmp, path)
PY
