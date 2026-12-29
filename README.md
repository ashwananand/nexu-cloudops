# NEXU CloudOps

Three applications on one server: isolated from each other, deployed without downtime, backed up,
and rehearsed for failure. Everything runs locally with Docker. The AWS version is written as
Terraform and does not need to be applied.

| App | What it does | The part worth testing |
|---|---|---|
| Tutoring | Tutors and bookable sessions | A tutor cannot be booked twice for the same time, even by simultaneous requests |
| Tickets | Events with limited seats | 30 people racing for 10 seats get exactly 10 |
| Home services | Jobs moving from requested to assigned to completed | Steps cannot be skipped or repeated |

## Run it

You need Docker with Compose, Bash, curl and OpenSSL. On Windows, use Git Bash.

```bash
bash scripts/setup.sh staging            # passwords, certificates, Nginx, MongoDB, backups
bash scripts/build.sh v1                 # one image per app
for app in tutoring tickets services; do bash scripts/deploy.sh staging $app v1; done
bash scripts/status.sh staging
```

Then open <https://tickets.staging.nexu.localhost:9443/api/events>. The browser warns about the
certificate because it is a local one; import `certs/staging/ca.crt` to remove the warning.

Production is the same with `production` in place of `staging`, on port 8443 without `staging.` in the address.

## Everyday commands

| Task | Command |
|---|---|
| Deploy one app | `bash scripts/deploy.sh production tickets v2` |
| Go back to the previous version | `bash scripts/rollback.sh production tickets` |
| See what is live | `bash scripts/status.sh production` |
| Watch for problems | `bash scripts/monitor.sh production` |
| Restore the newest backup | `bash scripts/restore.sh production tickets` |

## Prove it works

| Command | What it checks |
|---|---|
| `npm ci && bash scripts/test.sh` | Business rules and error handling, against a real MongoDB |
| `bash scripts/verify.sh v1 v2` | Isolation, zero-downtime deployment, rollback, backup and restore |
| `bash incidents/01-app-crash.sh` to `05-failed-deploy.sh` | Each incident is caused, detected, fixed and confirmed |
| `bash scripts/dr-drill.sh` | Staging is destroyed and rebuilt from backups |

The pipeline in `.github/workflows/pipeline.yml` runs the first three on every pull request.
Output from real runs is in [docs/evidence](docs/evidence).

## Screenshots

### 1. Staging Status (All Apps Healthy)
![Staging Status](docs/screenshots/01-status.png)

### 2. Live App in Browser
![Live App](docs/screenshots/02-app-browser.png)

### 3. Blue/Green Deploy & Rollback
![Deploy and Rollback](docs/screenshots/03-deploy-rollback.png)

### 4. Incident Drill (05-failed-deploy)
![Incident Drill](docs/screenshots/04-incident-05.png)

### 5. Running Containers (`docker ps`)
![Docker PS](docs/screenshots/05-docker-ps.png)

### 6. GitHub Actions CI/CD Pipeline
![GitHub Actions](docs/screenshots/06-github-actions.png)

## Documents

- [Architecture](docs/architecture.md): diagrams, isolation, AWS design, scaling
- [Team deployments](docs/team-deployments.md): the pipeline and how developers avoid disrupting each other
- [Incidents](docs/incidents.md): detection, cause, troubleshooting, recovery and prevention for all five
- [Disaster recovery](docs/disaster-recovery.md): backups, restoring, losing the whole server
- [Security](docs/security.md): checklist, secrets, giving and removing access
- [Costs](docs/costs.md): 1,000, 10,000 and 100,000 users

## Deploying to AWS

1. In `infra/terraform`, copy `terraform.example.tfvars` to `terraform.tfvars`, fill it in, and run
   `terraform init` and `terraform apply`. The domain needs an existing Route 53 zone.
2. On each server, as the `deploy` user, clone this repository into `/opt/nexu-cloudops` and create
   `env/<environment>/override.env` with `DOMAIN`, `BIND_ADDRESS=0.0.0.0`, `HTTP_PORT=80`,
   `HTTPS_PORT=443`, `REGISTRY`, `BACKUP_BUCKET` and `WEB_CA=/etc/ssl/certs/ca-certificates.crt`.
3. Run `scripts/setup.sh`, then replace `certs/<environment>/web.crt` and `web.key` with a Let's Encrypt
   certificate: `certbot certonly --dns-route53 -d "*.<domain>"`.
4. Enable `nexu-monitor@<environment>` and `nexu-s3-backup@<environment>.timer` with `systemctl`.
5. In GitHub, create the `staging` and `production` environments, add the variables printed by
   `terraform output github_variables`, add a reviewer to `production`, and set `AWS_ENABLED=true`.

## What has and has not been run

- **Run for real, locally and on GitHub:** the apps, isolation, deployments, rollback, incident drills, backup,
  restore, rebuilding a destroyed environment, and the GitHub Actions CI/CD pipeline (`pipeline` run #2 passed after fixing `shellcheck` SC2016 in `scripts/verify.sh`).
- **Checked but not run:** Terraform (validated, not applied), the server setup script, and copying backups to S3.
