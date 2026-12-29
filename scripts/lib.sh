#!/usr/bin/env bash
# Shared helpers. Every script sources this file.
# shellcheck disable=SC1090,SC2034
set -euo pipefail
export MSYS_NO_PATHCONV=1 # lets the scripts also run in Git Bash on Windows
HOST_UID=$(id -u) HOST_GID=$(id -g) # backup files then belong to whoever runs the scripts
export HOST_UID HOST_GID
cd "$(dirname "${BASH_SOURCE[0]}")/.."

APPS="tutoring tickets services"

say() { printf '%s  %s\n' "$(date -u +%H:%M:%S)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

use_env() {
  case "${1:-}" in staging | production) ;; *) die "environment must be staging or production" ;; esac
  set -a
  . "env/$1.env"
  if [ -f "env/$1/override.env" ]; then . "env/$1/override.env"; fi # per-server settings, not in Git
  set +a
  STATE="state/$ENV_NAME"
  WEB_CA="${WEB_CA:-certs/$ENV_NAME/ca.crt}"
}

check_app() { case " $APPS " in *" ${1:-} "*) ;; *) die "app must be one of: $APPS" ;; esac; }

# Runs docker compose with the current image tags of every app.
dc() {
  local f
  set -a
  for f in "$STATE"/*.env; do if [ -f "$f" ]; then . "$f"; fi; done
  set +a
  docker compose "$@"
}

# get tutoring LIVE -> value of TUTORING_LIVE from the saved state, or nothing.
get() { sed -n "s/^${1^^}_$2=//p" "$STATE/$1.env" 2>/dev/null || true; }

container() { echo "nexu-$ENV_NAME-$1-1"; }
live_container() { container "$1-$(get "$1" LIVE)"; }

# Calls an app the way a user does: through Nginx, over HTTPS, by hostname.
request() { # app path [extra curl options]
  local host="$1.$DOMAIN" path="$2"
  shift 2
  curl -sS --max-time 5 --ssl-no-revoke --cacert "$WEB_CA" \
    --resolve "$host:$HTTPS_PORT:127.0.0.1" "$@" "https://$host:$HTTPS_PORT$path"
}
# The status code of a complete response; 000 when there was none.
status_of() { { request "$@" -w '\n%{http_code}' 2>/dev/null || true; } | tail -n 1; }

# Points Nginx at a colour and returns once Nginx is really using it. The rename
# is atomic, so Nginx never reads half a file.
route() { # app colour
  local nginx i
  nginx=$(container nginx)
  mkdir -p "$STATE/upstreams"
  printf '%s "%s-%s:3000";\n' "$1" "$1" "$2" > "$STATE/upstreams/$1.tmp"
  mv "$STATE/upstreams/$1.tmp" "$STATE/upstreams/$1.map"
  docker exec "$nginx" nginx -t -q || return 1
  docker exec "$nginx" nginx -s reload 2>/dev/null || return 1
  for ((i = 0; i < 50; i++)); do # a reload is asynchronous, so ask Nginx for its current route
    if [ "$(docker exec "$nginx" wget -qO- --header "Host: $1.$DOMAIN" http://127.0.0.1:8081/route 2>/dev/null || true)" = "$1-$2:3000" ]; then return 0; fi
    sleep 0.1
  done
  return 1
}
