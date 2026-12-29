#!/usr/bin/env bash
# Builds app images in parallel. Usage: scripts/build.sh <tag> [app...]
. "$(dirname "$0")/lib.sh"
tag="${1:?usage: build.sh <tag> [app...]}"
shift
REGISTRY="${REGISTRY:-nexu}"
# shellcheck disable=SC2086 # APPS is a space-separated list
[ $# -gt 0 ] || set -- $APPS
pids=()
for app in "$@"; do
  check_app "$app"
  docker build -q --build-arg "APP=$app" --build-arg "VERSION=$tag" -t "$REGISTRY/$app:$tag" . > /dev/null &
  pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid" || die "build failed"; done
say "built $* at $tag"
