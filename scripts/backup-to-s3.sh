#!/usr/bin/env bash
# Copies backups off the server. Set BACKUP_BUCKET in env/<environment>/override.env.
# Files are only ever added, so deleting one locally never deletes it in S3.
# Usage: scripts/backup-to-s3.sh staging|production
. "$(dirname "$0")/lib.sh"
use_env "${1:-}"
[ -n "${BACKUP_BUCKET:-}" ] || die "BACKUP_BUCKET is not set in env/$ENV_NAME/override.env"
aws s3 sync "backups/$ENV_NAME/" "s3://$BACKUP_BUCKET/$ENV_NAME/" \
  --exclude '*' --include '*.archive.gz' --include '*.sha256' --only-show-errors
say "backups copied to s3://$BACKUP_BUCKET/$ENV_NAME/"
