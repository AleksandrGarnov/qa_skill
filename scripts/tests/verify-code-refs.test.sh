#!/usr/bin/env bash
# Self-contained tests for verify-code-refs.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VR="$SCRIPT_DIR/verify-code-refs.sh"
pass=0; fail=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then echo "ok   - $desc"; pass=$((pass+1))
  else echo "FAIL - $desc"; echo "       expected: [$expected]"; echo "       actual:   [$actual]"; fail=$((fail+1)); fi
}
assert_contains() {
  local desc="$1" needle="$2" hay="$3"
  case "$hay" in *"$needle"*) echo "ok   - $desc"; pass=$((pass+1));;
    *) echo "FAIL - $desc"; echo "       expected to contain: [$needle]"; echo "       in: [$hay]"; fail=$((fail+1));; esac
}

tmp="$(mktemp -d)"; wt="$tmp/wt"; mkdir -p "$wt/app/Listeners"
seq 1 40 > "$wt/app/Listeners/ProcessTransaction.php"

printf '## Flows\n- route -> `app/Listeners/ProcessTransaction.php:12-30` -> done; see also app/Listeners/ProcessTransaction.php:40\n' > "$tmp/good.md"
out="$(bash "$VR" "$tmp/good.md" "$wt")"; rc=$?
assert_eq "valid refs -> exit 0" "0" "$rc"
assert_contains "valid refs -> PATHS-OK with count" "PATHS-OK: 2" "$out"

printf -- '- app/Services/ProcessTransaction.php:12\n- app/Listeners/ProcessTransaction.php:35-55\n' > "$tmp/bad.md"
out="$(bash "$VR" "$tmp/bad.md" "$wt")"; rc=$?
assert_eq "wrong refs -> exit 1" "1" "$rc"
assert_contains "missing file reported" "app/Services/ProcessTransaction.php:12 — no such file" "$out"
assert_contains "line past the end reported" "app/Listeners/ProcessTransaction.php:35-55 — file has 40 lines" "$out"

printf 'no code references here, only App\\Models and a URL https://x.y/a.php\n' > "$tmp/none.md"
out="$(bash "$VR" "$tmp/none.md" "$wt")"; rc=$?
assert_eq "no refs -> exit 0" "0" "$rc"

# bare file names and vendor/ (untracked, only in the main repo) resolve too
repo="$tmp/repo"; mkdir -p "$repo/vendor/laravel/nova/src/Http/Requests"; seq 1 200 > "$repo/vendor/laravel/nova/src/Http/Requests/ActionRequest.php"
printf -- '- ProcessTransaction.php:20\n- vendor/laravel/nova/src/Http/Requests/ActionRequest.php:163-164\n- ActionRequest.php:41\n' > "$tmp/bare.md"
out="$(bash "$VR" "$tmp/bare.md" "$wt" "$repo")"; rc=$?
assert_eq "bare names + vendor in repo -> exit 0" "0" "$rc"
printf -- '- Nope.php:3\n' > "$tmp/bare_bad.md"
out="$(bash "$VR" "$tmp/bare_bad.md" "$wt" "$repo")"; rc=$?
assert_eq "unknown bare name -> exit 1" "1" "$rc"

bash "$VR" >/dev/null 2>&1; assert_eq "no args -> exit 2" "2" "$?"
bash "$VR" "$tmp/nope.md" "$wt" >/dev/null 2>&1; assert_eq "missing brief -> exit 1" "1" "$?"

rm -rf "$tmp"
echo "---"; echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
