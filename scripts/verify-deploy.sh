#!/usr/bin/env bash
# Is THIS branch's commit the build running on staging? Run twice per round: before the first item
# (phase start) and after the last one (phase end). A redeploy in between silently splits the run
# across two builds, so the verdict would describe neither.
#
# Usage:
#   verify-deploy.sh <version-url> <expected-commit> [record options]
#       GETs a version/health endpoint and looks for the commit (first 7 characters) in the response.
#   verify-deploy.sh - <expected-commit> --build "<build id you read>" --how "<where you read it>" [record options]
#       No version endpoint: any id that changes with a deploy (git HEAD on the host, image id, asset
#       hash, container start time). At phase end it must equal the id recorded at phase start.
# Record options (needed for a QA run — verify-stand.sh reads the records):
#   --bundle <dir> --phase start|end --round R1 [--service <name>]   (--service: one per deployed service)
#   --image "<id>"   the image the service runs on (docker inspect -f '{{.Image}}' <container>). The same commit on
#       a rebuilt image is another build: new runtime version, new settings. At phase end it must equal the start's.
#
# Security: only a GET on a URL the caller supplies. Do NOT pass secrets on the command line; if the
# endpoint needs auth, read the build another way and use the `-` form.
#
# Exit codes: 0 = match, 1 = unreachable, 2 = mismatch (wrong build), 3 = usage.
set -uo pipefail

usage() { echo "usage: verify-deploy.sh <version-url>|- <expected-commit> [--build ID --how TEXT] [--image ID] [--bundle DIR --phase start|end --round R1 [--service NAME]]" >&2; exit 3; }
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

url="${1:-}"; expected="${2:-}"
[ -n "$url" ] && [ -n "$expected" ] || usage
shift 2
bundle=""; phase=""; round=""; service="app"; build=""; how=""; image=""
while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || usage
  case "$1" in
    --bundle) bundle="$2" ;; --phase) phase="$2" ;; --round) round="$2" ;;
    --service) service="$2" ;; --build) build="$2" ;; --how) how="$2" ;; --image) image="$2" ;;
    *) usage ;;
  esac
  shift 2
done
if [ -n "$bundle" ]; then
  case "$phase" in start|end) ;; *) usage ;; esac
  [ -n "$round" ] || usage
fi
if [ "$url" = "-" ]; then [ -n "$build" ] && [ -n "$how" ] || usage; fi
short="${expected:0:7}"

# finish <status> <build> <exit code>
finish() {
  if [ -n "$bundle" ]; then
    "$here/stand-record.sh" "$bundle" deploy "service=$service" "round=$round" "phase=$phase" \
      "status=$1" "build=$2" "commit=$short" "source=${how:-${url%%\?*}}" ${image:+"image=$image"} || exit 3
  fi
  exit "$3"
}

# started <field>: what the round's last OK start check of this service recorded.
started() {
  python3 -I - "$bundle/gates/stand.json" "$service" "$round" "$1" <<'PY'
import json, sys
try:
    recs = json.load(open(sys.argv[1], encoding='utf-8')).get('deploy', [])
except (OSError, ValueError):
    recs = []
ok = [r.get(sys.argv[4]) or '' for r in recs if r.get('service') == sys.argv[2] and r.get('round') == sys.argv[3]
      and r.get('phase') == 'start' and r.get('status') == 'ok']
print(ok[-1] if ok else '')
PY
}
# The commit matched; at phase end the image has to match too.
same_image() {
  [ "$phase" = "end" ] && [ -n "$bundle" ] && [ -n "$image" ] || return 0
  local was; was="$(started image)"
  [ -n "$was" ] && [ "$was" != "$image" ] || return 0
  echo "DEPLOY-CHECK: MISMATCH (same commit, another image: started on '$was', now '$image')"
  finish mismatch "$1" 2
}

if [ "$url" = "-" ]; then
  grep -qiF -- "$short" <<< "$build" && build="$short"
  if [ "$phase" = "end" ] && [ -n "$bundle" ]; then
    was="$(started build)"
    if [ "$was" != "$build" ]; then
      echo "DEPLOY-CHECK: MISMATCH (started on '${was:-no start check recorded}', now '$build')"
      finish mismatch "$build" 2
    fi
  fi
  same_image "$build"
  echo "DEPLOY-CHECK: OK (build $build, read by hand: $how)"
  finish ok "$build" 0
fi

body="$(curl -fsS --max-time 15 "$url")" || {
  echo "DEPLOY-CHECK: UNREACHABLE ($url)"
  finish unreachable "" 1
}

if grep -qiF -- "$short" <<< "$body"; then
  same_image "$short"
  echo "DEPLOY-CHECK: OK (commit $short is live at $url)"
  finish ok "$short" 0
fi

echo "DEPLOY-CHECK: MISMATCH (expected commit $short not found at $url)"
echo "--- response (first 500 chars) ---"
printf '%s' "$body" | head -c 500
echo
echo "Staging is running a different build — deploy this branch before testing."
finish mismatch "not $short" 2
