#!/usr/bin/env bash
# Runs the automated tests against a throwaway MongoDB that is removed afterwards.
. "$(dirname "$0")/lib.sh"
docker run -d --rm --name nexu-test-mongo -p 127.0.0.1:27018:27017 --tmpfs /data/db mongo:8.0 --wiredTigerCacheSizeGB 0.25 > /dev/null
trap 'docker stop -t 2 nexu-test-mongo > /dev/null' EXIT
for ((i = 0; i < 60; i++)); do
  if docker logs nexu-test-mongo 2>&1 | grep -q '"Waiting for connections"'; then break; fi
  sleep 0.5
done
TEST_MONGO_URL=mongodb://127.0.0.1:27018 npm test
