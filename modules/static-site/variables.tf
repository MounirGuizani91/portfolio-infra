variable "project" {
  type = string
}

variable "env" {
  type = string
}

variable "domain_name" {
  description = "Nom de domaine perso (ex. mounirguizani.is-a.dev). null = URL CloudFront seule."
  type        = string
  default     = null
}

variable "attach_domain" {
  description = "Rattacher le domaine à CloudFront. Ne passer à true qu'une fois le certificat ACM validé (statut ISSUED)."
  type        = bool
  default     = false

  validation {
    condition     = !var.attach_domain || var.domain_name != null
    error_message = "attach_domain = true exige domain_name."
  }
}
