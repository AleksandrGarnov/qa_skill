#!/usr/bin/env bash
# Self-contained tests for verify-history.sh (past bugs answered, previous round's items carried over).
set -uo pipefail
D="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; pass=0; fail=0
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT; unset CLAUDE_PROJECT_DIR
eq() { if [ "$2" = "$3" ]; then echo "ok   - $1"; pass=$((pass+1)); else echo "FAIL - $1"; echo "       want: [$2]"; echo "       got:  [$3]"; fail=$((fail+1)); fi; }
docs="$tmp/p/.claude/docs"; mkdir -p "$docs"; st="$tmp/p/.claude/qa-runs/shop-2.json"
init() { bash "$D/qa-bundle.sh" init "$docs" "$1" "$2" feature/x | sed -n 's/^BUNDLE-DIR: //p'; }
chk() { out="$(bash "$D/verify-history.sh" "$st" 2>&1)"; echo $?; }
man() { # <bundle> <extra text> <item ids...>
  local b="$1" extra="$2"; shift 2
  { printf '# Checklist\n## Learned risks\n%b\n## Items\n| ID | Check |\n|---|---|\n' "$extra"; for i in "$@"; do printf '| %s | check %s |\n' "${i%%=*}" "${i#*=}"; done; echo '## Exit criteria'; } > "$b/manifest.md"
  { printf '{"items":['; s=""; for i in "$@"; do printf '%s{"id":"%s"}' "$s" "${i%%=*}"; s=,; done; echo ']}'; } > "$b/manifest.json"; }
bug() { printf '| %s | Cart | total is stale | %s | %s | app/Cart\\.php | 2026-01-01 |\n' "$1" "$2" "$3" >> "$docs/found-bugs.md"; }

b="$(init SHOP-2 shop-2-r1)"; echo 'app/Cart.php::total' > "$b/surfaces.txt"; man "$b" "" 1 2 3
eq "init declares the gate" "$b/gates/history.json" "$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1]))["history"])' "$st")"
eq "no store, first round -> OK" "0" "$(chk)"
bug 1 major SHOP-1-BUG-01; bug 2 minor shop-1:BUG-02; bug 3 major SHOP-2-BUG-09; bug 9 trivial SHOP-1-BUG-05
eq "a matching past bug nobody answered -> red" "1" "$(chk)"
chk >/dev/null; eq "both are named; this task's own and a trivial one aren't" "2" "$(grep -c '^FAIL: past bug' <<< "$out")"
man "$b" "shop-1:BUG-02 — N/A: that branch is gone" 1 "2=repeats SHOP-1-BUG-01" 3
eq "an item and a reasoned N/A answer them" "0" "$(chk)"
man "$b" "shop-1:BUG-02 — N/A:" 1 "2=repeats SHOP-1-BUG-01" 3
eq "N/A without a reason doesn't" "1" "$(chk)"
man "$b" "shop-1:BUG-02 — N/A: that branch is gone\nSHOP-1-BUG-01 was here" 1 2 3
eq "a mention outside the items doesn't" "1" "$(chk)"
man "$b" "shop-1:BUG-02 — N/A: that branch is gone" 1 "2=repeats SHOP-1-BUG-012" 3
eq "a longer id isn't this bug" "1" "$(chk)"
man "$b" "shop-1:BUG-02 — N/A: that branch is gone" 1 "2=repeats SHOP-1-BUG-01" 3; chk >/dev/null
bash "$D/qa-bundle.sh" state set "$st" status=approved >/dev/null; bug 4 major SHOP-7-BUG-01
eq "a bug found after the freeze doesn't turn the run red" "0" "$(chk)"
rm "$b/surfaces.txt"; eq "frozen list survives without the surfaces" "0" "$(chk)"

# --- round 2 ---
rm "$docs/found-bugs.md"; b2="$(init SHOP-2 shop-2-r2)"; man "$b2" "" 1 4
eq "round 2 dropped items on its own -> red" "1" "$(chk)"
chk >/dev/null; eq "names them" "1" "$(grep -c 'previous round (shop-2-r1) are not in this one: 2, 3 ' <<< "$out")"
man "$b2" "- dropped: 2 — merged into item 1" 1 3 4; eq "dropped with a reason" "0" "$(chk)"
man "$b2" "- dropped: 2" 1 3 4; eq "dropped without one -> red" "1" "$(chk)"
man "$b2" 're-test scope: reduced by user — "only the fixed ones"' 1; eq "the user cut the scope" "0" "$(chk)"
sleep 1; b3="$(init SHOP-2 shop-2-r3)"; man "$b3" "" 1
eq "a cut round isn't the next one's yardstick" "1" "$(chk)"
man "$b3" "" 1 2 3 9; eq "all carried over plus a new one" "0" "$(chk)"
chk >/dev/null; eq "says so" "HISTORY-OK: 0 past bug(s) answered; previous round's 3 item(s) accounted for" "$out"
bash "$D/verify-history.sh" "$tmp/nope.json" >/dev/null 2>&1; eq "missing run-state -> 2" "2" "$?"

# --- merge gate ---
man "$b3" "" 1; g="$(bash "$D/finalize-gate.sh" --check "$st" 2>&1; :)"
echo '# r' > "$b3/report.md"; echo '{}' > "$b3/report.json"; g="$(bash "$D/finalize-gate.sh" --check "$st" 2>&1)"
eq "the merge gate runs it" "1" "$(grep -c 'not green:.* HISTORY' <<< "$g")"
python3 -I -c 'import json,sys;p=sys.argv[1];s=json.load(open(p));del s["history"];json.dump(s,open(p,"w"))' "$st"
eq "a run started on an older version skips it" "0" "$(bash "$D/finalize-gate.sh" --check "$st" 2>&1 | grep -c 'HISTORY')"
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
