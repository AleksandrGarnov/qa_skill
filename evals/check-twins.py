#!/usr/bin/env python3
"""Twin-list check for evals/check-structure.sh.

One vocabulary is stated in several files (evidence types, the runtime subset, blocked reasons). When one
copy changes and another doesn't, the model is taught two contracts. Prints one line per drift; no output = OK.
Usage: python3 -I evals/check-twins.py <repo-root>
"""
import os, re, sys
root = sys.argv[1]
skill = os.path.join(root, "skills/test-iteration/SKILL.md")
gate = open(os.path.join(root, "scripts/verify-evidence.sh"), encoding="utf-8").read()
BT = chr(96)
tok = r'[a-z][a-z:-]*'
# canonical full evidence vocabulary = the step-8 "evidence type" line
canon_line = next(l for l in open(skill, encoding="utf-8") if l.lstrip().startswith("- **evidence type**"))
canon = set(re.findall(BT + '(' + tok + ')' + BT, canon_line.split("(")[0]))
runtime = set(re.findall(r"'([a-z-]+)'", re.search(r"runtime_evidence = \{([^}]*)\}", gate).group(1)))
runtime_aliases = runtime | {"api"}   # prose shorthand for api-response
lists = re.compile(BT + '?' + tok + BT + r'?(?:\s*/\s*' + BT + '?' + tok + BT + '?){1,}')
for d, _, files in os.walk(os.path.join(root, "skills")):
    for f in files:
        if not f.endswith(".md"):
            continue
        p = os.path.join(d, f)
        for i, line in enumerate(open(p, encoding="utf-8"), 1):
            for m in lists.finditer(line):
                toks = set(t.strip(BT + " ") for t in re.split(r'\s*/\s*', m.group(0)))
                where = f"{os.path.relpath(p, root)}:{i}"
                ticked = m.group(0).count(BT) == 2 * len(toks)   # every item is a `code` token
                if "unit:integration" in toks and toks != canon:
                    print(f"{where}: evidence vocabulary {sorted(toks)} != step-8 canon {sorted(canon)}")
                elif ticked and "log" in toks and "code-read" not in toks and not toks <= runtime_aliases:
                    print(f"{where}: runtime evidence list {sorted(toks)} has a type the gate doesn't accept {sorted(runtime)}")
# blocked reasons: the gate's closed set must be the set the prose teaches
reasons = set(re.findall(r"'([a-z-]+)'", re.search(r"BLOCKED_REASONS = \{([^}]*)\}", gate).group(1)))
text = open(skill, encoding="utf-8").read()
for r in sorted(reasons):
    if BT + r + BT not in text:
        print(f"skills/test-iteration/SKILL.md: blocked reason {r!r} (verify-evidence.sh) is never explained")
