#!/usr/bin/env bash
# Self-contained tests for doc-files.sh and the scripts that search through it.
set -uo pipefail
D="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; pass=0; fail=0
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
eq() { if [ "$2" = "$3" ]; then echo "ok   - $1"; pass=$((pass+1)); else echo "FAIL - $1"; echo "       want: [$2]"; echo "       got:  [$3]"; fail=$((fail+1)); fi; }

d="$tmp/my docs"; r="$d/runs/shop-1/shop-1-r1"; mkdir -p "$r/artifacts/logs" "$d/reports"
list() { bash "$D/doc-files.sh" "$1" | tr '\0' '\n' | sed "s|^$d/||" | sort | tr '\n' ' '; }
eq "empty folder -> nothing" "" "$(list "$d")"
eq "nothing to search -> grep doesn't wait for input" "" "$(bash "$D/qa-harvest.sh" bugs "$d" < /dev/null)"
bug() { printf '# Test Report\n**Verdict:** NO-GO\n## Found bugs\n### [Cart] %s\n- **Severity:** major\n' "$1"; }
bug real > "$r/report.md"; bug "saved copy" > "$r/artifacts/logs/report.md"; bug "script" > "$r/probe.php"; bug older > "$d/reports/old.txt"
eq "documents only: a run's Markdown, everything elsewhere" "reports/old.txt runs/shop-1/shop-1-r1/report.md " "$(list "$d")"
eq "trailing slash" "2" "$(bash "$D/doc-files.sh" "$d/" | tr '\0' '\n' | grep -c .)"
bash "$D/doc-files.sh" "$d/none" 2>/dev/null; eq "missing folder -> 1" "1" "$?"
eq "harvest reads bugs from documents only" "older real" "$(bash "$D/qa-harvest.sh" bugs "$d" | cut -f4 | sed 's/\[Cart\] //' | sort | tr '\n' ' ' | sed 's/ $//')"
eq "harvest verdicts" "2" "$(bash "$D/qa-harvest.sh" verdicts "$d" | grep -c NO-GO)"
eq "learned-checks scan too" "2" "$(bash "$D/learned-checks.sh" scan "$d" | grep -c Cart)"
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
