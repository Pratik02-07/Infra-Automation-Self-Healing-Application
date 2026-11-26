variable "env_name" { type = string }
variable "tags" { type = map(string) }

variable "project_tag" {
  type    = string
  default = "infrastructure-automation-capstone"
}

variable "github_repo" {
  type    = string
  default = null
}

variable "github_branch" {
  type    = string
  default = "main"
}

variable "create_github_oidc_provider" {
  type    = bool
  default = true
}
