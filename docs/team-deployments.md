# How several developers deploy without disrupting each other

1. **Work in a branch and open a pull request.** The pipeline runs the tests and also performs real
   deployments, a rollback, a restore and all five incident drills on a clean Linux machine.
2. **Merge to `main`.** The pipeline works out which apps changed. A change in `apps/tutoring`
   deploys only tutoring; a change in shared code deploys all three.
3. **Images are tagged with the commit.** Staging and production run the identical image, and
   every running version can be traced to a commit.
4. **Staging deploys automatically. Production waits** for a reviewer to approve it in GitHub.

| Risk | Protection |
|---|---|
| Two people deploy at the same moment | GitHub runs one deployment per environment at a time and queues the next. On the server, a lock refuses a second deployment of the same app. |
| Someone deploys a broken version | It never receives traffic, or is moved back automatically. See incident 5. |
| A release changes one app and breaks another | Only the changed app is replaced; the others keep running untouched. |
| Old and new versions run together for a few seconds | Database changes must work with both. Add new fields first, deploy, then remove old ones in a later release. |
| "Who deployed what?" | `state/<environment>/deploys.log` records time, app, versions, result and person. |

## What a deployment does

```mermaid
sequenceDiagram
  participant D as deploy.sh
  participant O as Old version (blue)
  participant N as New version (green)
  participant X as Nginx
  Note over O,X: users are on blue
  D->>N: start
  D->>N: healthy and connected to MongoDB?
  alt no
    D->>N: stop. Users never saw it
  else yes
    D->>X: switch to green (reload, no dropped connections)
    D->>X: smoke test through the public address, 5 passes in a row
    alt fails
      D->>X: switch back to blue
      D->>N: stop
    else passes
      D->>O: finish open requests, then stop
    end
  end
```

Roll back at any time with `scripts/rollback.sh production tickets`. It runs the same checks as a deployment.
