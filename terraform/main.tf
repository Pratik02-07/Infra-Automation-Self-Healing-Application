locals {
  common_tags = {
    Environment = var.env_name
    Project     = "infrastructure-automation-capstone"
    ManagedBy   = "terraform"
  }

  # 1 control node + 2 app servers (capstone architecture)
  instances = {
    control = {
      role          = "control"
      instance_type = var.instance_type_control
      subnet_index  = 0
    }
    app1 = {
      role          = "app"
      instance_type = var.instance_type_app
      subnet_index  = 0
    }
    app2 = {
      role          = "app"
      instance_type = var.instance_type_app
      subnet_index  = 1
    }
  }
}

module "vpc" {
  source = "./modules/vpc"

  env_name       = var.env_name
  cidr_block     = var.vpc_cidr
  azs            = var.availability_zones
  public_subnets = var.public_subnet_cidrs
  tags           = local.common_tags
}

module "security_groups" {
  source = "./modules/security_groups"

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
  source = "./modules/iam"

  env_name                    = var.env_name
  tags                        = local.common_tags
  github_repo                 = var.github_repo
  github_branch               = var.github_branch
  create_github_oidc_provider = var.create_github_oidc_provider
}

module "ec2" {
  source   = "./modules/ec2"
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
