#!/usr/bin/env bash
# Prepares one environment and starts Nginx, MongoDB and backups.
# Safe to run again: existing secrets and certificates are never replaced.
# Usage: scripts/setup.sh staging|production
. "$(dirname "$0")/lib.sh"
use_env "${1:-}"
umask 077
secrets="env/$ENV_NAME" certs="certs/$ENV_NAME"
mkdir -p "$secrets" "$certs" "$STATE/upstreams" "backups/$ENV_NAME" "logs/$ENV_NAME"

if [ ! -f "$secrets/mongo.env" ]; then
  say "generating passwords"
  root=$(openssl rand -hex 24) backup=$(openssl rand -hex 24)
  {
    echo "MONGO_INITDB_ROOT_USERNAME=root"
    echo "MONGO_INITDB_ROOT_PASSWORD=$root"
    echo "BACKUP_DB_PASSWORD=$backup"
  } > "$secrets/mongo.tmp"
  echo "BACKUP_DB_PASSWORD=$backup" > "$secrets/backup.env"
  for app in $APPS; do
    pw=$(openssl rand -hex 24)
    echo "${app^^}_DB_PASSWORD=$pw" >> "$secrets/mongo.tmp"
    echo "MONGO_URL=mongodb://$app:$pw@mongo:27017/$app?tls=true&tlsCAFile=/certs/ca.crt" > "$secrets/$app.env"
  done
  mv "$secrets/mongo.tmp" "$secrets/mongo.env"
fi

if [ ! -f "$certs/ca.crt" ]; then
  say "generating certificates"
  openssl req -x509 -newkey rsa:2048 -nodes -days 825 -subj "/CN=NEXU $ENV_NAME local CA" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -keyout "$certs/ca.key" -out "$certs/ca.tmp" 2>/dev/null
  issue() { # name common-name subject-alternative-names
    local name="${1:?}"
    openssl req -newkey rsa:2048 -nodes -subj "/CN=$2" -keyout "$certs/$name.key" -out "$certs/$name.csr" 2>/dev/null
    printf 'subjectAltName=%s\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' "$3" > "$certs/$name.ext"
    openssl x509 -req -in "$certs/$name.csr" -CA "$certs/ca.tmp" -CAkey "$certs/ca.key" -CAcreateserial \
      -days 397 -extfile "$certs/$name.ext" -out "$certs/$name.crt" 2>/dev/null
    rm "${certs:?}/${name:?}.csr" "${certs:?}/${name:?}.ext"
  }
  issue web "$DOMAIN" "DNS:$DOMAIN,DNS:*.$DOMAIN"
  issue mongo mongo "DNS:mongo,DNS:localhost,IP:127.0.0.1"
  cat "$certs/mongo.key" "$certs/mongo.crt" > "$certs/mongo.pem"
  mv "$certs/ca.tmp" "$certs/ca.crt"
  # Containers run as other users, so the mounted files must be readable. The
  # 0700 directory still keeps other accounts on the server away from them.
  chmod 644 "$certs/ca.crt" "$certs/web.crt" "$certs/web.key" "$certs/mongo.pem"
fi
chmod 755 "$STATE/upstreams" # Nginx reads the routes from here

say "starting nginx, mongo and backup"
dc up -d --wait --wait-timeout 120 nginx mongo backup
say "$ENV_NAME is ready for deployments"
