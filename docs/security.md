# Security

## Checklist

| Control | Where | Checked by |
|---|---|---|
| SSH: keys only, no root login, 3 attempts | `infra/server/bootstrap.sh` | Settings accepted by `sshd -t`; not run on a real server yet |
| Port 22 closed by default; SSM Session Manager instead | `infra/terraform/main.tf` | `terraform validate` |
| Firewall: only 80 and 443 open (ufw and security group) | both of the above | Not run on a real server yet |
| fail2ban and automatic security updates | `infra/server/bootstrap.sh` | Not run on a real server yet |
| MongoDB not reachable from outside the server | `compose.yml` publishes no port | `scripts/verify.sh` |
| MongoDB needs a password and TLS | `compose.yml` | Every connection |
| Each app can read only its own database | `mongo/init-users.sh` | `scripts/verify.sh` |
| Apps cannot connect to each other | networks in `compose.yml` | `scripts/verify.sh` |
| Containers: not root, read-only disk, no Linux capabilities | `compose.yml` | `scripts/verify.sh` (user) |
| HTTPS only, HSTS, TLS 1.2 or newer, rate limit | `nginx/` | `scripts/verify.sh` (redirect) |
| Input checked; database operators in input rejected | `apps/kit/index.js` | `scripts/test.sh` |
| Errors never show internal details to users | `apps/kit/index.js` | `scripts/test.sh` |
| No AWS keys in GitHub; short-lived OIDC tokens | `infra/terraform/iam.tf` | `terraform validate` |
| Servers can write backups but not delete them | `infra/terraform/iam.tf` | `terraform validate` |
| Known vulnerabilities in dependencies | `npm audit` in the pipeline | On every push |

## Secrets

- `scripts/setup.sh` generates a different random password for every user in every environment.
- They live in `env/<environment>/`, which Git ignores and only the owner can read.
- An app receives only its own connection string, never the root or backup password.
- **To rotate an app's password:** change it in MongoDB with `db.changeUserPassword`, update
  `env/<environment>/<app>.env`, then redeploy the current version. Blue/green makes that zero downtime.
- **Next step for a larger team:** move these values to AWS SSM Parameter Store, which adds access
  history and central rotation.

## Giving and removing developer access

| Person needs to | Give them | Remove it by |
|---|---|---|
| Change code | Write access to the repository; `main` needs a reviewed pull request | Removing them from the repository |
| Release to production | Reviewer on the GitHub `production` environment | Removing them as reviewer |
| Look at a server | An IAM Identity Center user allowed to use SSM Session Manager | Disabling that one user |
| Use SSH (exception only) | Their own Linux user and key, plus their IP in `ssh_allowed_cidrs` | Deleting the user and the IP |

Nobody shares an account or a key, so one person can be removed without changing anything for
the others, and every session is logged under a name. When someone leaves, also rotate any
secret they could read.

Membership of the `docker` group equals root on the server, so only the `deploy` user has it.
