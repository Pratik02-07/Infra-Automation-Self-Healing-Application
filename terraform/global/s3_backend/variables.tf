variable "aws_region" {
  description = "AWS region for the S3 state backend and DynamoDB lock table"
  type        = string
  default     = "ap-south-1"
}

variable "bucket_name" {
  description = "Globally unique name for the S3 remote state bucket"
  type        = string
  default     = "infra-automation-self-healing-app-tfstate-bucket"
}

variable "dynamodb_table_name" {
  description = "Name of the DynamoDB table for state locking"
  type        = string
  default     = "infra-automation-self-healing-app-tf-locks"
}
