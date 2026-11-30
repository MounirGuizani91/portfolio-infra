output "repository_url" {
  value = aws_ecr_repository.api.repository_url
}

output "repository_name" {
  description = "Variable ECR_REPOSITORY du repo portfolio-api"
  value       = aws_ecr_repository.api.name
}
