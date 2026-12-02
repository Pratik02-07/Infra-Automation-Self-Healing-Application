# Module wiring only - no resources are declared in an environment root.
# Variable declarations: variables.tf | Values: terraform.tfvars
# Tags: locals.tf | Provider: providers.tf | Backend: backend.hcl

module "vpc" {
  source = "../../modules/vpc"

  env_name       = var.env_name
  cidr_block     = var.vpc_cidr
  azs            = var.availability_zones
  public_subnets = var.public_subnet_cidrs
  tags           = local.common_tags
}

module "security_groups" {
  source = "../../modules/security_groups"

  env_name           = var.env_name
  vpc_id             = module.vpc.vpc_id
  admin_cidr         = var.admin_cidr
  app_port           = var.app_port
  node_exporter_port = var.node_exporter_port
  cadvisor_port      = var.cadvisor_port
  grafana_port       = var.grafana_port
  prometheus_port    = var.prometheus_port
  alertmanager_port  = var.alertmanager_port
  tags               = local.common_tags
}

module "iam" {
  source = "../../modules/iam"

  env_name                    = var.env_name
  project_tag                 = local.common_tags.Project
  tags                        = local.common_tags
  github_repo                 = var.github_repo
  github_owner_id             = var.github_owner_id
  github_repo_id              = var.github_repo_id
  github_branch               = var.github_branch
  create_github_oidc_provider = var.create_github_oidc_provider
}

module "ec2" {
  source   = "../../modules/ec2"
  for_each = local.instances

  name                   = each.key
  role                   = each.value.role
  env_name               = var.env_name
  vpc_id                 = module.vpc.vpc_id
  subnet_id              = module.vpc.public_subnet_ids[each.value.subnet_index]
  security_group_ids     = each.value.role == "control" ? [module.security_groups.control_sg_id] : [module.security_groups.app_sg_id]
  iam_instance_profile   = module.iam.instance_profile_name
  instance_type          = each.value.instance_type
  key_name               = var.key_name
  root_volume_size       = var.root_volume_size
  termination_protection = var.enable_termination_protection

  tags = merge(local.common_tags, {
    Name = "${var.env_name}-${each.key}"
    Role = each.value.role
  })
}
