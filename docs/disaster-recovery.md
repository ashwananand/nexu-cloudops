# Backups and disaster recovery

## Backups

- Every hour, each app's database is saved to its own compressed file with a checksum.
- The backup user can read data for backups and nothing else.
- Files are kept for 7 days on the server. On AWS they are also copied every hour to S3, which is encrypted,
  blocks public access, keeps old versions, and expires files after 35 days.
- The server may add backups to S3 but not delete them, so an attacker on the server cannot destroy them.
- The monitor raises an alert when no backup has succeeded for two hours.

Restore one app without touching the others: `scripts/restore.sh production tickets`. It checks the
checksum first and refuses a damaged file.

## Losing the whole server

| | Target | What limits it |
|---|---|---|
| Data lost (RPO) | Up to about 1 hour on the server, about 2 hours if only S3 survives | Hourly backup, then hourly copy to S3 |
| Time to recover (RTO) | Under 1 hour | Creating the server and noticing the problem; the rebuild itself is short |

`scripts/dr-drill.sh` rehearses this in staging: it destroys every container and the database volume, sets the
old passwords and certificates aside, and rebuilds from the repository, images and backups.

**Latest result: rebuilt in 10 seconds with every record intact** ([output](evidence/dr-drill.txt)). The databases
were tiny and the server already existed, so a real recovery takes longer.

**What the drill taught us:** in its first run, the rebuilt server immediately backed up its own empty databases, and
"restore the newest backup" then brought back nothing. The backup job now refuses to save an empty database.

### Steps on AWS

1. **Decide.** The `server-down` alarm fired and the server has not returned after AWS's automatic recovery.
2. **Create a new server:** `terraform apply -replace='aws_instance.server["production"]'`. For production, first
   turn off termination protection. The Elastic IP moves to the new server, so DNS does not change.
3. **Prepare it:** clone the repository, restore `override.env`, and run `scripts/setup.sh production`. This generates new passwords.
4. **Fetch the backups:** `aws s3 sync s3://<bucket>/production/ backups/production/`
5. **Restore and deploy each app:** `scripts/restore.sh production <app>`, then `scripts/deploy.sh production <app> <version>`.
   The last live versions are in the GitHub deployment history.
6. **Check:** `scripts/status.sh production`, then compare recent records with what users report.
7. **Afterwards:** write down what happened and how long each step took.

### Losing less data

Hourly backups suit the early stage. For ticket sales, losing an hour of bookings may be unacceptable: a
three-node replica set across zones, or MongoDB Atlas with point-in-time recovery, brings that close to zero.
