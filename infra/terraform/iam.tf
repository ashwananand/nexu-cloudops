# --- What each server may do -------------------------------------------------
resource "aws_iam_role" "server" {
  for_each = var.environments
  name     = "nexu-server-${each.key}"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" } }]
  })
}

resource "aws_iam_instance_profile" "server" {
  for_each = var.environments
  name     = "nexu-server-${each.key}"
  role     = aws_iam_role.server[each.key].name
}

resource "aws_iam_role_policy_attachment" "ssm" {
  for_each   = var.environments
  role       = aws_iam_role.server[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "server" {
  for_each = var.environments
  name     = "backups-logs-dns"
  role     = aws_iam_role.server[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { # No delete permission: a hijacked server cannot destroy its backups.
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject"]
        Resource = "${aws_s3_bucket.backups.arn}/${each.key}/*"
      },
      {
        Effect    = "Allow"
        Action    = "s3:ListBucket"
        Resource  = aws_s3_bucket.backups.arn
        Condition = { StringLike = { "s3:prefix" = "${each.key}/*" } }
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
        Resource = "${aws_cloudwatch_log_group.monitor[each.key].arn}:*"
      },
      { # Certbot proves domain ownership with a temporary DNS record.
        Effect   = "Allow"
        Action   = "route53:ChangeResourceRecordSets"
        Resource = data.aws_route53_zone.main.arn
        Condition = {
          "ForAllValues:StringEquals" = {
            "route53:ChangeResourceRecordSetsRecordTypes"           = ["TXT"]
            "route53:ChangeResourceRecordSetsNormalizedRecordNames" = ["_acme-challenge.${local.base_domain[each.key]}"]
          }
        }
      },
      { Effect = "Allow", Action = ["route53:ListHostedZones", "route53:GetChange"], Resource = "*" },
    ]
  })
}

# --- What GitHub Actions may do ----------------------------------------------
# GitHub proves its identity with a short-lived token, so no AWS key is stored.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "deploy" {
  for_each = var.environments
  name     = "nexu-deploy-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
      Condition = { StringEquals = {
        "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
        # Only jobs in this GitHub environment, so production's reviewers apply.
        "token.actions.githubusercontent.com:sub" = "repo:${var.github_repository}:environment:${each.key}"
      } }
    }]
  })
}

resource "aws_iam_role_policy" "deploy" {
  for_each = var.environments
  name     = "run-deploy-command"
  role     = aws_iam_role.deploy[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "ssm:SendCommand"
        Resource = [
          aws_instance.server[each.key].arn,
          "arn:aws:ssm:${var.region}::document/AWS-RunShellScript",
        ]
      },
      { Effect = "Allow", Action = "ssm:GetCommandInvocation", Resource = "*" },
    ]
  })
}
