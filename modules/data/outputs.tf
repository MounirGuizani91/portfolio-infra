output "table_name" {
  value = aws_dynamodb_table.main.name
}

output "table_arn" {
  value = aws_dynamodb_table.main.arn
}

output "content_bucket_name" {
  value = aws_s3_bucket.content.bucket
}

output "content_bucket_arn" {
  value = aws_s3_bucket.content.arn
}
