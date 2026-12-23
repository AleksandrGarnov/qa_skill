#!/usr/bin/env bash
# Self-contained tests for auth-probe.sh against a local HTTP server.
set -uo pipefail
S="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/auth-probe.sh"
pass=0; fail=0
assert_eq() { if [ "$2" = "$3" ]; then echo "ok   - $1"; pass=$((pass+1)); else echo "FAIL - $1 (expected [$2], got [$3])"; fail=$((fail+1)); fi; }
tmp="$(mktemp -d)"
cat > "$tmp/srv.py" <<'PY'
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        ok = self.headers.get('Authorization') == 'Bearer s3cr"et\\x' or 'sid=good' in (self.headers.get('Cookie') or '')
        p = self.path.split('?')[0]
        code, body = {'/me': (200 if ok else 401, 'me'), '/open': (200, 'hi'), '/down': (503 if not ok else 200, 'x'),
                      '/login302': (200 if ok else 302, 'x'), '/soft': (200, 'balance' if ok else 'please log in'),
                      '/front': ((200 if ok else 401) if self.headers.get('X-Stand') == 'in' else 403, 'x')}[p]
        self.send_response(code); self.end_headers(); self.wfile.write(body.encode())
    def do_POST(self):
        self.rfile.read(int(self.headers.get('Content-Length') or 0)); self.do_GET()
    def log_message(self, *a): pass
s = http.server.HTTPServer(('127.0.0.1', 0), H)
open(sys.argv[1], 'w').write(str(s.server_port)); s.serve_forever()
PY
python3 -I "$tmp/srv.py" "$tmp/port" & srv=$!
trap 'kill "$srv" 2>/dev/null; wait "$srv" 2>/dev/null; rm -rf "$tmp"' EXIT
for _ in $(seq 1 100); do [ -s "$tmp/port" ] && break; sleep 0.1; done
base="http://127.0.0.1:$(cat "$tmp/port")"
export GOOD='Authorization: Bearer s3cr"et\x' DEAD='Authorization: Bearer old' STAND='X-Stand: in' BARE='tokenonly'
b="$tmp/bundle"; mkdir -p "$b"
run() { out="$(bash "$S" "$b" --role customer --round R1 "$@" 2>&1)"; rc=$?; }
last() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["auth"][-1][sys.argv[2]])' "$b/gates/stand.json" "$1"; }

run --url "$base/me?token=QUERYSECRET" --header-env GOOD; assert_eq "refused then allowed -> AUTH-OK" 0 "$rc"
assert_eq "record carries both codes" "401/200/ok" "$(last anonymous)/$(last authorized)/$(last status)"
assert_eq "no secret in output or record" 0 "$( { echo "$out"; cat "$b/gates/stand.json"; } | grep -cE 's3cr|QUERYSECRET')"
run --url "$base/me" --header-env DEAD; assert_eq "dead token -> AUTH-FAIL" 1 "$rc"
assert_eq "failure is recorded" fail "$(last status)"
run --url "$base/open" --header-env GOOD; assert_eq "open endpoint -> AUTH-OPEN" 2 "$rc"
run --url "$base/login302" --header-env GOOD; assert_eq "redirect to login counts as refused" 0 "$rc"
run --url "$base/down" --header-env GOOD; assert_eq "5xx for anonymous is not a refusal" 3 "$rc"
run --url "$base/soft" --header-env GOOD; assert_eq "200 for everyone without --expect -> AUTH-OPEN" 2 "$rc"
run --url "$base/soft" --header-env GOOD --expect balance; assert_eq "200 for everyone with --expect -> AUTH-OK" 0 "$rc"
run --url "$base/soft" --header-env DEAD --expect balance; assert_eq "expected text missing -> AUTH-FAIL" 1 "$rc"
run --url "$base/front" --header-env GOOD --stand-header-env STAND; assert_eq "stand behind its own auth -> anonymous 401, not 403" "0/401" "$rc/$(last anonymous)"
printf '127.0.0.1\tFALSE\t/\tFALSE\t0\tsid\tgood\n' > "$tmp/jar"
run --url "$base/me" --cookie-file "$tmp/jar"; assert_eq "cookie session -> AUTH-OK" 0 "$rc"
run --url "$base/me" --header-env GOOD --method POST --data '{"q":1}'; assert_eq "POST probe (GraphQL) -> AUTH-OK" 0 "$rc"
run --url "http://127.0.0.1:1/me" --header-env GOOD; assert_eq "nothing listening -> AUTH-UNREACHABLE" 3 "$rc"
run --observed-anonymous "login page" --observed-authorized "profile of QA user" --phase end; assert_eq "UI login -> AUTH-OK at phase end" "0/end" "$rc/$(last phase)"
run --observed-anonymous same --observed-authorized same; assert_eq "UI: both states equal -> AUTH-OPEN" 2 "$rc"
run --url "$base/me" --header-env NOT_SET_VAR; assert_eq "variable not exported -> usage" 4 "$rc"
run --url "$base/me" --header-env BARE; assert_eq "value without a header name -> usage" 4 "$rc"
assert_eq "the bad value is not echoed" 0 "$(echo "$out" | grep -c tokenonly)"
run --url "$base/me"; assert_eq "no credentials given -> usage" 4 "$rc"
echo "---"; echo "passed: $pass, failed: $fail"; [ "$fail" -eq 0 ]
