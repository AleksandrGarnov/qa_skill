#!/usr/bin/env bash
# Does the run's login really work? One protected, read-only endpoint is called twice — without
# credentials and with them. Only "refused, then allowed" proves the credentials do anything.
# Without this, a dead token turns every "must be refused" item green for the wrong reason.
#
# Usage:
#   auth-probe.sh <bundle-dir> --role <role> --round R1 --url <protected-url>
#       (--header-env VAR | --cookie-file FILE) [--stand-header-env VAR] [--expect REGEX]
#       [--method GET|POST --data BODY] [--phase start|end]
#   auth-probe.sh <bundle-dir> --role <role> --round R1 [--phase start|end]
#       --observed-anonymous "<what a logged-out visitor got>" --observed-authorized "<what the login got>"
#
#   --header-env VAR        exported variable holding the whole header line ("Authorization: Bearer …")
#   --stand-header-env VAR  a header the stand itself needs (its basic auth / access proxy) — sent both times
#   --expect REGEX          text only a logged-in answer contains; needed when the app answers 200 to everyone
#   --observed-*            UI-only logins: what the browser showed in each state
#   --phase end             repeat after the last item with the SAME credentials, no fresh login
#
# Secrets: header values reach curl through stdin, never argv; no response body, header or query
# string is printed or recorded — only the status codes.
#
# Output / exit: AUTH-OK 0 · AUTH-FAIL 1 (login refused) · AUTH-OPEN 2 (anonymous gets the same access:
# a finding, or the wrong endpoint for a probe) · AUTH-UNREACHABLE 3 · usage 4. Every outcome is recorded.
set -uo pipefail

usage() { echo "usage: auth-probe.sh <bundle-dir> --role R --round R1 [--phase start|end] (--url URL (--header-env VAR | --cookie-file F) [--stand-header-env VAR] [--expect RE] [--method M --data D] | --observed-anonymous T --observed-authorized T)" >&2; exit 4; }
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

bundle="${1:-}"; [ -d "$bundle" ] || usage
shift
role=""; round=""; phase="start"; url=""; header_env=""; cookie=""; stand_env=""; expect=""
method="GET"; data=""; obs_anon=""; obs_auth=""
while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || usage
  case "$1" in
    --role) role="$2" ;; --round) round="$2" ;; --phase) phase="$2" ;; --url) url="$2" ;;
    --header-env) header_env="$2" ;; --cookie-file) cookie="$2" ;; --stand-header-env) stand_env="$2" ;;
    --expect) expect="$2" ;; --method) method="$2" ;; --data) data="$2" ;;
    --observed-anonymous) obs_anon="$2" ;; --observed-authorized) obs_auth="$2" ;;
    *) usage ;;
  esac
  shift 2
done
[ -n "$role" ] && [ -n "$round" ] || usage
case "$phase" in start|end) ;; *) usage ;; esac
case "$method" in GET|POST) ;; *) usage ;; esac

# finish <status> <anonymous> <authorized> <source> <exit code>
finish() {
  "$here/stand-record.sh" "$bundle" auth "role=$role" "round=$round" "phase=$phase" "status=$1" \
    "anonymous=$2" "authorized=$3" "source=$4" || exit 4
  exit "$5"
}

if [ -z "$url" ]; then
  [ -n "$obs_anon" ] && [ -n "$obs_auth" ] || usage
  if [ "$obs_anon" = "$obs_auth" ]; then
    echo "AUTH-OPEN: logged out and logged in show the same thing — the probe proves nothing"
    finish open "$obs_anon" "$obs_auth" "observed in the UI" 2
  fi
  echo "AUTH-OK: role $role ($phase) — logged out: $obs_anon · logged in: $obs_auth"
  finish ok "$obs_anon" "$obs_auth" "observed in the UI" 0
fi

[ -n "$header_env" ] || [ -n "$cookie" ] || usage
[ -z "$cookie" ] || [ -r "$cookie" ] || { echo "auth-probe.sh: cannot read the cookie file" >&2; exit 4; }

# header_line <VAR> — one curl-config line; the value never appears in argv or output
header_line() {
  local v
  case "$1" in ''|[0-9]*|*[!A-Za-z0-9_]*) echo "auth-probe.sh: bad variable name" >&2; return 1 ;; esac
  v="$(printenv "$1")" || { echo "auth-probe.sh: $1 is not exported" >&2; return 1; }
  case "$v" in
    ''|*$'\n'*) echo "auth-probe.sh: $1 is empty or has several lines" >&2; return 1 ;;
    *:*) ;;
    *) echo "auth-probe.sh: $1 must hold the whole header line (Name: value)" >&2; return 1 ;;
  esac
  v="${v//\\/\\\\}"; v="${v//\"/\\\"}"
  printf 'header = "%s"\n' "$v"
}
stand_cfg=""; auth_cfg=""
if [ -n "$stand_env" ]; then stand_cfg="$(header_line "$stand_env")" || exit 4; fi
if [ -n "$header_env" ]; then auth_cfg="$(header_line "$header_env")" || exit 4; fi

body="$(mktemp)"; trap 'rm -f "$body"' EXIT
# call <config> [cookie-file] -> "<status> <1 if the body matches --expect>"
call() {
  local code match=0
  set -- "$1" "${2:-}"
  local args=(-sS --max-time 20 -o "$body" -w '%{http_code}' -X "$method" -K -)
  [ -z "$data" ] || args+=(-H 'Content-Type: application/json' --data-raw "$data")
  [ -z "$2" ] || args+=(-b "$2")
  : > "$body"
  code="$(printf '%s\n' "$1" | curl "${args[@]}" "$url" 2>/dev/null)" || code="000"
  if [ -n "$expect" ] && grep -qE -- "$expect" "$body"; then match=1; fi
  echo "$code $match"
}
read -r anon anon_match <<< "$(call "$stand_cfg")"
read -r auth auth_match <<< "$(call "$stand_cfg
$auth_cfg" "$cookie")"
src="$method ${url%%\?*}"

if [ "$anon" = "000" ] || [ "$auth" = "000" ]; then
  echo "AUTH-UNREACHABLE: ${url%%\?*}"; finish unreachable "$anon" "$auth" "$src" 3
fi
allowed() { case "$1" in 2??) [ -z "$expect" ] || [ "$2" = 1 ] ;; *) false ;; esac; }
if ! allowed "$auth" "$auth_match"; then
  echo "AUTH-FAIL: role $role — with credentials: HTTP $auth${expect:+, expected text $([ "$auth_match" = 1 ] && echo found || echo not found)} — fix the login before running any item"
  finish fail "$anon" "$auth" "$src" 1
fi
if allowed "$anon" "$anon_match"; then
  echo "AUTH-OPEN: anonymous gets HTTP $anon too — a finding, or pick a protected endpoint / add --expect"
  finish open "$anon" "$auth" "$src" 2
fi
case "$anon" in
  5??|429) echo "AUTH-UNREACHABLE: anonymous call got HTTP $anon — an error, not a refusal"; finish unreachable "$anon" "$auth" "$src" 3 ;;
esac
echo "AUTH-OK: role $role ($phase) — anonymous HTTP $anon, with credentials HTTP $auth"
finish ok "$anon" "$auth" "$src" 0
