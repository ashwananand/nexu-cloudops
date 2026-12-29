variable "region" {
  type    = string
  default = "ap-south-1" # Mumbai
}

variable "domain" {
  type        = string
  description = "Domain that already has a Route 53 hosted zone, e.g. example.com"
}

variable "environments" {
  type = map(object({ instance_type = string, disk_gb = number }))
  default = {
    staging    = { instance_type = "t3a.small", disk_gb = 20 }
    production = { instance_type = "t3a.medium", disk_gb = 40 }
  }
}

variable "github_repository" {
  type        = string
  description = "owner/name of the repository that may deploy"
}

variable "alert_email" {
  type = string
}

variable "ssh_allowed_cidrs" {
  type        = list(string)
  default     = []
  description = "Addresses that may use SSH, e.g. [\"203.0.113.7/32\"]. Leave empty to use SSM only."
}
