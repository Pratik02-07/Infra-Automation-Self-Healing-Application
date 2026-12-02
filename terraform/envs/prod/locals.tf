locals {
  # The one and only tag map (see providers.tf default_tags).
  common_tags = {
    Project     = "infrastructure-automation-capstone"
    Environment = var.env_name
    ManagedBy   = "terraform"
    Owner       = var.owner
  }

  # 1 control node + 2 app servers (capstone architecture).
  # Adding a server = adding one block here; the ec2 module is instantiated
  # per entry via for_each.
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
