# One hardened server per environment, in one VPC. Nothing here has to be
# applied to run the project locally; it is the AWS deployment plan as code.
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
  # Before real use, keep state in S3 so the team shares it:
  # backend "s3" { bucket = "...", key = "cloudops.tfstate", region = "ap-south-1", use_lockfile = true }
}

provider "aws" {
  region = var.region
  default_tags { tags = { Project = "nexu-cloudops", ManagedBy = "terraform" } }
}

data "aws_caller_identity" "current" {}
data "aws_route53_zone" "main" { name = var.domain }
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

locals {
  apps = ["tutoring", "tickets", "services"]
  # production: tickets.example.com    staging: tickets.staging.example.com
  base_domain = { for env, _ in var.environments : env => env == "production" ? var.domain : "${env}.${var.domain}" }
  hostnames   = merge([for env, base in local.base_domain : { for app in local.apps : "${app}.${base}" => env }]...)
}

# --- Network -----------------------------------------------------------------
resource "aws_vpc" "main" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = "nexu" }
}

resource "aws_internet_gateway" "main" { vpc_id = aws_vpc.main.id }

resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.20.1.0/24"
  availability_zone = "${var.region}a"
  tags              = { Name = "nexu-public-a" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# Free, and keeps backup traffic to S3 off the public internet.
resource "aws_vpc_endpoint" "s3" {
  vpc_id          = aws_vpc.main.id
  service_name    = "com.amazonaws.${var.region}.s3"
  route_table_ids = [aws_route_table.public.id]
}

resource "aws_security_group" "server" {
  name        = "nexu-server"
  description = "Web traffic in. SSH only from admin addresses, if any."
  vpc_id      = aws_vpc.main.id
}

resource "aws_vpc_security_group_ingress_rule" "web" {
  for_each          = toset(["80", "443"])
  security_group_id = aws_security_group.server.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.key)
  to_port           = tonumber(each.key)
}

# Empty by default: people and CI use SSM Session Manager, so port 22 is closed.
resource "aws_vpc_security_group_ingress_rule" "ssh" {
  for_each          = toset(var.ssh_allowed_cidrs)
  security_group_id = aws_security_group.server.id
  cidr_ipv4         = each.key
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.server.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# --- Servers -----------------------------------------------------------------
resource "aws_instance" "server" {
  for_each                    = var.environments
  ami                         = data.aws_ssm_parameter.ubuntu.insecure_value
  instance_type               = each.value.instance_type
  subnet_id                   = aws_subnet.public.id
  vpc_security_group_ids      = [aws_security_group.server.id]
  iam_instance_profile        = aws_iam_instance_profile.server[each.key].name
  associate_public_ip_address = true
  disable_api_termination     = each.key == "production"
  user_data                   = file("${path.module}/../server/bootstrap.sh")

  metadata_options { http_tokens = "required" } # blocks credential theft through SSRF

  root_block_device {
    volume_type = "gp3"
    volume_size = each.value.disk_gb
    encrypted   = true
  }

  tags = { Name = "nexu-${each.key}", Environment = each.key }
  # A new Ubuntu image or script edit must not replace a server that holds data.
  lifecycle { ignore_changes = [ami, user_data] }
}

resource "aws_eip" "server" {
  for_each = var.environments
  instance = aws_instance.server[each.key].id
  domain   = "vpc"
}

resource "aws_route53_record" "app" {
  for_each = local.hostnames
  zone_id  = data.aws_route53_zone.main.zone_id
  name     = each.key
  type     = "A"
  ttl      = 60 # short, so a replacement server takes over quickly
  records  = [aws_eip.server[each.value].public_ip]
}

# --- Backups -----------------------------------------------------------------
resource "aws_s3_bucket" "backups" {
  bucket = "nexu-backups-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "backups" {
  bucket                  = aws_s3_bucket.backups.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "backups" {
  bucket = aws_s3_bucket.backups.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backups" {
  bucket = aws_s3_bucket.backups.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "backups" {
  bucket = aws_s3_bucket.backups.id
  rule {
    id     = "expire"
    status = "Enabled"
    filter {}
    expiration { days = 35 }
    noncurrent_version_expiration { noncurrent_days = 7 }
  }
}

resource "aws_s3_bucket_policy" "backups" {
  bucket = aws_s3_bucket.backups.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "HttpsOnly"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.backups.arn, "${aws_s3_bucket.backups.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

# --- Monitoring --------------------------------------------------------------
resource "aws_sns_topic" "alerts" { name = "nexu-alerts" }

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_log_group" "monitor" {
  for_each          = var.environments
  name              = "/nexu/${each.key}/monitor"
  retention_in_days = 30
}

# scripts/monitor.sh writes "ALERT ..." lines; each one raises this alarm.
resource "aws_cloudwatch_log_metric_filter" "alerts" {
  for_each       = var.environments
  name           = "nexu-${each.key}-alerts"
  log_group_name = aws_cloudwatch_log_group.monitor[each.key].name
  pattern        = "ALERT"
  metric_transformation {
    namespace = "Nexu"
    name      = "${each.key}-alerts"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "alerts" {
  for_each            = var.environments
  alarm_name          = "nexu-${each.key}-application-alert"
  namespace           = "Nexu"
  metric_name         = "${each.key}-alerts"
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

# Works even when the server is too broken to report on itself. If the fault is
# in AWS hardware, EC2 also moves the server to a healthy host.
resource "aws_cloudwatch_metric_alarm" "server_down" {
  for_each            = var.environments
  alarm_name          = "nexu-${each.key}-server-down"
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed_System"
  dimensions          = { InstanceId = aws_instance.server[each.key].id }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  alarm_actions       = [aws_sns_topic.alerts.arn, "arn:aws:automate:${var.region}:ec2:recover"]
}
