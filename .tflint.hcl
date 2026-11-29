# Règles Terraform recommandées (plugin intégré à tflint).
# Option : ajouter le plugin "aws" (tflint-ruleset-aws) pour des règles spécifiques AWS.
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}
