#!/usr/bin/env bash
# End-to-end check in staging: isolation, zero-downtime deployment, rollback,
# and backup and restore. Needs images v1 and v2 (or pass two other tags).
# Usage: scripts/verify.sh [old-tag] [new-tag]
# shellcheck disable=SC2154 # some variables come from incidents/lib.sh
. "$(dirname "$0")/../incidents/lib.sh"

v1="${1:-v1}" v2="${2:-v2}"
version_of() { request "$1" / | sed 's/.*"version":"\([^"]*\)".*/\1/'; }

title "Deploy all three apps"
pids=()
for app in $APPS; do bash scripts/deploy.sh staging "$app" "$v1" > "$monitor_log.$app" 2>&1 & pids+=($!); done
for pid in "${pids[@]}"; do wait "$pid" || { cat "$monitor_log".*; die "initial deployment failed"; }; done
for app in $APPS; do expect "$app version" "$(version_of "$app")" "$v1"; done

title "Isolation and security"
id=$(live_container tutoring)
expect "containers run as" "$(docker exec "$id" id -un)" node
expect "tutoring can reach tickets" "$(docker exec "$id" wget -qO- -T 2 "http://tickets-$(get tickets LIVE):3000/" > /dev/null 2>&1 && echo yes || echo no)" no
expect "tutoring's database user can read tickets data" "$(docker exec "$id" node -e '
  import("/app/node_modules/mongodb/lib/index.js").then(async ({ default: m }) => {
    const c = new m.MongoClient(process.env.MONGO_URL);
    try { await c.db("tickets").collection("events").findOne(); console.log("yes"); }
    catch (e) { console.log(e.codeName === "Unauthorized" ? "no" : e.message); }
    await c.close();
  })')" no
expect "MongoDB ports open to the host" "$(docker port "$(container mongo)" | wc -l | tr -d ' ')" 0
expect "plain HTTP redirects" "$(curl -s -w '\n%{http_code}' -H "Host: tickets.$DOMAIN" "http://127.0.0.1:$HTTP_PORT/" | tail -n 1)" 301

title "Deploy $v2 and roll back while users send requests"
start_probe tickets /api/events
bash scripts/deploy.sh staging tickets "$v2" | sed 's/^/         /'
expect "tickets version" "$(version_of tickets)" "$v2"
expect "tutoring version is untouched" "$(version_of tutoring)" "$v1"
bash scripts/rollback.sh staging tickets | sed 's/^/         /'
stop_probe
expect "tickets version after rollback" "$(version_of tickets)" "$v1"
step "USERS: $probe_failed of $probe_total requests failed"
expect "failed requests" "$probe_failed" 0

title "Back up, lose the data, restore"
expect "created an event" "$(status_of tickets /api/events -H 'Content-Type: application/json' -d '{"name":"Backup test","seats":25}')" 201
count() { request tickets /api/events | grep -o '"name"' | wc -l | tr -d ' '; }
before=$(count)
dc exec -T backup bash /backup.sh once | sed 's/^/         /'
# shellcheck disable=SC2016
dc exec -T mongo bash -c 'mongosh --quiet --tls --tlsCAFile /certs/ca.crt --host localhost -u root -p "$MONGO_INITDB_ROOT_PASSWORD" \
  --authenticationDatabase admin --eval "db.getSiblingDB(\"tickets\").events.drop()"' > /dev/null
expect "events after losing the data" "$(count)" 0
from=$SECONDS
bash scripts/restore.sh staging tickets | sed 's/^/         /'
expect "events after restoring" "$(count)" "$before"
step "restore took $((SECONDS - from))s"

title "All checks passed"
