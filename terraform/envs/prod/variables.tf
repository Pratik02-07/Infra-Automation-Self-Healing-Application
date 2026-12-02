variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "ap-south-1"
}

variable "env_name" {
  description = "Environment name"
  type        = string
  default     = "prod"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.env_name)
    error_message = "env_name must be dev, staging, or prod."
  }
}

variable "owner" {
  description = "Owner tag value"
  type        = string
  default     = "pratik"
}

variable "key_name" {
  description = "EC2 key pair name for SSH break-glass access (optional; SSM Session Manager is preferred)"
  type        = string
  default     = null
}

variable "admin_cidr" {
  description = "CIDR allowed to SSH and reach Grafana/Prometheus/Alertmanager"
  type        = string
  default     = "0.0.0.0/0"

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0))
    error_message = "admin_cidr must be a valid CIDR block."
  }
}

variable "vpc_cidr" {
  description = "VPC CIDR"
  type        = string
  default     = "10.20.0.0/16"
}

variable "availability_zones" {
  description = "Two AZs for the public subnets"
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
}

variable "public_subnet_cidrs" {
  description = "Public subnet CIDRs (one per AZ)"
  type        = list(string)
  default     = ["10.20.1.0/24", "10.20.2.0/24"]
}

variable "instance_type_control" {
  description = "Control node instance type (runs Nginx + Prometheus + Grafana + Alertmanager)"
  type        = string
  default     = "t3.small"

  validation {
    condition     = contains(["t3.micro", "t3.small", "t3.medium"], var.instance_type_control)
    error_message = "Use t3.micro, t3.small, or t3.medium."
  }
}

variable "instance_type_app" {
  description = "App server instance type"
  type        = string
  default     = "t3.micro"

  validation {
    condition     = contains(["t3.micro", "t3.small", "t3.medium"], var.instance_type_app)
    error_message = "Use t3.micro, t3.small, or t3.medium."
  }
}

variable "app_port" {
  description = "Application port on app servers"
  type        = number
  default     = 8080
}

variable "node_exporter_port" {
  type    = number
  default = 9100
}

variable "cadvisor_port" {
  type    = number
  default = 8081
}

variable "grafana_port" {
  type    = number
  default = 3000
}

variable "prometheus_port" {
  type    = number
  default = 9090
}

variable "alertmanager_port" {
  type    = number
  default = 9093
}

variable "root_volume_size" {
  description = "Root EBS volume size in GiB for all nodes"
  type        = number
  default     = 20

  validation {
    condition     = var.root_volume_size >= 8 && var.root_volume_size <= 100
    error_message = "root_volume_size must be between 8 and 100 GiB."
  }
}

variable "enable_termination_protection" {
  description = "Enable EC2 termination protection (disable before terraform destroy)"
  type        = bool
  default     = false
}

variable "github_repo" {
  description = "GitHub repository (owner/repo) allowed to assume the OIDC deploy role, e.g. pratik/infra-platform"
  type        = string
  default     = null

  validation {
    condition     = var.github_repo == null ? true : can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repo))
    error_message = "github_repo must be in owner/repo format (not a URL)."
  }
}

variable "github_owner_id" {
  description = "Optional numeric GitHub owner ID for immutable OIDC sub claims (owner@id/repo@id)"
  type        = string
  default     = null
}

variable "github_repo_id" {
  description = "Optional numeric GitHub repository ID for immutable OIDC sub claims (owner@id/repo@id)"
  type        = string
  default     = null
}

variable "github_branch" {
  description = "Branch allowed to trigger GitHub Actions OIDC deployments"
  type        = string
  default     = "main"
}

variable "create_github_oidc_provider" {
  description = "Create the GitHub OIDC provider in AWS IAM (set false if it already exists in this account)"
  type        = bool
  default     = true
}
