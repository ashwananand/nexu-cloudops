output "server_ips" { value = { for env, ip in aws_eip.server : env => ip.public_ip } }
output "backup_bucket" { value = aws_s3_bucket.backups.bucket }
output "github_variables" {
  description = "Set these as variables on the matching GitHub environments"
  value = { for env, server in aws_instance.server : env => {
    AWS_REGION = var.region, AWS_DEPLOY_ROLE_ARN = aws_iam_role.deploy[env].arn, AWS_INSTANCE_ID = server.id
  } }
}
