# Architecture

## One server, three isolated applications

This is what runs in each environment, both locally and on an EC2 server.

```mermaid
flowchart TB
  user([Users]) -->|HTTPS| nginx

  subgraph server[One Linux server running Docker]
    nginx[Nginx<br/>TLS, routing by hostname, rate limit]

    subgraph t[Tutoring]
      tb[blue - live]
      tg[green - idle]
    end
    subgraph k[Tickets]
      kb[blue - live]
      kg[green - idle]
    end
    subgraph s[Home services]
      sb[blue - live]
      sg[green - idle]
    end

    mongo[(MongoDB<br/>TLS, one database and<br/>one user per app)]
    backup[Backup job]
    monitor[monitor.sh]
  end

  nginx -->|tutoring.*| tb
  nginx -->|tickets.*| kb
  nginx -->|services.*| sb
  tb --> mongo
  kb --> mongo
  sb --> mongo
  backup --> mongo
  monitor -.->|checks| nginx
```

| Requirement | How it is met |
|---|---|
| One app failing must not affect the others | Separate containers with their own CPU, memory and process limits. Nginx looks names up per request, so it keeps serving even if an app has no container. |
| Separate environment variables | Each container receives only its own `env/<environment>/<app>.env`. |
| Separate logs | One log stream per container. Every Nginx line carries an `app` field and a request ID that also appears in the app's log. |
| Separate database access | One database and one user per app. Tutoring's user is refused when it tries to read tickets data. |
| Apps cannot reach each other | Each app has its own two networks. Database networks have no route to the internet. |
| Recovery after a restart | `restart: unless-stopped` plus Docker starting at boot. |

## On AWS

`infra/terraform` describes this. It has been validated but not applied, because the
assessment does not require paid resources.

```mermaid
flowchart LR
  user([Users]) --> r53[Route 53]
  r53 --> eip
  dev([Developer]) --> gh[GitHub Actions]
  gh -->|push image| ghcr[(Container registry)]
  gh -->|short-lived OIDC token| iam[IAM deploy role]
  iam -->|SSM Run Command, no SSH| ec2

  subgraph vpc[VPC 10.20.0.0/16]
    subgraph sg[Security group: only 80 and 443 open]
      eip[Elastic IP] --> ec2[EC2 server<br/>encrypted gp3 disk]
    end
  end

  ghcr -->|pull image| ec2
  ec2 -->|IAM role, through a free VPC endpoint| s3[(S3 backups<br/>versioned, encrypted)]
  ec2 -->|monitor log| cw[CloudWatch alarm]
  cw --> sns[SNS email]
```

Staging and production are separate EC2 servers, so an experiment in staging cannot use up
production's memory or disk.

## Growing with the number of users

| Monthly users | Shape | What changes |
|---|---|---|
| 1,000 | One server per environment | This repository as it is |
| 10,000 | Same shape, larger server | One Terraform variable. More memory lets MongoDB cache more. |
| 100,000 | Load balancer, two app servers in two zones, three-node MongoDB replica set | Any single server can fail without an outage |

The step at 100,000 is mainly about **reliability, not speed**. In a 10-second test, one tickets container limited to
half a CPU core answered 424 simple reads per second with no failures; the expected peak for all three apps
together is 114 per second (see [costs](costs.md)). That was a laptop with a nearly empty database, so
repeat the test on EC2 with realistic data before relying on it.

The apps keep no state in memory
or on disk, so adding a second app server needs no code change. ECS or Kubernetes would also work
at that size, but they add running costs and concepts that three small apps do not need yet.

## Known limits

- One server is a single point of failure until the 100,000-user shape. See [disaster recovery](disaster-recovery.md).
- MongoDB runs as a single node, so there are no multi-document transactions. Ticket booking is
  designed around that: checking and taking seats is one atomic update on one document.
- The rate limit is per IP address, so many users behind one office network share it.
