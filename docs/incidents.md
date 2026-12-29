# Production incidents

Each incident below was caused on purpose in staging by a script in `incidents/`, and the times are
from those runs. Full output is in [evidence](evidence). They ran on Linux containers on a laptop, with the
monitor checking every second. With its normal 5-second interval, expect a few seconds more.

| # | Incident | Noticed after | Fixed by | Other apps |
|---|---|---|---|---|
| 1 | App crashes | 3 s | Docker, automatically | Unaffected |
| 1b | App freezes | 26 s | Monitor, automatically | Not measured |
| 2 | MongoDB connection fails | 6 s | Starting MongoDB; apps reconnect alone | All three need MongoDB |
| 3 | CPU loop, then memory leak | 2 s (CPU) | Killing the process; the kernel handled the leak | Unaffected |
| 4 | Nginx 502 | 2 s | Rewriting the route | Unaffected |
| 5 | Failed deployment | During the deployment | The deploy script, automatically | Not measured |

## 1. Application unexpectedly stops running

- **Detected by:** the monitor, which saw Docker's restart count go up: `ALERT tutoring crashed and was restarted by Docker`.
- **Root cause (simulated):** the Node.js process was killed. In real life: an unhandled exception or running out of memory.
- **Troubleshooting:** `docker ps` for status and restarts, `docker logs --tail 50 <container>` for the last error,
  `docker inspect -f '{{.State.ExitCode}} {{.State.OOMKilled}}' <container>` to tell a crash from a memory kill.
- **Recovery:** automatic, through `restart: unless-stopped`. If it keeps crashing after a release, run `scripts/rollback.sh`.
- **Prevention:** automated tests before release, errors handled in one place, limits per container.

**The harder variant:** a process that freezes is still "running", so Docker does nothing. The health
check fails three times, then the monitor restarts the container. This is why health checks alone are not enough.

## 2. MongoDB connection failure

- **Detected by:** `/readyz` returning 503 while `/healthz` still returned 200. That pair of answers says
  "the app is fine, its database is not".
- **Root cause (simulated):** the MongoDB container was stopped. In real life: a full disk, memory pressure, a changed
  password or an expired certificate.
- **Troubleshooting:** the app log names the error (`MongoServerSelectionError` means unreachable;
  an authentication error means a wrong password). Then `docker logs` for MongoDB, and `df -h` for disk space.
- **Recovery:** start MongoDB. The apps reconnected by themselves and were **not** restarted.
- **Prevention:** disk alerts, a replica set when the budget allows. Requests fail after 2 seconds with a clear
  503 and `Retry-After` instead of hanging, so waiting requests do not pile up.

## 3. High CPU or memory utilisation

- **Detected by:** the monitor comparing `docker stats` with each app's limit.
- **Root cause (simulated):** an endless loop, then a process that kept allocating memory. In real life: a slow
  database query without an index, a heavy calculation, or a leak.
- **Troubleshooting:** `docker stats` finds the container, `docker top <container>` finds the process, and the
  access log shows whether traffic went up at the same time.
- **Recovery:** kill the runaway process, or restart the container if it is the app itself. For memory, the kernel
  stopped the process at the container's 192 MB limit (exit code 137).
- **Prevention:** CPU and memory limits for every app. They are the reason the other two apps kept working.

## 4. Nginx 502 Bad Gateway

- **Detected by:** the monitor, which calls each app through Nginx just as users do.
- **Root cause (simulated):** the route pointed to a port where nothing listens.
- **Troubleshooting:** a 502 means Nginx is up but could not reach the app. The error log said
  `connect() failed (111: Connection refused)` and the access log showed the wrong address. The app's own health
  check was fine, so the fault had to be in the routing.
- **Recovery:** rewrite the route from the recorded live colour and reload Nginx.
- **Prevention:** routes are written only by the deploy script, tested with `nginx -t`, and followed by a smoke
  test through the public address.

## 5. Failed application deployment

Three bad releases were deployed while requests kept arriving:

| Bad release | Stopped by | Failed user requests |
|---|---|---|
| Crashes on start | Restart count during the health check | 0 of 32 |
| Healthy, but its API is broken | Private test before traffic moves | 0 of 45 |
| Breaks only behind Nginx | Test after traffic moves, then automatic return | 7 of 57 |

- **Detected by:** `deploy.sh`, which exits with an error, so the pipeline run turns red.
- **Root cause (simulated):** missing configuration, a broken API, and a release that mishandles a header Nginx adds.
- **Troubleshooting:** the deploy output shows the new version's last log lines. `state/<environment>/deploys.log` shows
  what changed and when.
- **Recovery:** automatic. The old version is not stopped until the new one has passed every check. For a problem
  found later, run `scripts/rollback.sh`.
- **Prevention:** staging first, and the same image in production.

**What the drill taught us:** the first version of `deploy.sh` tested the API only after moving traffic. The second bad
release then broke 69 of 152 requests before traffic moved back. Testing in private first brought that to zero.
