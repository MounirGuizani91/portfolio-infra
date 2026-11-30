# -----------------------------------------------------------------------------
# Domaine perso (optionnel), en deux temps :
#   1. domain_name renseigné : création du certificat ACM, validation par DNS.
#      Les enregistrements à poser chez le fournisseur DNS sont dans l'output
#      certificate_validation (ici is-a.dev, donc pas de Route 53 : 0 €).
#   2. Certificat ISSUED : attach_domain = true -> alias + certificat sur CloudFront.
# CloudFront n'accepte que des certificats émis en us-east-1.
# -----------------------------------------------------------------------------

provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
  default_tags {
    tags = {
      project    = var.project
      env        = var.env
      managed-by = "terragrunt"
    }
  }
}

resource "aws_acm_certificate" "site" {
  count    = var.domain_name == null ? 0 : 1
  provider = aws.us_east_1

  domain_name       = var.domain_name
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}
