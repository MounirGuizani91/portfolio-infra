output "state_bucket" {
  description = "Bucket du state Terraform (à reporter dans live/common.hcl)"
  value       = aws_s3_bucket.tfstate.bucket
}

output "account_id" {
  value = local.account_id
}

output "github_role_arns" {
  description = "À mettre dans la variable AWS_ROLE_ARN de chaque repo GitHub"
  value       = { for k, r in aws_iam_role.github : k => r.arn }
}
