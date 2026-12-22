#!/usr/bin/env bash
# Self-contained tests for qa-knowledge.sh (per-component failure-mode profiles).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
QK="$SCRIPT_DIR/qa-knowledge.sh"
pass=0; fail=0
ok()  { echo "ok   - $1"; pass=$((pass+1)); }
bad() { echo "FAIL - $1"; echo "       $2"; fail=$((fail+1)); }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
f="$tmp/qa-knowledge.md"

# list on missing -> NONE
[ "$($QK list "$f")" = "NONE" ] && ok "list missing -> NONE" || bad "list missing" "$($QK list "$f")"

# add two rows
$QK add "$f" "Wallet" "concurrency / in-the-window" "state-transition all-transitions" 3 "PAY-ESC-01" >/dev/null
$QK add "$f" "Nova lens" "null render 500" "boundary (null!=0)" 2 "PAY-1-BUG-02" >/dev/null
rows="$($QK list "$f")"
[ "$(printf '%s\n' "$rows" | grep -c .)" = "2" ] && ok "two rows stored" || bad "row count" "$rows"
printf '%s\n' "$rows" | grep -q 'Wallet.*concurrency.*state-transition' && ok "row content intact" || bad "content" "$rows"

# match on component keyword
m="$($QK match "$f" wallet)"
printf '%s\n' "$m" | grep -q 'Wallet' && ok "match 'wallet' finds Wallet row" || bad "match wallet" "$m"
printf '%s\n' "$m" | grep -q 'Nova' && bad "match should not include Nova" "$m" || ok "match 'wallet' excludes Nova"

# match is component-only: a keyword that only appears in the risk/technique column must NOT match
mb="$($QK match "$f" boundary)"
[ "$mb" = "NONE" ] && ok "keyword only in technique col -> no component match (NONE)" || bad "col-scope" "$mb"

# multi-keyword
mm="$($QK match "$f" wallet nova)"
[ "$(printf '%s\n' "$mm" | grep -c .)" = "2" ] && ok "multi-keyword matches both components" || bad "multi" "$mm"

# no match -> NONE
[ "$($QK match "$f" doesnotexist)" = "NONE" ] && ok "no match -> NONE" || bad "nomatch" "$($QK match "$f" doesnotexist)"

# pipe sanitization: a value with | stays one row
$QK add "$f" "Auth|Session" "token desync" "decision-table" 1 "x" >/dev/null
[ "$(printf '%s\n' "$($QK list "$f")" | grep -c .)" = "3" ] && ok "pipe in value stays one row" || bad "pipe" "$($QK list "$f")"


# --- --paths + match-surfaces ---
k2="$tmp/kb2.md"
bash "$QK" add "$k2" "Withdrawal cascade" "double payout" "state-transition" 30 "PAY-1664" --paths 'CascadeSwitcher, AutoCascading' >/dev/null
bash "$QK" add "$k2" "Limits cache" "stale limit" "burst" 9 "PAY-1730" --paths 'LimitRule, LimitsCache' >/dev/null
case "$(cat "$k2")" in *"| CascadeSwitcher, AutoCascading |"*) echo "ok   - --paths stored in the Code paths column"; pass=$((pass+1));; *) echo "FAIL - --paths stored"; fail=$((fail+1));; esac
printf '%s\n' 'app/Services/AutoCascading/CascadeSwitcher.php' > "$tmp/s.txt"
out="$(bash "$QK" match-surfaces "$k2" "$tmp/s.txt")"
case "$out" in *"Withdrawal cascade"*) case "$out" in *"Limits cache"*) echo "FAIL - match-surfaces picks only matching rows"; fail=$((fail+1));; *) echo "ok   - match-surfaces picks only matching rows"; pass=$((pass+1));; esac;; *) echo "FAIL - match-surfaces finds the cascade row"; fail=$((fail+1));; esac
printf '%s\n' 'README.md' > "$tmp/s2.txt"
[ "$(bash "$QK" match-surfaces "$k2" "$tmp/s2.txt")" = "NONE" ] && { echo "ok   - match-surfaces -> NONE when nothing matches"; pass=$((pass+1)); } || { echo "FAIL - match-surfaces NONE"; fail=$((fail+1)); }

echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
