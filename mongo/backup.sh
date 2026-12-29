#!/bin/bash
# Backs up each app's database to its own compressed, checksummed file.
# Usage: backup.sh once | loop
set -euo pipefail
umask 077
log() { printf '{"ts":"%s","app":"backup","level":"%s","msg":"%s"}\n' "$(date -u +%FT%TZ)" "$1" "$2"; }

# Names the databases that contain at least one record. An empty database is not
# saved: on a freshly rebuilt server that file would become the newest backup,
# and restoring "the newest" would bring back nothing.
databases_with_data() {
  # shellcheck disable=SC2016 # JavaScript, not shell
  mongosh --quiet --nodb --eval '
    const admin = connect(`mongodb://backup:${process.env.BACKUP_DB_PASSWORD}@mongo/admin?tls=true&tlsCAFile=/certs/ca.crt`);
    for (const name of ["tutoring", "tickets", "services"]) {
      const db = admin.getSiblingDB(name);
      if (db.getCollectionNames().some((c) => db.getCollection(c).findOne())) print(name);
    }'
}

run_backup() {
  local stamp conf file db filled
  filled=$(databases_with_data) || { log error "cannot read the databases"; return 1; }
  stamp=$(date -u +%Y%m%dT%H%M%SZ)
  conf=$(mktemp /tmp/dump.XXXXXX)
  printf 'password: %s\n' "$BACKUP_DB_PASSWORD" > "$conf" # keeps it out of the process list
  for db in tutoring tickets services; do
    if ! grep -qx "$db" <<< "$filled"; then log warn "$db is empty, not backed up"; continue; fi
    file="/backups/${db}_${stamp}.archive.gz"
    if mongodump --quiet --config "$conf" --host mongo --username backup --authenticationDatabase admin \
         --ssl --sslCAFile /certs/ca.crt --db "$db" --gzip --archive="$file.part" && [ -s "$file.part" ]; then
      mv "$file.part" "$file"
      (cd /backups && sha256sum "$(basename "$file")" > "$(basename "$file").sha256")
      log info "backed up $db ($(stat -c %s "$file") bytes)"
    else
      rm -f "$file.part" "$conf"
      log error "backup of $db failed"
      return 1
    fi
  done
  rm -f "$conf"
  find /backups -name '*.archive.gz*' -mtime "+${BACKUP_RETENTION_DAYS:-7}" -delete
  date -u +%s > /backups/.last-success
}

case "${1:-once}" in
  once) run_backup ;;
  loop) while true; do run_backup || true; sleep "${BACKUP_INTERVAL_SECONDS:-3600}"; done ;;
  *) echo "usage: backup.sh once|loop" >&2; exit 2 ;;
esac
