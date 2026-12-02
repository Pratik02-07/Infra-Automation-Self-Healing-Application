variable "name" {
  description = "Instance short name (control, app1, app2)"
  type        = string
}

variable "role" {
  description = "control or app"
  type        = string

  validation {
    condition     = contains(["control", "app"], var.role)
    error_message = "role must be control or app."
  }
}
variable "env_name" {
  type = string
}
variable "vpc_id" {
  type = string
}
variable "subnet_id" {
  type = string
}
variable "security_group_ids" {
  type = list(string)
}
variable "iam_instance_profile" {
  type = string
}
variable "instance_type" {
  type = string
}
variable "key_name" {
  type    = string
  default = null
}
variable "termination_protection" {
  type    = bool
  default = false
}
variable "root_volume_size" {
  description = "Root EBS volume size in GiB (Docker images + monitoring data need more than the 8 GiB AMI default)"
  type        = number
  default     = 20

  validation {
    condition     = var.root_volume_size >= 8 && var.root_volume_size <= 100
    error_message = "root_volume_size must be between 8 and 100 GiB."
  }
}
variable "tags" { type = map(string) }
