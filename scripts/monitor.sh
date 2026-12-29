#!/usr/bin/env bash
# Watches one environment and reports changes: ALERT when something breaks,
# RECOVERED when it is fixed. Restarts a container that is running but frozen.
# Usage: scripts/monitor.sh staging|production
# On AWS the CloudWatch agent ships the log and an alarm fires on "ALERT".
. "$(dirname "$0")/lib.sh"
use_env "${1:-}"
interval="${MONITOR_INTERVAL:-5}"
mkdir -p "logs/$ENV_NAME"
declare -A failing=() restarts=()

emit() { printf '%s %s %s\n' "$(date -u +%FT%TZ)" "$1" "$2" | tee -a "logs/$ENV_NAME/monitor.log"; }
check() { # key ok? description
  if [ "$2" = no ] && [ -z "${failing[$1]:-}" ]; then failing[$1]=1; emit ALERT "$3"; fi
  if [ "$2" = yes ] && [ -n "${failing[$1]:-}" ]; then failing[$1]=""; emit RECOVERED "$1"; fi
}

# Note the current restart counts first, so that every later crash is noticed.
while read -r id count; do restarts[${id#/}]=$count; done < <(
  docker ps -aq --filter "label=com.docker.compose.project=nexu-$ENV_NAME" | xargs -r docker inspect -f '{{.Name}} {{.RestartCount}}'
)
emit INFO "monitoring $ENV_NAME every ${interval}s"
while true; do
  stats=$(docker stats --no-stream --format '{{.Name}} {{.CPUPerc}} {{.MemPerc}}' 2>/dev/null | tr -d '%' || true)
  for app in $APPS; do
    live=$(get "$app" LIVE)
    [ -n "$live" ] || continue
    id=$(container "$app-$live")

    code=$(status_of "$app" /readyz)
    if [ "$code" = 200 ]; then ok=yes; else ok=no; fi
    check "$app availability" "$ok" "$app is not serving: /readyz returned $code"

    read -r health count < <(docker inspect -f '{{.State.Health.Status}} {{.RestartCount}}' "$id" 2>/dev/null || echo "missing 0")
    if [ "$count" -gt "${restarts[$id]:-0}" ]; then emit ALERT "$app crashed and was restarted by Docker (restart $count)"; fi
    restarts[$id]=$count
    if [ "$health" = unhealthy ]; then
      emit ALERT "$app is running but frozen, restarting it"
      docker restart -t 5 "$id" > /dev/null
    fi

    read -r cpu mem < <(awk -v n="$id" '$1 == n { print int($2), int($3) }' <<< "$stats"; echo "0 0")
    if [ "$cpu" -ge 45 ]; then ok=no; else ok=yes; fi # the limit is 50% of one core
    check "$app cpu" "$ok" "$app CPU is at ${cpu}% of a core (limit 50%)"
    if [ "$mem" -ge 85 ]; then ok=no; else ok=yes; fi
    check "$app memory" "$ok" "$app memory is at ${mem}% of its limit"
  done
  last=$(cat "backups/$ENV_NAME/.last-success" 2>/dev/null || echo 0)
  if [ $(($(date +%s) - last)) -gt $((2 * ${BACKUP_INTERVAL_SECONDS:-3600})) ]; then ok=no; else ok=yes; fi
  check "backups" "$ok" "no successful backup recently"
  disk=$(df -P . | awk 'NR == 2 { print int($5) }')
  if [ "$disk" -ge "${DISK_ALERT_PERCENT:-90}" ]; then ok=no; else ok=yes; fi
  check "disk" "$ok" "disk is ${disk}% full"
  sleep "$interval"
done
