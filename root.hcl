# -----------------------------------------------------------------------------
# Configuration commune à TOUTES les unités Terragrunt :
#   - state distant dans S3 (une clé par dossier, verrouillage natif S3)
#   - provider AWS avec des tags par défaut
# Les versions (Terraform, providers) sont déclarées dans chaque module
# (modules/*/versions.tf), pour que tflint et terraform validate les voient.
# -----------------------------------------------------------------------------

locals {
  common = read_terragrunt_config(find_in_parent_folders("common.hcl"))
  env    = read_terragrunt_config(find_in_parent_folders("env.hcl"))

  project      = local.common.locals.project
  region       = local.common.locals.region
  state_bucket = local.common.locals.state_bucket
  env_name     = local.env.locals.env
}

remote_state {
  backend = "s3"
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
  config = {
    bucket       = local.state_bucket
    key          = "${path_relative_to_include()}/terraform.tfstate"
    region       = local.region
    encrypt      = true
    use_lockfile = true # verrouillage natif S3 (Terraform >= 1.10), sans DynamoDB
  }
}

generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    provider "aws" {
      region = "${local.region}"
      default_tags {
        tags = {
          project    = "${local.project}"
          env        = "${local.env_name}"
          managed-by = "terragrunt"
        }
      }
    }
  EOF
}

# Variables passées à tous les modules
inputs = {
  project = local.project
  env     = local.env_name
}
