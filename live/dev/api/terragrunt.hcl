include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${dirname(find_in_parent_folders("root.hcl"))}/modules/api"
}

locals {
  env = read_terragrunt_config(find_in_parent_folders("env.hcl"))
}

dependency "ecr" {
  config_path = "../../shared/ecr"
  mock_outputs = {
    repository_url = "000000000000.dkr.ecr.eu-west-3.amazonaws.com/portfolio-api"
  }
  mock_outputs_allowed_terraform_commands = ["validate", "plan"]
}

dependency "data" {
  config_path = "../data"
  mock_outputs = {
    table_name          = "mock-table"
    table_arn           = "arn:aws:dynamodb:eu-west-3:000000000000:table/mock-table"
    content_bucket_name = "mock-bucket"
    content_bucket_arn  = "arn:aws:s3:::mock-bucket"
  }
  mock_outputs_allowed_terraform_commands = ["validate", "plan"]
}

dependency "site" {
  config_path = "../site"
  mock_outputs = {
    site_url     = "https://mock.cloudfront.net"
    site_origins = ["https://mock.cloudfront.net"]
  }
  mock_outputs_allowed_terraform_commands = ["validate", "plan"]
}

inputs = {
  ecr_repository_url  = dependency.ecr.outputs.repository_url
  initial_image_tag   = local.env.locals.initial_image_tag
  table_name          = dependency.data.outputs.table_name
  table_arn           = dependency.data.outputs.table_arn
  content_bucket_name = dependency.data.outputs.content_bucket_name
  content_bucket_arn  = dependency.data.outputs.content_bucket_arn
  allowed_origins     = concat(dependency.site.outputs.site_origins, ["http://localhost:4200"])
}
