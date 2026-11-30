# -----------------------------------------------------------------------------
# Droits de chaque rôle GitHub (principe du moindre privilège)
# -----------------------------------------------------------------------------

locals {
  # Noms des ressources créées par portfolio-infra (cf. modules/) :
  # fonction "portfolio-<env>-api", bucket "portfolio-<env>-site-<compte>"...
  envs               = ["dev", "prod"]
  lambda_arns        = [for e in local.envs : "arn:aws:lambda:${var.region}:${local.account_id}:function:${var.project}-${e}-api"]
  ecr_repo_arn       = "arn:aws:ecr:${var.region}:${local.account_id}:repository/${var.project}-api"
  site_bucket_arns   = [for e in local.envs : "arn:aws:s3:::${var.project}-${e}-site-${local.account_id}"]
  workload_role_arns = [for e in local.envs : "arn:aws:iam::${local.account_id}:role/${var.project}-${e}-*"]
}

# --- portfolio-infra : crée l'infra ------------------------------------------
# PowerUserAccess = tout sauf IAM / Organizations / Account. On ajoute juste ce
# qu'il faut d'IAM pour les rôles des Lambda ("portfolio-dev-*", "portfolio-prod-*"),
# et uniquement s'ils portent la limite de permissions ci-dessous : le pipeline
# ne peut donc pas fabriquer un rôle plus puissant que lui (pas d'escalade de
# privilèges), ni toucher aux rôles GitHub "portfolio-github-*".

resource "aws_iam_role_policy_attachment" "infra_poweruser" {
  role       = aws_iam_role.github["infra"].name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

# Limite de permissions (permissions boundary) imposée aux rôles créés par le
# pipeline. C'est un plafond, pas une attribution : les droits réels restent ceux
# de la politique de chaque rôle (voir modules/api). Le plafond = "tout sauf IAM",
# c'est-à-dire jamais plus que le pipeline lui-même.
data "aws_iam_policy_document" "workload_boundary" {
  statement {
    sid         = "NoIamEscalation"
    not_actions = ["iam:*", "organizations:*", "account:*"]
    resources   = ["*"]
  }
}

resource "aws_iam_policy" "workload_boundary" {
  name        = "${var.project}-workload-boundary"
  description = "Plafond de droits des rôles créés par portfolio-infra"
  policy      = data.aws_iam_policy_document.workload_boundary.json
}

data "aws_iam_policy_document" "infra_iam" {
  statement {
    sid = "ChangeRolesOnlyWithBoundary"
    actions = [
      "iam:CreateRole", "iam:PutRolePermissionsBoundary",
      "iam:PutRolePolicy", "iam:DeleteRolePolicy",
      "iam:AttachRolePolicy", "iam:DetachRolePolicy",
    ]
    resources = local.workload_role_arns
    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.workload_boundary.arn]
    }
  }
  statement {
    sid = "ManageProjectRoles"
    actions = [
      "iam:GetRole", "iam:DeleteRole", "iam:UpdateRole", "iam:UpdateRoleDescription",
      "iam:UpdateAssumeRolePolicy", "iam:TagRole", "iam:UntagRole", "iam:ListRoleTags",
      "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
    ]
    resources = local.workload_role_arns
  }
  statement {
    sid       = "PassRolesToLambdaOnly"
    actions   = ["iam:PassRole"]
    resources = local.workload_role_arns
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }
  statement {
    sid       = "ReadOnlyIam"
    actions   = ["iam:GetPolicy", "iam:GetPolicyVersion", "iam:ListPolicyVersions"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "infra_iam" {
  name   = "project-iam"
  role   = aws_iam_role.github["infra"].id
  policy = data.aws_iam_policy_document.infra_iam.json
}

# --- portfolio-api : pousse l'image et met à jour la Lambda ------------------
# Actions utilisées par .github/workflows/deploy.yml et scripts/deploy-lambda.sh :
# ecr-login, docker push, wait image-scan-complete, describe-image-scan-findings,
# get-function, get-alias, update-function-code, wait function-updated-v2,
# publish-version, wait function-active-v2, update-alias.

data "aws_iam_policy_document" "api" {
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid = "EcrPush"
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage",
      "ecr:DescribeImageScanFindings",
    ]
    resources = [local.ecr_repo_arn]
  }
  # Exigé par Lambda de l'appelant d'update-function-code avec une image ECR
  statement {
    sid = "EcrReadForLambda"
    actions = [
      "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:GetRepositoryPolicy",
      "ecr:DescribeImages", # le pipeline saute le build si l'image du commit existe déjà
    ]
    resources = [local.ecr_repo_arn]
  }
  statement {
    sid = "LambdaDeploy"
    actions = [
      "lambda:GetFunction", "lambda:GetFunctionConfiguration",
      "lambda:UpdateFunctionCode", "lambda:PublishVersion",
      "lambda:GetAlias", "lambda:UpdateAlias",
    ]
    # Fonction, versions publiées et alias (ARN qualifiés ":<version>", ":live")
    resources = concat(local.lambda_arns, [for a in local.lambda_arns : "${a}:*"])
  }
}

resource "aws_iam_role_policy" "api" {
  name   = "deploy-api"
  role   = aws_iam_role.github["api"].id
  policy = data.aws_iam_policy_document.api.json
}

# --- portfolio-web : publie le site ------------------------------------------
# aws s3 sync --delete, cloudfront create-invalidation, wait invalidation-completed

data "aws_iam_policy_document" "web" {
  statement {
    sid       = "ListSiteBuckets"
    actions   = ["s3:ListBucket"]
    resources = local.site_bucket_arns
  }
  statement {
    sid       = "WriteSiteObjects"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = [for b in local.site_bucket_arns : "${b}/*"]
  }
  statement {
    sid       = "InvalidateCache"
    actions   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
    resources = ["arn:aws:cloudfront::${local.account_id}:distribution/*"]
  }
}

resource "aws_iam_role_policy" "web" {
  name   = "deploy-web"
  role   = aws_iam_role.github["web"].id
  policy = data.aws_iam_policy_document.web.json
}

# --- Alerte budget -----------------------------------------------------------

resource "aws_budgets_budget" "monthly" {
  name         = "${var.project}-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.budget_limit_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 50
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
  }
}
