variable "project" {
  type = string
}

variable "env" {
  type = string
}

# Répartition du quota gratuit (25/25 au total sur le compte et la région).
# dev + prod doivent tenir ensemble dans ces 25 unités.
variable "table_rcu" {
  type    = number
  default = 5
}

variable "table_wcu" {
  type    = number
  default = 5
}

variable "gsi_rcu" {
  type    = number
  default = 5
}

variable "gsi_wcu" {
  type    = number
  default = 5
}

variable "enable_pitr" {
  type    = bool
  default = false
}
