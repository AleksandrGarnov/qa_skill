#!/usr/bin/env bash
# Self-contained tests for stand-record.sh (append-only record of build / login checks).
set -uo pipefail
S="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/stand-record.sh"
pass=0; fail=0
assert_eq() { if [ "$2" = "$3" ]; then echo "ok   - $1"; pass=$((pass+1)); else echo "FAIL - $1 (expected [$2], got [$3])"; fail=$((fail+1)); fi; }
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

bash "$S" "$tmp" deploy service=app 'source=a=b "quoted"' >/dev/null; assert_eq "first record -> exit 0" 0 "$?"
bash "$S" "$tmp" deploy service=app status=ok; bash "$S" "$tmp" auth role=admin
j() { python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$tmp/gates/stand.json" "$1"; }
assert_eq "records are appended by kind" "2 1" "$(j 'str(len(d["deploy"]))+" "+str(len(d["auth"]))')"
assert_eq "values keep '=' and quotes" 'a=b "quoted"' "$(j 'd["deploy"][0]["source"]')"
assert_eq "every record is timestamped" "True" "$(j 'all(r["checkedAt"].endswith("Z") for r in d["deploy"]+d["auth"])')"
bash "$S" "$tmp" other a=b 2>/dev/null; assert_eq "unknown kind -> exit 2" 2 "$?"
bash "$S" "$tmp/nope" auth a=b 2>/dev/null; assert_eq "no bundle -> exit 2" 2 "$?"
echo '{broken' > "$tmp/gates/stand.json"
bash "$S" "$tmp" auth a=b 2>/dev/null; assert_eq "broken file -> exit 2" 2 "$?"
assert_eq "broken file is not overwritten" "{broken" "$(cat "$tmp/gates/stand.json")"
# broken UTF-8 in a value doesn't lose the record
mkdir -p "$tmp/bad"; bash "$S" "$tmp/bad" auth "source=$(printf 'caf\303')" 2>/dev/null; assert_eq "broken UTF-8 -> recorded" 0 "$?"
assert_eq "… and readable" "caf?" "$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["auth"][0]["source"])' "$tmp/bad/gates/stand.json")"
# parallel calls: nothing is lost
mkdir -p "$tmp/par"; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do bash "$S" "$tmp/par" auth role=r$i & done; wait
assert_eq "12 parallel records are all kept" "12" "$(python3 -I -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["auth"]))' "$tmp/par/gates/stand.json")"
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
