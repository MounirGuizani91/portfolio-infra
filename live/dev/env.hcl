locals {
  env = "dev"

  # Tag de la première image poussée par portfolio-api (voir README, étape 5).
  # Ignoré par Terraform après la création de la Lambda.
  initial_image_tag = "bb4806cfd722"

  # Domaine perso gratuit (is-a.dev). attach_domain = true seulement une fois
  # le certificat ACM validé (voir modules/static-site/acm.tf).
  domain_name   = "dev.mounirguizani.is-a.dev"
  attach_domain = false
}
