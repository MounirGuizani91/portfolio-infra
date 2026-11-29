locals {
  env = "prod"

  # Même image que dev au départ (la même image est promue de dev vers prod).
  initial_image_tag = "bb4806cfd722"

  # Domaine perso gratuit (is-a.dev). attach_domain = true seulement une fois
  # le certificat ACM validé (voir modules/static-site/acm.tf).
  domain_name   = "mounirguizani.is-a.dev"
  attach_domain = false
}
