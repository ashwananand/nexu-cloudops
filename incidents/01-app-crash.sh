#!/usr/bin/env bash
# Incident 1: an application process dies, then one that freezes without dying.
. "$(dirname "$0")/lib.sh"
title "Incident 1: application unexpectedly stops running"
id=$(live_container tutoring)

step "INJECT: killing the tutoring process"
docker exec "$id" pkill -9 node || true
wait_for "ALERT tutoring crashed"
neighbours_ok tutoring
for ((i = 0; i < 40; i++)); do if [ "$(status_of tutoring /readyz)" = 200 ]; then break; fi; sleep 0.3; done
expect "tutoring recovered without anyone acting" "$(status_of tutoring /readyz)" 200

step "INJECT: freezing the process (it stays 'running', so Docker does nothing)"
docker exec "$id" pkill -STOP node
wait_for "ALERT tutoring is running but frozen" 60
for ((i = 0; i < 60; i++)); do if [ "$(status_of tutoring /readyz)" = 200 ]; then break; fi; sleep 0.5; done
expect "the monitor restarted the frozen app" "$(status_of tutoring /readyz)" 200
