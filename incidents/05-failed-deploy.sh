#!/usr/bin/env bash
# Incident 5: three bad releases. The first crashes on start. The second passes
# its health check but its API is broken. Users must not notice either. The
# third breaks only behind Nginx, so users must be moved back automatically.
# shellcheck disable=SC2154 # some variables come from lib.sh
. "$(dirname "$0")/lib.sh"

title "Incident 5: failed application deployment"
live=$(get services "$(get services LIVE | tr '[:lower:]' '[:upper:]')_TAG")
bad_image() { # tag javascript
  printf 'FROM %s\nCMD ["node", "-e", "%s"]\n' "$REGISTRY/services:$live" "$2" | docker build -q -t "$REGISTRY/services:$1" - > /dev/null
}
serve() { echo "require('http').createServer((q, r) => { const ok = $1; r.statusCode = ok ? 200 : 500; r.end(q.url === '/' && ok ? JSON.stringify({ app: 'services', version: '$2' }) : '{}') }).listen(3000)"; }
pids=()
bad_image bad-crash "console.error('TypeError: config is undefined'); process.exit(1)" & pids+=($!)
bad_image bad-api "$(serve "!q.url.startsWith('/api')" bad-api)" & pids+=($!)
bad_image bad-proxy "$(serve "!q.headers['x-request-id']" bad-proxy)" & pids+=($!)
for pid in "${pids[@]}"; do wait "$pid" || die "could not build the bad images"; done

for bad in bad-crash bad-api bad-proxy; do
  step "INJECT: deploying $bad while users keep sending requests"
  start_probe services /api/jobs
  code=0
  bash scripts/deploy.sh staging services "$bad" 2>&1 | sed 's/^/         /' || code=$?
  stop_probe
  expect "the deployment reported failure" "$([ "$code" -ne 0 ] && echo yes || echo no)" yes
  expect "$live is still live" "$(request services / | sed 's/.*"version":"\([^"]*\)".*/\1/')" "$live"
  step "USERS: $probe_failed of $probe_total requests failed during $bad"
  if [ "$bad" != bad-proxy ]; then expect "no user saw an error" "$probe_failed" 0; fi
done
