#!/bin/bash
# Runs once, when the database volume is first created. Each app gets its own
# database and a user that can read and write only that database.
set -euo pipefail
mongosh --quiet -u "$MONGO_INITDB_ROOT_USERNAME" -p "$MONGO_INITDB_ROOT_PASSWORD" --authenticationDatabase admin --eval '
  for (const app of ["tutoring", "tickets", "services"]) {
    db.getSiblingDB(app).createUser({
      user: app, pwd: process.env[app.toUpperCase() + "_DB_PASSWORD"], roles: [{ role: "readWrite", db: app }],
    });
  }
  db.getSiblingDB("admin").createUser({
    user: "backup", pwd: process.env.BACKUP_DB_PASSWORD, roles: [{ role: "backup", db: "admin" }],
  });
'
