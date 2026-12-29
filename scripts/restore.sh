#!/usr/bin/env bash
# Restores one app's database from a backup, replacing its current contents.
# Usage: scripts/restore.sh staging|production <app> [file]   (default: newest)
. "$(dirname "$0")/lib.sh"
use_env "${1:-}"
app="${2:-}"
check_app "$app"
file="${3:-$(find "backups/$ENV_NAME" -name "${app}_*.archive.gz" | sort | tail -1)}"
[ -f "$file" ] || die "no backup found for $app"
(cd "$(dirname "$file")" && sha256sum --quiet -c "$(basename "$file").sha256") || die "checksum mismatch, refusing to restore $file"
say "restoring $app from $(basename "$file")"
# shellcheck disable=SC2016 # expanded inside the container, not here
dc exec -T mongo bash -c '
  umask 077
  printf "password: %s\n" "$MONGO_INITDB_ROOT_PASSWORD" > /tmp/restore.conf
  mongorestore --quiet --config /tmp/restore.conf --host localhost --username root --authenticationDatabase admin \
    --ssl --sslCAFile /certs/ca.crt --gzip --archive --drop --nsInclude "$1.*"
  code=$?
  rm -f /tmp/restore.conf
  exit $code' _ "$app" < "$file"
say "restored $app"
