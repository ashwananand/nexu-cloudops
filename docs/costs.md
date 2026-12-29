# Monthly AWS cost estimate

Region: Mumbai (`ap-south-1`). On-demand prices in US dollars, before GST, taken from AWS's public
price files on 28 December 2026. A month is 730 hours.

## Assumptions

- One user makes 300 API requests a month (20 visits, 15 requests each), about 5 KB per response.
- Peak traffic is 10 times the average.
- Web pages and images are not included; they belong on a CDN, not on these servers.

| Monthly users | Requests a month | Average | Peak | Data out |
|---|---|---|---|---|
| 1,000 | 0.3 million | 0.1 per second | 1 per second | 1.5 GB |
| 10,000 | 3 million | 1.1 per second | 11 per second | 15 GB |
| 100,000 | 30 million | 11 per second | 114 per second | 150 GB |

## Estimate

| Item | Unit price | 1,000 users | 10,000 users | 100,000 users |
|---|---|---|---|---|
| Production app servers | t3a.medium $0.0246/h, t3a.large $0.0493/h | 1 medium: $17.96 | 1 large: $35.99 | 2 medium: $35.92 |
| MongoDB servers | t3a.large $0.0493/h | on the app server | on the app server | 3 large: $107.97 |
| Staging server | t3a.small $0.0123/h | $8.98 | $8.98 | $8.98 |
| Disks (gp3) | $0.0912 per GB | 60 GB: $5.47 | 120 GB: $10.94 | 530 GB: $48.34 |
| Load balancer | $0.0239/h + $0.008 per LCU-hour | none | none | $23.29 |
| Public IPv4 addresses | $0.005/h each | 2: $7.30 | 2: $7.30 | 8: $29.20 |
| Data out (first 100 GB free) | $0.1093 per GB | $0 | $0 | $5.46 |
| S3 backups | $0.025 per GB | $0.12 | $0.50 | $2.50 |
| Route 53 zone | $0.50 (list price, not in the files above) | $0.50 | $0.50 | $0.50 |
| CloudWatch | free tier, then an allowance | $0 | $0 | $10.00 |
| **Total per month** | | **about $40** | **about $64** | **about $272** |

The largest uncertainty is usage per user. Compute dominates every column, so doubling the
requests per user changes the totals very little, while a much larger database would change them more.

## Keeping it low early on

1. **Share one server between the three apps.** Memory and CPU limits keep it safe. Three separate
   t3a.medium servers would cost about $36 a month more.
2. **Switch staging off outside working hours.** Running it 12 hours on weekdays saves about $6 of its $9.
3. **Skip the load balancer, NAT gateway and managed Kubernetes** until an outage would cost more than they do.
4. **Keep MongoDB on the server at first,** with hourly off-site backups and a rehearsed restore.
   Move to a replica set or MongoDB Atlas when an hour of lost data is no longer acceptable.
5. **Commit only after about three months of stable use.** A one-year Savings Plan lowers the compute lines.
6. **Set an AWS Budget alert** at 80% of the expected amount from the first day.

What is *not* cut to save money: encryption, off-site backups, monitoring and a separate staging environment.
