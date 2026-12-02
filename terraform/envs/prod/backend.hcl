# Single source of truth for the remote backend.
# Consumed by:  terraform init -backend-config backend.hcl
# (backend "s3" {} in backend.tf stays empty on purpose - no values are duplicated)
bucket         = "infra-automation-self-healing-app-tfstate-bucket"
key            = "envs/prod/terraform.tfstate"
region         = "ap-south-1"
dynamodb_table = "infra-automation-self-healing-app-tf-locks"
encrypt        = true
