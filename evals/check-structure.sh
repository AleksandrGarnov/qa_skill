#!/usr/bin/env bash
# evals/check-structure.sh — FREE structural checks for the plugin. No model calls, no tokens.
#
# Safe to run on every push (CI runs it). Catches the things that ship a silently-degraded skill:
#   - a markdown link inside skills/ that points at a .md file which doesn't exist,
#   - an orphan reference: a file under skills/*/references/ that nothing (skill, script, README)
#     mentions — guidance the model can never be pointed at,
#   - an eval scenario that isn't fully wired (SCENARIO.md + prompt.txt + check.sh + non-empty fixture/).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
ok()  { printf '  \033[32m✓\033[0m %s\n' "$*"; }
bad() { printf '  \033[31m✗\033[0m %s\n' "$*"; fail=1; }

echo "▶ markdown links inside skills/ resolve"
broken="$(python3 -I - "$ROOT" <<'PY'
import os, re, sys
root = sys.argv[1]
link = re.compile(r'\]\(([^)#\s]+\.md)(?:#[^)]*)?\)')
for d, _, files in os.walk(os.path.join(root, "skills")):
    for f in files:
        if not f.endswith(".md"):
            continue
        path = os.path.join(d, f)
        for target in link.findall(open(path, encoding="utf-8").read()):
            if "://" in target:
                continue
            if not os.path.exists(os.path.normpath(os.path.join(d, target))):
                print(f"{os.path.relpath(path, root)} -> {target}")
PY
)"
if [ -z "$broken" ]; then ok "all relative .md links resolve"
else while IFS= read -r l; do bad "broken link: $l"; done <<< "$broken"; fi

echo "▶ no orphan reference files"
while IFS= read -r f; do
  base="$(basename "$f")"
  if grep -rlF --include='*.md' --include='*.sh' "$base" "$ROOT/skills" "$ROOT/scripts" "$ROOT/README.md" \
       | grep -vxF "$f" | grep -q .; then
    ok "${f#"$ROOT"/} is referenced"
  else
    bad "${f#"$ROOT"/} is an orphan — no skill, script, or README mentions it"
  fi
done < <(find "$ROOT/skills" -path '*/references/*' -name '*.md' | LC_ALL=C sort)

echo "▶ every script a skill names exists"
missing_scripts=""
for n in $(grep -rhoE '[A-Za-z0-9_.-]+\.sh' "$ROOT/skills" | sed 's#.*/##' | LC_ALL=C sort -u); do
  [ -f "$ROOT/scripts/$n" ] || [ -f "$ROOT/$n" ] || missing_scripts="$missing_scripts $n"
done
if [ -z "$missing_scripts" ]; then ok "all named scripts exist"
else for n in $missing_scripts; do bad "a skill names $n but it doesn't exist"; done; fi

echo "▶ every agent a skill names is shipped and bounded"
agent_issues="$(python3 -I - "$ROOT" <<'PY'
import os, re, sys
root = sys.argv[1]
agents_dir = os.path.join(root, "agents")
shipped = {}
for f in sorted(os.listdir(agents_dir)) if os.path.isdir(agents_dir) else []:
    if not f.endswith(".md"):
        continue
    text = open(os.path.join(agents_dir, f), encoding="utf-8").read()
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    if not m:
        print(f"agents/{f}: no frontmatter"); continue
    fm = dict(re.findall(r"^([A-Za-z]+):\s*(.*)$", m.group(1), re.M))
    name = fm.get("name", "")
    if name != f[:-3]:
        print(f"agents/{f}: name '{name}' doesn't match the file name")
    if not fm.get("description"):
        print(f"agents/{f}: no description")
    if not re.fullmatch(r"[1-9][0-9]*", fm.get("maxTurns", "")):
        print(f"agents/{f}: maxTurns missing or not a positive integer — an uncapped agent is what this file exists to prevent")
    if "model" in fm and fm["model"] not in ("sonnet", "opus", "haiku", "fable", "inherit") and not fm["model"].startswith("claude-"):
        print(f"agents/{f}: unknown model '{fm['model']}'")
    shipped[name] = f
for d, _, files in os.walk(os.path.join(root, "skills")):
    for f in files:
        if f.endswith(".md"):
            for n in sorted(set(re.findall(r"qa-skill:(qa-[a-z-]+)", open(os.path.join(d, f), encoding="utf-8").read()))):
                if n not in shipped:
                    print(f"{os.path.relpath(os.path.join(d, f), root)} names agent qa-skill:{n}, but agents/{n}.md doesn't exist")
PY
)"
if [ -z "$agent_issues" ]; then ok "agents named by skills exist, frontmatter names match, every agent has a turn cap"
else while IFS= read -r l; do bad "$l"; done <<< "$agent_issues"; fi

echo "▶ twin lists agree (one vocabulary, stated in several files)"
twins="$(python3 -I "$ROOT/evals/check-twins.py" "$ROOT")"
if [ -z "$twins" ]; then ok "evidence vocabulary, runtime set and blocked reasons agree across skills and gates"
else while IFS= read -r l; do bad "twin drift: $l"; done <<< "$twins"; fi

echo "▶ eval scenarios are fully wired"
for dir in "$ROOT"/evals/[0-9]*/; do
  [ -d "$dir" ] || continue
  name="$(basename "$dir")"
  missing=""
  for f in SCENARIO.md prompt.txt check.sh; do [ -f "$dir/$f" ] || missing="$missing $f"; done
  [ -n "$(find "$dir/fixture" -type f 2>/dev/null | head -1)" ] || missing="$missing fixture/"
  if [ -z "$missing" ]; then ok "$name"; else bad "$name: missing$missing"; fi
done

echo
if [ "$fail" -eq 0 ]; then echo "STRUCTURE-OK"; else echo "STRUCTURE-FAILED"; fi
exit "$fail"
