# -----------------------------------------------------------------------------
# Registre ECR partagé dev/prod : la MÊME image est promue de dev vers prod.
# -----------------------------------------------------------------------------

resource "aws_ecr_repository" "api" {
  name                 = "${var.project}-api"
  image_tag_mutability = "IMMUTABLE" # un tag (= hash de commit) ne peut jamais être écrasé

  image_scanning_configuration {
    scan_on_push = true # scan de vulnérabilités de base, gratuit
  }

  encryption_configuration {
    encryption_type = "AES256"
  }
}

resource "aws_ecr_lifecycle_policy" "api" {
  repository = aws_ecr_repository.api.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Garder les ${var.keep_images} dernières images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = var.keep_images
      }
      action = { type = "expire" }
    }]
  })
}

data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

# Autorise le service Lambda à tirer les images de ce registre, uniquement
# pour les fonctions du projet dans ce compte (même forme que la politique que
# Lambda ajouterait lui-même, mais gérée ici pour éviter toute dérive).
data "aws_iam_policy_document" "lambda_pull" {
  statement {
    sid     = "LambdaPull"
    actions = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:sourceArn"
      values   = ["arn:aws:lambda:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:function:${var.project}-*"]
    }
  }
}

resource "aws_ecr_repository_policy" "api" {
  repository = aws_ecr_repository.api.name
  policy     = data.aws_iam_policy_document.lambda_pull.json
}
