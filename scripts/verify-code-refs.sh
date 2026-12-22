#!/usr/bin/env bash
# Checks every code reference in a text — the recon brief, an executor batch prompt — against the task's
# worktree, so a wrong path or line doesn't reach an agent that then pays to find the right one
# (PAY-1725: a batch prompt named app/Jobs/ProcessTransaction.php and app/Services/CascadeSwitcher.php;
# they live in app/Listeners/ and app/Services/AutoCascading/).
#
# A reference is `<path>.<ext>:<line>` or `<path>.<ext>:<line>-<line>`. A path with a directory must
# exist under the worktree (or, for untracked dirs such as vendor/ and node_modules/, under the repo);
# a bare file name must match at least one file of that name. The line(s) must be inside the file.
#
# Usage: verify-code-refs.sh <text-file> <worktree-dir> [repo-dir]
# Exit: 0 = PATHS-OK · 1 = a reference is wrong (listed) · 2 = usage
set -uo pipefail

brief="${1:-}"; wt="${2:-}"; repo="${3:-${2:-}}"
[ -n "$brief" ] && [ -n "$wt" ] || { echo "usage: verify-code-refs.sh <text-file> <worktree-dir> [repo-dir]" >&2; exit 2; }
[ -f "$brief" ] || { echo "PATHS-FAIL: no file at $brief"; exit 1; }
[ -d "$wt" ] || { echo "PATHS-FAIL: no worktree at $wt"; exit 1; }

python3 - "$brief" "$wt" "$repo" <<'PY'
import os, re, sys
brief, wt, repo = sys.argv[1], sys.argv[2], sys.argv[3]
roots = [wt] + ([repo] if os.path.abspath(repo) != os.path.abspath(wt) else [])
by_name = {}
def index():
    if by_name:
        return
    for root in roots:
        for d, dirs, files in os.walk(root):
            dirs[:] = [x for x in dirs if x not in (".git",)]
            for f in files:
                by_name.setdefault(f, []).append(os.path.join(d, f))
def lines(path):
    return sum(1 for _ in open(path, encoding="utf-8", errors="replace"))
text = open(brief, encoding="utf-8", errors="replace").read()
ref = re.compile(r"(?<![\w/.-])((?:[\w.-]+/)*[\w.-]+\.(?:php|py|js|jsx|ts|tsx|go|rb|java|kt|cs|vue|sql|yml|yaml|json|blade\.php)):(\d+)(?:-(\d+))?")
bad, seen = [], set()
for m in ref.finditer(text):
    path, a, b = m.group(1), int(m.group(2)), int(m.group(3) or m.group(2))
    key = (path, a, b)
    if key in seen:
        continue
    seen.add(key)
    label = f"{path}:{a}{'-'+str(b) if b != a else ''}"
    if "/" in path:
        cands = [os.path.join(r, path) for r in roots if os.path.isfile(os.path.join(r, path))]
    else:
        index()
        cands = by_name.get(path, [])
    if not cands:
        bad.append(f"{label} — no such file in the worktree")
        continue
    sizes = [lines(c) for c in cands]
    if a < 1 or b < a or not any(b <= n for n in sizes):
        bad.append(f"{label} — file has {max(sizes)} lines")
if bad:
    for line in bad:
        print("BAD-REF: " + line)
    print(f"PATHS-FAIL: {len(bad)} of {len(seen)} code reference(s) don't resolve — fix them before the text reaches an agent")
    sys.exit(1)
print(f"PATHS-OK: {len(seen)} code reference(s) resolve in the worktree")
PY
