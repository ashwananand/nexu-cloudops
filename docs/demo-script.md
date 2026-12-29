# Demo video outline (about 8 minutes)

Start with staging running and two images built. Keep one terminal and one browser window open.

| Time | Show | Explain |
|---|---|---|
| 0:00 | First diagram in `docs/architecture.md` | Three apps, one server, and why each gets its own limits, network and database user |
| 1:00 | `scripts/status.sh staging`, then one app in the browser | Nginx routes by hostname; blue and green slots |
| 1:45 | `scripts/deploy.sh staging tickets v2` | The new version starts beside the old one; traffic moves only after health checks |
| 3:00 | `scripts/rollback.sh staging tickets` | Rolling back is the same safe path |
| 3:45 | `incidents/05-failed-deploy.sh` | One bad version never reaches users; the other is moved back automatically |
| 5:00 | `incidents/02-mongo-down.sh` | Alive versus ready: why a database outage does not restart the apps |
| 6:00 | `docs/evidence/dr-drill.txt` | The whole environment was destroyed and rebuilt |
| 6:45 | `.github/workflows/pipeline.yml` and `infra/terraform` | Same scripts on AWS, no stored keys, production needs approval |
| 7:30 | `docs/costs.md` | Costs at each size, and what you would not cut |

## Questions to be ready for

- Why blue/green and not a rolling update? What does it cost in memory?
- Why does `/healthz` ignore MongoDB while `/readyz` checks it?
- What happens to a request that is in progress when traffic switches?
- How much data can be lost if the server dies right now, and how would you reduce that?
- What breaks first at 100,000 users?
- Why is the deploy script Bash and not Kubernetes? When would you change your mind?
