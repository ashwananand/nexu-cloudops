#!/usr/bin/env bash
# Returns one app to the version that was live before the current one.
# Usage: scripts/rollback.sh staging|production <app>
. "$(dirname "$0")/lib.sh"
use_env "${1:-}"
check_app "${2:-}"
previous=$(get "$2" PREVIOUS)
[ -n "$previous" ] || die "no earlier version of $2 is recorded in $ENV_NAME"
exec bash scripts/deploy.sh "$ENV_NAME" "$2" "$previous"
