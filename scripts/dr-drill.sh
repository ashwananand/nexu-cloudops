#!/usr/bin/env bash
# Disaster recovery drill: treats the staging server as lost, then rebuilds it
# from nothing but this repository, the images and the backup files.
# New passwords and certificates are generated, because a real replacement
# server would not have the old ones. Usage: scripts/dr-drill.sh
. "$(dirname "$0")/lib.sh"
use_env staging
path_of() { case "$1" in tutoring) echo /api/tutors ;; tickets) echo /api/events ;; services) echo /api/jobs ;; esac; }
sample_of() {
  case "$1" in
    tutoring) echo '{"name":"Drill tutor","subject":"maths"}' ;;
    tickets) echo '{"name":"Drill event","seats":10}' ;;
    services) echo '{"customer":"Drill","service":"plumbing","address":"12 MG Road"}' ;;
  esac
}
records() { request "$1" "$(path_of "$1")" | grep -o '"_id"' | wc -l | tr -d ' '; }

declare -A before=() tags=()
for app in $APPS; do
  code=$(status_of "$app" "$(path_of "$app")" -H 'Content-Type: application/json' -d "$(sample_of "$app")")
  [ "$code" = 201 ] || die "could not add a sample record to $app ($code)"
  before[$app]=$(records "$app")
  tags[$app]=$(get "$app" "$(get "$app" LIVE | tr '[:lower:]' '[:upper:]')_TAG")
done
dc exec -T backup bash /backup.sh once > /dev/null
say "backed up: tutoring=${before[tutoring]} tickets=${before[tickets]} services=${before[services]} records"

say "DISASTER: destroying every staging container, network and the database volume"
dc --profile '*' down --volumes 2>/dev/null
lost="logs/staging/lost-server-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$lost"
mv env/staging "$lost/env"
mv certs/staging "$lost/certs"
mv state/staging "$lost/state"
started=$SECONDS

say "RECOVERY: rebuilding the environment"
bash scripts/setup.sh staging 2>&1 | grep -E '^[0-9]' | sed 's/^/    /'
for app in $APPS; do bash scripts/restore.sh staging "$app" | sed 's/^/    /'; done
pids=()
for app in $APPS; do bash scripts/deploy.sh staging "$app" "${tags[$app]}" > "$lost/deploy-$app.log" 2>&1 & pids+=($!); done
for pid in "${pids[@]}"; do wait "$pid" || { cat "$lost"/deploy-*.log; die "a deployment failed during recovery"; }; done
took=$((SECONDS - started))

for app in $APPS; do
  now=$(records "$app")
  [ "$now" = "${before[$app]}" ] || die "$app has $now records, expected ${before[$app]}"
  say "PASS: $app is live on ${tags[$app]} with all $now records"
done
say "RECOVERED in ${took}s"
