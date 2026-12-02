terraform {
  # Partial configuration: bucket/key/region/lock table live in backend.hcl,
  # so the backend names exist in exactly one file.
  backend "s3" {}
}
