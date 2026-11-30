output "api_url" {
  description = "Variable API_URL des repos portfolio-api et portfolio-web"
  value       = aws_apigatewayv2_api.http.api_endpoint
}

output "lambda_name" {
  description = "Variable LAMBDA_NAME du repo portfolio-api"
  value       = aws_lambda_function.api.function_name
}

output "admin_key_parameter" {
  description = "Lire la clé : aws ssm get-parameter --with-decryption --name <valeur>"
  value       = aws_ssm_parameter.admin_key.name
}
