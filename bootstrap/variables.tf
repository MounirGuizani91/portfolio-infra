variable "project" {
  description = "Préfixe de toutes les ressources"
  type        = string
  default     = "portfolio"
}

variable "region" {
  description = "Région AWS"
  type        = string
  default     = "eu-west-3"
}

variable "github_owner" {
  description = "Ton nom d'utilisateur GitHub (propriétaire des 3 repos)"
  type        = string
}

variable "github_owner_id" {
  description = "Identifiant numérique de ton compte GitHub (https://api.github.com/users/<pseudo>, champ id)"
  type        = number
}

variable "github_repo_ids" {
  description = "Identifiants numériques des repos infra, api et web (https://api.github.com/repos/<pseudo>/<repo>, champ id)"
  type        = map(number)
}

variable "alert_email" {
  description = "Adresse qui reçoit les alertes budget"
  type        = string
}

variable "budget_limit_usd" {
  description = "Budget mensuel en dollars"
  type        = number
  default     = 5
}
