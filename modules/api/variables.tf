variable "project" {
  type = string
}

variable "env" {
  type = string
}

variable "ecr_repository_url" {
  type = string
}

variable "initial_image_tag" {
  description = "Tag de la toute première image (hash de commit poussé par portfolio-api). Ignoré ensuite."
  type        = string
}

variable "table_name" {
  type = string
}

variable "table_arn" {
  type = string
}

variable "content_bucket_name" {
  type = string
}

variable "content_bucket_arn" {
  type = string
}

variable "allowed_origins" {
  description = "Origines autorisées (CORS) : l'URL du site"
  type        = list(string)
}

variable "memory_mb" {
  type    = number
  default = 512
}

variable "reserved_concurrency" {
  type    = number
  default = null
}

variable "throttle_rate" {
  description = "Requêtes par seconde autorisées en régime normal"
  type        = number
  default     = 10
}

variable "throttle_burst" {
  description = "Pic de requêtes autorisé"
  type        = number
  default     = 20
}
