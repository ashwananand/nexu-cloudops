#!/usr/bin/env bash
# Blue/green deployment of one app.
# Usage: scripts/deploy.sh staging|production <app> <tag>
#
# The new version starts next to the old one. Traffic moves only after the new
# version is healthy, connected to MongoDB and answering API calls. If it still
# fails behind Nginx, traffic moves straight back. The old version runs until
# the very end.
. "$(dirname "$0")/lib.sh"
use_env "${1:-}"
app="${2:-}" tag="${3:-}"
check_app "$app"
[[ "$tag" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]] || die "invalid image tag '$tag'"
[ -f "env/$ENV_NAME/$app.env" ] || die "run scripts/setup.sh $ENV_NAME first"

# One deployment per app at a time. Different apps may deploy in parallel.
lock="$STATE/$app.lock"
if ! mkdir "$lock" 2>/dev/null; then
  if kill -0 "$(cat "$lock/pid" 2>/dev/null || echo 0)" 2>/dev/null; then die "$app is already being deployed to $ENV_NAME"; fi
  say "taking over a stale lock left by an interrupted deployment"
fi
echo $$ > "$lock/pid"
trap 'rm -f "${lock:?}/pid"; rmdir "${lock:?}"' EXIT

old=$(get "$app" LIVE)
old_tag=""
if [ -n "$old" ]; then old_tag=$(get "$app" "${old^^}_TAG"); fi
previous=$(get "$app" PREVIOUS)
if [ "$old" = blue ]; then new=green; else new=blue; fi
image="$REGISTRY/$app:$tag"

save() { # live-colour previous-tag
  local blue green
  if [ "$new" = blue ]; then blue=$tag green=$old_tag; else blue=$old_tag green=$tag; fi
  printf '%s\n' "${app^^}_LIVE=$1" "${app^^}_BLUE_TAG=$blue" "${app^^}_GREEN_TAG=$green" \
    "${app^^}_PREVIOUS=$2" > "$STATE/$app.tmp"
  mv "$STATE/$app.tmp" "$STATE/$app.env"
}
record() { echo "$(date -u +%FT%TZ) $app ${old_tag:-none} -> $tag $1 by ${DEPLOYED_BY:-$(whoami)}" >> "$STATE/deploys.log"; }
fail() {
  say "FAILED: $1"
  dc logs --no-log-prefix --tail 5 "$app-$new" 2>&1 | sed 's/^/    /' || true
  dc stop "$app-$new" 2>/dev/null || true
  record "FAILED ($1)"
  die "$app stays on ${old_tag:-nothing} in $ENV_NAME"
}

docker image inspect "$image" > /dev/null 2>&1 || docker pull -q "$image" || die "image $image not found"

say "$ENV_NAME/$app: ${old_tag:-nothing} (${old:-none}) -> $tag ($new)"
save "$old" "$previous"
dc up -d --no-deps --force-recreate "$app-$new" 2>/dev/null || fail "container did not start"

id=$(container "$app-$new")
for ((i = 0; ; i++)); do
  read -r health restarts < <(docker inspect -f '{{.State.Health.Status}} {{.RestartCount}}' "$id")
  if [ "$restarts" -gt 1 ]; then fail "the new version keeps crashing"; fi
  if [ "$health" = healthy ] && docker exec "$id" wget -qO- -T 3 http://127.0.0.1:3000/readyz > /dev/null 2>&1; then break; fi
  if [ "$i" -ge 40 ]; then fail "the new version did not become ready"; fi
  sleep 0.5
done

# Smoke test in private first: users are still on the old version.
case "$app" in tutoring) path=/api/tutors ;; tickets) path=/api/events ;; services) path=/api/jobs ;; esac
expected="{\"app\":\"$app\",\"version\":\"$tag\"}"
inside() { docker exec "$id" wget -qO- -T 3 "http://127.0.0.1:3000$1" 2>/dev/null; }
[ "$(inside / || true)" = "$expected" ] || fail "the new version does not identify itself as $tag"
inside "$path" > /dev/null || fail "the new version's API does not work"

say "new version works, switching traffic"
route "$app" "$new" || { if [ -n "$old" ]; then route "$app" "$old"; fi; fail "nginx did not accept the new route"; }

# Then through Nginx, as users see it. Three bad answers are enough to go back.
passed=0 bad=0
for ((i = 0; i < 30 && passed < 5 && bad < 3; i++)); do
  answer=$(request "$app" / 2>/dev/null || true)
  if [ "$answer" = "$expected" ] && [ "$(status_of "$app" "$path")" = 200 ]; then
    passed=$((passed + 1))
  elif [ -n "$old_tag" ] && [ "$answer" = "{\"app\":\"$app\",\"version\":\"$old_tag\"}" ]; then
    sleep 0.1 # Nginx is still reloading
  else
    bad=$((bad + 1))
  fi
done
if [ "$passed" -lt 5 ]; then
  if [ -n "$old" ]; then
    route "$app" "$old"
    say "traffic is back on $old_tag ($old)"
  fi
  fail "smoke test failed after switching traffic"
fi

if [ -n "$old_tag" ] && [ "$old_tag" != "$tag" ]; then previous=$old_tag; fi
save "$new" "$previous"
record OK
if [ -n "$old" ]; then
  sleep 2 # requests already on the old version finish; the app also drains on SIGTERM
  dc stop "$app-$old" 2>/dev/null
fi
say "$ENV_NAME/$app is live on $tag ($new)"
