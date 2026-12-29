#!/usr/bin/env bash
# Shared by the incident drills. Every drill breaks something in STAGING, waits
# for the monitor to notice, fixes it, and proves that service is back.
. "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib.sh"
use_env staging
export MONITOR_INTERVAL=1
started=$SECONDS
monitor_log=$(mktemp)

title() { printf '\n=== %s ===\n' "$*"; }
step() { printf '[%3ds] %s\n' $((SECONDS - started)) "$*"; }

bash scripts/monitor.sh staging > "$monitor_log" 2>&1 &
monitor_pid=$!
trap 'kill "$monitor_pid" 2>/dev/null || true' EXIT

# Waits until the monitor reports a matching line, then shows it.
wait_for() { # pattern [seconds]
  local limit=$((SECONDS + ${2:-30})) line
  while [ "$SECONDS" -lt "$limit" ]; do
    line=$(grep -m1 -E "$1" "$monitor_log" || true)
    if [ -n "$line" ]; then step "MONITOR: ${line#* }"; return 0; fi
    sleep 0.3
  done
  cat "$monitor_log" >&2
  die "the monitor did not report: $1"
}

expect() { # description actual expected
  if [ "$2" = "$3" ]; then step "PASS: $1 ($2)"; else step "FAIL: $1 (got '$2', expected '$3')"; exit 1; fi
}

neighbours_ok() { # app
  local other
  for other in $APPS; do
    if [ "$other" != "$1" ]; then expect "$other is unaffected" "$(status_of "$other" /readyz)" 200; fi
  done
}

# Sends requests one after another and counts every answer by status code. The
# pause keeps it under Nginx's limit of 50 requests per second per visitor.
start_probe() { # app path
  probe_log=$(mktemp)
  ( while true; do printf '%s\n' "$(status_of "$1" "$2")" >> "$probe_log"; sleep 0.04; done ) &
  probe_pid=$!
}
# shellcheck disable=SC2034 # read by the drills
stop_probe() {
  kill "$probe_pid" 2>/dev/null || true
  wait "$probe_pid" 2>/dev/null || true
  probe_total=$(wc -l < "$probe_log" | tr -d ' ')
  probe_failed=$(grep -vc '^200$' "$probe_log" || true)
}

wait_for "INFO monitoring" 15 > /dev/null
