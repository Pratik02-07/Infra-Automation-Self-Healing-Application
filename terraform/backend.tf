terraform {
  # Remote state: S3 bucket + DynamoDB lock table (create them once — see README).
  # Change bucket/table names if needed.
  backend "s3" {
    bucket         = "pratik-terraform-state"
    key            = "infrastructure-automation/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "pratik-terraform-lock"
    encrypt        = true
  }
}
