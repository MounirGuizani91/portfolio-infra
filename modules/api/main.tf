# -----------------------------------------------------------------------------
# API : Lambda (image Docker Spring Boot natif + Lambda Web Adapter)
#       derrière une API Gateway HTTP, avec limites de requêtes.
#
# Le CODE est déployé par le pipeline de portfolio-api, pas par Terraform :
# Terraform crée la fonction avec une première image, puis ignore les
# changements d'image et de version (voir lifecycle).
# -----------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

locals {
  name = "${var.project}-${var.env}-api"

  # Limite de permissions créée par bootstrap/iam.tf : le rôle GitHub de
  # portfolio-infra ne peut créer que des rôles qui la portent.
  permissions_boundary_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/${var.project}-workload-boundary"
}

# --- Clé d'administration (endpoints /admin/*), stockée chiffrée dans SSM ----

resource "random_password" "admin_key" {
  length  = 48
  special = false
}

resource "aws_ssm_parameter" "admin_key" {
  name        = "/${var.project}/${var.env}/admin-key"
  description = "Clé de l'API d'administration (header X-Admin-Key)"
  type        = "SecureString"
  value       = random_password.admin_key.result
}

# --- Rôle d'exécution de la Lambda ------------------------------------------

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  name                 = "${local.name}-lambda"
  assume_role_policy   = data.aws_iam_policy_document.assume.json
  permissions_boundary = local.permissions_boundary_arn
}

resource "aws_iam_role_policy_attachment" "logs" {
  role       = aws_iam_role.lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

data "aws_iam_policy_document" "lambda" {
  # Opérations utilisées par DocumentRepository et MessageRepository
  # (TransactWriteItems exige aussi PutItem/DeleteItem sur chaque élément).
  statement {
    sid = "DynamoDb"
    actions = [
      "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem",
      "dynamodb:DeleteItem", "dynamodb:Query", "dynamodb:TransactWriteItems",
    ]
    resources = [var.table_arn, "${var.table_arn}/index/*"]
  }
  statement {
    sid       = "Content"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.content_bucket_arn}/*"]
  }
  # Sans ListBucket, S3 répond 403 (et non NoSuchKey) pour un objet absent :
  # S3ContentStore ne pourrait plus distinguer "pas de contenu" d'une erreur.
  statement {
    sid       = "ContentList"
    actions   = ["s3:ListBucket"]
    resources = [var.content_bucket_arn]
  }
  statement {
    sid       = "AdminKey"
    actions   = ["ssm:GetParameter"]
    resources = [aws_ssm_parameter.admin_key.arn]
  }
}

resource "aws_iam_role_policy" "lambda" {
  name   = "app"
  role   = aws_iam_role.lambda.id
  policy = data.aws_iam_policy_document.lambda.json
}

# --- Fonction Lambda ---------------------------------------------------------

resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${local.name}"
  retention_in_days = 14
}

resource "aws_lambda_function" "api" {
  function_name = local.name
  role          = aws_iam_role.lambda.arn
  package_type  = "Image"
  image_uri     = "${var.ecr_repository_url}:${var.initial_image_tag}"
  architectures = ["x86_64"]
  memory_size   = var.memory_mb
  timeout       = 15
  publish       = true

  # null = pas de limite dédiée. Sur un compte récent (limite de 10), laisser null.
  reserved_concurrent_executions = var.reserved_concurrency

  environment {
    variables = {
      SPRING_PROFILES_ACTIVE       = "aws"
      APP_TABLE_NAME               = var.table_name
      APP_CONTENT_BUCKET           = var.content_bucket_name
      APP_ADMIN_KEY_PARAM          = aws_ssm_parameter.admin_key.name
      AWS_LWA_PORT                 = "8080"
      AWS_LWA_READINESS_CHECK_PATH = "/health"
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda, aws_iam_role_policy_attachment.logs]

  lifecycle {
    ignore_changes = [image_uri] # c'est le pipeline de l'API qui déploie le code
  }
}

# Alias "live" : c'est lui que l'API Gateway appelle. Le pipeline le fait
# pointer vers la nouvelle version, et revient en arrière en cas d'échec.
resource "aws_lambda_alias" "live" {
  name             = "live"
  function_name    = aws_lambda_function.api.function_name
  function_version = aws_lambda_function.api.version

  lifecycle {
    ignore_changes = [function_version]
  }
}

# --- API Gateway HTTP --------------------------------------------------------

resource "aws_apigatewayv2_api" "http" {
  name          = local.name
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins = var.allowed_origins
    allow_methods = ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"]
    allow_headers = ["content-type", "x-admin-key"]
    max_age       = 3600
  }
}

resource "aws_apigatewayv2_integration" "lambda" {
  api_id                 = aws_apigatewayv2_api.http.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_alias.live.invoke_arn
  payload_format_version = "2.0"
  timeout_milliseconds   = 15000
}

resource "aws_apigatewayv2_route" "default" {
  api_id    = aws_apigatewayv2_api.http.id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http.id
  name        = "$default"
  auto_deploy = true

  # Anti-abus : au-delà, API Gateway renvoie 429 sans appeler la Lambda
  default_route_settings {
    throttling_burst_limit = var.throttle_burst
    throttling_rate_limit  = var.throttle_rate
  }
}

resource "aws_lambda_permission" "apigw" {
  statement_id  = "AllowApiGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api.function_name
  qualifier     = aws_lambda_alias.live.name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http.execution_arn}/*/*"
}
