variable "project" {
  type = string
}

variable "keep_images" {
  description = "Nombre d'images conservées (les plus anciennes sont supprimées)"
  type        = number
  default     = 10
}
