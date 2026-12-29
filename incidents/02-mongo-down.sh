#!/usr/bin/env bash
# Incident 2: the MongoDB connection fails.
. "$(dirname "$0")/lib.sh"
title "Incident 2: MongoDB connection failure"
before=$(docker inspect -f '{{.RestartCount}} {{.State.StartedAt}}' "$(live_container tickets)")

step "INJECT: stopping MongoDB"
dc stop mongo 2>/dev/null
wait_for "ALERT tickets is not serving"
expect "the app itself is still alive" "$(status_of tickets /healthz)" 200
expect "API calls fail fast with a clear 503" "$(status_of tickets /api/events)" 503
step "DIAGNOSE: $(docker logs --tail 50 "$(live_container tickets)" 2>&1 | grep -m1 'database unavailable')"

step "RECOVER: starting MongoDB"
dc start mongo 2>/dev/null
wait_for "RECOVERED tickets availability" 60
expect "API works again" "$(status_of tickets /api/events)" 200
after=$(docker inspect -f '{{.RestartCount}} {{.State.StartedAt}}' "$(live_container tickets)")
expect "the app reconnected without a restart" "$after" "$before"
