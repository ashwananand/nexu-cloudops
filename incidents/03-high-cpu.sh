#!/usr/bin/env bash
# Incident 3: runaway CPU, then runaway memory, inside one application.
. "$(dirname "$0")/lib.sh"
title "Incident 3: high CPU and memory utilisation"
id=$(live_container tickets)

step "INJECT: an endless loop inside the tickets container"
docker exec -d "$id" node -e 'const end = Date.now() + 60000; while (Date.now() < end);'
wait_for "ALERT tickets CPU"
step "DIAGNOSE: $(docker stats --no-stream --format '{{.Name}} uses {{.CPUPerc}} CPU' "$id")"
step "DIAGNOSE: $(docker top "$id" -eo pid,pcpu,args | sort -k2 -rn | head -1 | cut -c1-90)"
neighbours_ok tickets
step "RECOVER: killing only the runaway process"
docker exec "$id" pkill -9 -f 'while \(Date' || true
wait_for "RECOVERED tickets cpu"
expect "tickets works" "$(status_of tickets /api/events)" 200

step "INJECT: a process that keeps allocating memory"
code=0
docker exec "$id" node -e 'const a = []; setInterval(() => a.push(Buffer.alloc(20e6, 1)), 20)' > /dev/null 2>&1 || code=$?
expect "the kernel killed it at the 192 MB limit (exit 137)" "$code" 137
neighbours_ok tickets
for ((i = 0; i < 40; i++)); do if [ "$(status_of tickets /readyz)" = 200 ]; then break; fi; sleep 0.3; done
expect "tickets works" "$(status_of tickets /api/events)" 200
