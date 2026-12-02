provider "aws" {
  region = var.aws_region

  # One tag map, applied by the provider to EVERY resource - including the
  # resources created inside modules. Modules only add resource-specific
  # tags such as Name or Role.
  default_tags {
    tags = local.common_tags
  }
}
