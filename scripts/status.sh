#!/usr/bin/env bash
# Shows what is live. Usage: scripts/status.sh staging|production
. "$(dirname "$0")/lib.sh"
use_env "${1:-}"
printf '%-10s %-7s %-12s %-12s %-6s %s\n' APP COLOUR VERSION PREVIOUS READY URL
for app in $APPS; do
  live=$(get "$app" LIVE)
  tag=""
  if [ -n "$live" ]; then tag=$(get "$app" "${live^^}_TAG"); fi
  previous=$(get "$app" PREVIOUS)
  printf '%-10s %-7s %-12s %-12s %-6s %s\n' "$app" "${live:--}" "${tag:--}" "${previous:--}" \
    "$(status_of "$app" /readyz)" "https://$app.$DOMAIN:$HTTPS_PORT"
done
