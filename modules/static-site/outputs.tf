output "bucket_name" {
  description = "Variable S3_BUCKET du repo portfolio-web"
  value       = aws_s3_bucket.site.bucket
}

output "distribution_id" {
  description = "Variable CLOUDFRONT_ID du repo portfolio-web"
  value       = aws_cloudfront_distribution.site.id
}

output "cloudfront_domain" {
  description = "Cible du CNAME chez le fournisseur DNS"
  value       = aws_cloudfront_distribution.site.domain_name
}

output "site_url" {
  description = "Variable SITE_URL du repo portfolio-web"
  value       = var.attach_domain ? "https://${var.domain_name}" : "https://${aws_cloudfront_distribution.site.domain_name}"
}

output "site_origins" {
  description = "Origines autorisées en CORS par l'API (URL CloudFront + domaine perso)"
  value = compact([
    "https://${aws_cloudfront_distribution.site.domain_name}",
    var.attach_domain ? "https://${var.domain_name}" : "",
  ])
}

output "certificate_validation" {
  description = "Enregistrements DNS à créer pour valider le certificat ACM"
  value = [
    for o in try(aws_acm_certificate.site[0].domain_validation_options, []) : {
      name  = o.resource_record_name
      type  = o.resource_record_type
      value = o.resource_record_value
    }
  ]
}

output "certificate_status" {
  value = try(aws_acm_certificate.site[0].status, null)
}
