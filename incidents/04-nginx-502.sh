#!/usr/bin/env bash
# Incident 4: Nginx returns 502 because it points at the wrong upstream port.
. "$(dirname "$0")/lib.sh"
title "Incident 4: Nginx 502 Bad Gateway"
colour=$(get services LIVE)

step "INJECT: routing the services app to a port nothing listens on"
printf 'services "services-%s:3999";\n' "$colour" > "$STATE/upstreams/services.map"
dc exec -T nginx nginx -s reload 2>/dev/null
wait_for "ALERT services is not serving: /readyz returned 502"
step "DIAGNOSE: $(docker logs --tail 50 "$(container nginx)" 2>&1 | grep -m1 -o 'connect() failed.*refused)')"
step "DIAGNOSE: upstream was $(docker logs --tail 50 "$(container nginx)" 2>&1 | grep -m1 -o '"upstream":"[^"]*:3999"')"
expect "the app container itself is healthy, so the fault is in routing" \
  "$(docker inspect -f '{{.State.Health.Status}}' "$(live_container services)")" healthy
neighbours_ok services

step "RECOVER: rewriting the route from the recorded live colour"
route services "$colour"
wait_for "RECOVERED services availability"
expect "services works" "$(status_of services /api/jobs)" 200
