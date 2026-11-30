# -----------------------------------------------------------------------------
# Données : table DynamoDB unique (single-table design) + bucket de contenu
#
# Coût : 0 €. La table est en mode PROVISIONNÉ, sans auto-scaling, pour rester
# dans le quota gratuit permanent (25 RCU / 25 WCU au total, table + index).
# Au-delà, DynamoDB refuse les requêtes (throttling) au lieu de facturer.
# -----------------------------------------------------------------------------

data "aws_caller_identity" "current" {}

resource "aws_dynamodb_table" "main" {
  name           = "${var.project}-${var.env}"
  billing_mode   = "PROVISIONED"
  read_capacity  = var.table_rcu
  write_capacity = var.table_wcu
  hash_key       = "PK"
  range_key      = "SK"

  attribute {
    name = "PK"
    type = "S"
  }
  attribute {
    name = "SK"
    type = "S"
  }
  attribute {
    name = "GSI1PK"
    type = "S"
  }
  attribute {
    name = "GSI1SK"
    type = "S"
  }

  # Listes triées : missions par date, articles publiés, nouveaux messages…
  global_secondary_index {
    name            = "GSI1"
    hash_key        = "GSI1PK"
    range_key       = "GSI1SK"
    projection_type = "ALL"
    read_capacity   = var.gsi_rcu
    write_capacity  = var.gsi_wcu
  }

  # Les quotas (chatbot, anti-spam) expirent tout seuls, gratuitement
  ttl {
    attribute_name = "ttl"
    enabled        = true
  }

  server_side_encryption {
    enabled = true
  }

  deletion_protection_enabled = var.env == "prod"

  # Sauvegarde continue : payante, activée seulement si demandé
  point_in_time_recovery {
    enabled = var.enable_pitr
  }
}

# Contenu lourd hors DynamoDB : texte Markdown des articles, images
resource "aws_s3_bucket" "content" {
  bucket        = "${var.project}-${var.env}-content-${data.aws_caller_identity.current.account_id}"
  force_destroy = var.env != "prod"
}

resource "aws_s3_bucket_public_access_block" "content" {
  bucket                  = aws_s3_bucket.content.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "content" {
  bucket = aws_s3_bucket.content.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Refuse tout accès hors HTTPS
data "aws_iam_policy_document" "content" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.content.arn, "${aws_s3_bucket.content.arn}/*"]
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

resource "aws_s3_bucket_policy" "content" {
  bucket = aws_s3_bucket.content.id
  policy = data.aws_iam_policy_document.content.json

  depends_on = [aws_s3_bucket_public_access_block.content]
}

resource "aws_s3_bucket_versioning" "content" {
  bucket = aws_s3_bucket.content.id
  versioning_configuration {
    status = "Enabled"
  }
}
