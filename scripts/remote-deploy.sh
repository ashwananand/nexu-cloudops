#!/usr/bin/env bash
# Runs a deployment on an EC2 server through SSM, from GitHub Actions. No SSH
# key and no open port 22. Needs AWS_INSTANCE_ID and AWS credentials.
# Usage: scripts/remote-deploy.sh staging|production <git-sha> <app...>
set -euo pipefail
environment="$1" sha="$2"
shift 2
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "invalid commit" >&2; exit 1; }
deploys=""
for app in "$@"; do
  [[ "$app" =~ ^(tutoring|tickets|services)$ ]] || { echo "invalid app $app" >&2; exit 1; }
  deploys+=" && DEPLOYED_BY=${GITHUB_ACTOR:-ci} bash scripts/deploy.sh $environment $app $sha"
done
command="cd /opt/nexu-cloudops && git fetch -q origin && git checkout -q $sha$deploys"
id=$(aws ssm send-command --instance-ids "$AWS_INSTANCE_ID" --document-name AWS-RunShellScript \
  --comment "deploy $sha" --query Command.CommandId --output text \
  --parameters "$(jq -n --arg c "sudo -u deploy bash -c '$command'" '{commands: [$c], executionTimeout: ["600"]}')")
for _ in $(seq 120); do
  sleep 5
  status=$(aws ssm get-command-invocation --command-id "$id" --instance-id "$AWS_INSTANCE_ID" --query Status --output text 2> /dev/null || echo Pending)
  case "$status" in Pending | InProgress | Delayed) ;; *) break ;; esac
done
aws ssm get-command-invocation --command-id "$id" --instance-id "$AWS_INSTANCE_ID" \
  --query '[StandardOutputContent, StandardErrorContent]' --output text
[ "$status" = Success ] || { echo "deployment ended with status $status" >&2; exit 1; }
