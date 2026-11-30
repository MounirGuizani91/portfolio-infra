# -----------------------------------------------------------------------------
# BOOTSTRAP : lancé UNE SEULE FOIS depuis ton PC, avec tes identifiants AWS.
#
# Il crée ce dont les pipelines ont besoin pour exister :
#   - le bucket S3 du state Terraform (versionné, chiffré, privé)
#   - le fournisseur OIDC GitHub (AWS fait confiance aux jetons GitHub)
#   - un rôle IAM par repo, limité à son périmètre
#   - une alerte budget
#
# Son propre state reste en local (bootstrap/terraform.tfstate) : c'est
# normal, le bucket de state n'existe pas encore quand on le lance.
# Garde ce fichier en lieu sûr (il est ignoré par git).
# -----------------------------------------------------------------------------

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      project    = var.project
      managed-by = "terraform"
      component  = "bootstrap"
    }
  }
}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id

  # Pour chaque repo : identifiants du claim "sub" du jeton OIDC et contextes
  # GitHub autorisés à endosser le rôle, limités à ce que font réellement les pipelines.
  #
  # GitHub émet désormais un "sub" avec les identifiants numériques immuables :
  #   repo:Proprio@123456/repo@789012:environment:dev
  # Un repo supprimé puis recréé sous le même nom n'a donc PAS accès au rôle.
  # Le format classique (repo:Proprio/repo:…) reste accepté pour compatibilité.
  contexts = {
    infra = ["pull_request", "ref:refs/heads/main", "environment:dev", "environment:prod"]
    api   = ["ref:refs/heads/main", "environment:dev", "environment:prod"]
    web   = ["environment:dev", "environment:prod"]
  }
  repos = {
    for k, ctx in local.contexts : k => {
      prefixes = [
        "repo:${var.github_owner}@${var.github_owner_id}/${var.project}-${k}@${var.github_repo_ids[k]}",
        "repo:${var.github_owner}/${var.project}-${k}",
      ]
      contexts = ctx
    }
  }
}

# --- State Terraform ---------------------------------------------------------

resource "aws_s3_bucket" "tfstate" {
  bucket = "${var.project}-tfstate-${local.account_id}"
}

resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket                  = aws_s3_bucket.tfstate.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Refuse tout accès au state hors HTTPS
data "aws_iam_policy_document" "tfstate" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.tfstate.arn, "${aws_s3_bucket.tfstate.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  policy = data.aws_iam_policy_document.tfstate.json

  depends_on = [aws_s3_bucket_public_access_block.tfstate]
}

# Supprime les vieilles versions du state au bout de 90 jours (coût ~0)
resource "aws_s3_bucket_lifecycle_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  rule {
    id     = "expire-old-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

# --- OIDC GitHub -------------------------------------------------------------

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # AWS ne vérifie plus ces empreintes pour GitHub, mais le champ reste accepté.
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]
}

# Politique de confiance : seul le repo indiqué, et seulement depuis les
# contextes listés plus haut (PR, branche main, environnements dev/prod).
data "aws_iam_policy_document" "trust" {
  for_each = local.repos

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = flatten([for p in each.value.prefixes : [for c in each.value.contexts : "${p}:${c}"]])
    }
  }
}

resource "aws_iam_role" "github" {
  for_each             = local.repos
  name                 = "${var.project}-github-${each.key}"
  assume_role_policy   = data.aws_iam_policy_document.trust[each.key].json
  max_session_duration = 3600
}
