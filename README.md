# portfolio-infra

Infrastructure AWS du portfolio, 100 % en code avec **Terraform + Terragrunt**.

![ci](https://github.com/OWNER/portfolio-infra/actions/workflows/ci.yml/badge.svg)
![deploy](https://github.com/OWNER/portfolio-infra/actions/workflows/deploy.yml/badge.svg)

## Architecture

```
Visiteur ──► CloudFront ──► S3 (site Angular prérendu)
   │
   └──────► API Gateway HTTP ──► Lambda "live" (Spring Boot natif, image ECR)
                                      ├──► DynamoDB (table unique)
                                      ├──► S3 contenu (Markdown, images)
                                      └──► SSM (clé d'admin chiffrée)

GitHub Actions ──OIDC──► rôles IAM dédiés (aucune clé AWS stockée)
```

| Dossier | Contenu |
|---|---|
| `bootstrap/` | Lancé une seule fois à la main : bucket de state, OIDC GitHub, rôles IAM, limite de permissions, budget |
| `modules/static-site` | Bucket S3 privé + CloudFront (OAC, en-têtes de sécurité, réécriture `index.html`, page 404) |
| `modules/data` | Table DynamoDB (mode provisionné, quota gratuit) + bucket de contenu |
| `modules/ecr` | Registre d'images : tags immuables, scan à chaque push, cycle de vie |
| `modules/api` | Lambda + alias `live` + API Gateway HTTP (CORS, limites de requêtes) + clé d'admin SSM |
| `live/shared` | Le registre ECR, partagé : la même image est promue de dev vers prod |
| `live/dev`, `live/prod` | Les deux environnements (`data`, `site`, `api`) |
| `.github/actions/setup` | Action commune : installe Terraform/Terragrunt et se connecte à AWS par OIDC |

## Sécurité

- **Aucune clé AWS** dans GitHub : chaque repo endosse son propre rôle par OIDC, et
  seulement depuis ses contextes réels (branche `main`, environnements `dev`/`prod`,
  pull requests pour le plan de l'infra).
- **Moindre privilège** : le rôle de `portfolio-api` ne peut que pousser dans son
  registre et mettre à jour ses deux fonctions ; celui de `portfolio-web` ne peut
  qu'écrire dans les deux buckets du site et invalider le cache.
- **Pas d'escalade de privilèges** : le rôle de l'infra (PowerUser) ne peut créer que
  des rôles `portfolio-dev-*` / `portfolio-prod-*` portant la limite de permissions
  `portfolio-workload-boundary` (tout sauf IAM).
- Buckets **privés** (Block Public Access), chiffrés, accès **HTTPS uniquement** ;
  le site n'est lisible que par CloudFront (OAC).

## Coût

Conçu pour rester dans les quotas gratuits : environ **0 à 1 €/mois** pour l'infra
(hors nom de domaine). Garde-fous : DynamoDB provisionné sans auto-scaling
(5 + 5 unités par environnement, 20/25 au total), throttling API Gateway,
alerte budget à 5 $.

## Mise en route

### Prérequis sur ton PC
- Terraform ≥ 1.10 et Terragrunt ≥ 1.0 (syntaxe `terragrunt run --all`)
- AWS CLI connecté à ton compte avec des droits administrateur
  (`aws sts get-caller-identity` doit répondre)

### 1. Bootstrap (une seule fois)
```bash
cd bootstrap
cp terraform.tfvars.example terraform.tfvars   # remplis ton pseudo GitHub et ton e-mail
terraform init
terraform apply
terraform output                               # state_bucket, github_role_arns
```
Le fichier `bootstrap/terraform.tfstate` reste sur ton PC (ignoré par git) : garde-le précieusement.

> Si le compte possède déjà un fournisseur OIDC `token.actions.githubusercontent.com`,
> importe-le d'abord : `terraform import aws_iam_openid_connect_provider.github
> arn:aws:iam::<ACCOUNT_ID>:oidc-provider/token.actions.githubusercontent.com`.

### 2. Reporter le bucket de state
Dans `live/common.hcl`, remplace `state_bucket` par la sortie `state_bucket`.
**Ne pousse pas encore sur `main`** : le pipeline essaierait de créer les Lambda,
qui n'ont pas encore d'image (étape 5).

### 3. Configurer les 3 repos GitHub
Dans chaque repo, **Settings → Secrets and variables → Actions → Variables** :

| Repo | Variable | Valeur |
|---|---|---|
| les 3 | `AWS_REGION` | `eu-west-3` |
| portfolio-infra | `AWS_ROLE_ARN` | sortie `github_role_arns["infra"]` |
| portfolio-api | `AWS_ROLE_ARN` | sortie `github_role_arns["api"]` |
| portfolio-api | `ECR_REPOSITORY` | `portfolio-api` |
| portfolio-web | `AWS_ROLE_ARN` | sortie `github_role_arns["web"]` |

Puis, dans chaque repo, **Settings → Environments** : crée `dev` et `prod`.
- sur `prod`, coche **Required reviewers** (toi) : le pipeline attendra ta validation ;
- sur les deux, limite **Deployment branches and tags** à `main` : les rôles AWS
  acceptent les jobs de ces environnements, il faut donc que seul `main` puisse y déployer.

### 4. Créer le registre d'images (depuis ton PC)
```bash
cd live/shared
terragrunt run --all -- apply
terragrunt run --all -- output      # repository_name = portfolio-api
```

### 5. Première image de l'API
Pousse le repo `portfolio-api` sur `main` : son pipeline construit l'image et la pousse
dans ECR. La Lambda n'existe pas encore, l'étape de déploiement est donc ignorée.
Copie le tag de l'image (les 12 premiers caractères du commit, affichés dans le résumé
du job) dans `initial_image_tag` de `live/dev/env.hcl` **et** `live/prod/env.hcl`.

### 6. Dev puis prod
Committe `live/common.hcl` et les deux `env.hcl`, puis pousse sur `main` : le pipeline
applique `shared`, puis `dev`, puis attend ta validation pour `prod`.

Récupère ensuite les sorties de chaque environnement (exemple pour `dev`) :
```bash
(cd live/dev/api  && terragrunt output)   # api_url, lambda_name, admin_key_parameter
(cd live/dev/site && terragrunt output)   # bucket_name, distribution_id, site_url
```
et renseigne-les comme **variables d'environnement** GitHub (Settings → Environments → `dev` / `prod`) :

| Repo | Environnement | Variable | Sortie |
|---|---|---|---|
| portfolio-api | `dev`, `prod` | `LAMBDA_NAME` | `lambda_name` de `live/<env>/api` |
| portfolio-api | `dev`, `prod` | `API_URL` | `api_url` de `live/<env>/api` |
| portfolio-web | `dev`, `prod` | `API_URL` | `api_url` de `live/<env>/api` |
| portfolio-web | `dev`, `prod` | `S3_BUCKET` | `bucket_name` de `live/<env>/site` |
| portfolio-web | `dev`, `prod` | `CLOUDFRONT_ID` | `distribution_id` de `live/<env>/site` |
| portfolio-web | `dev`, `prod` | `SITE_URL` | `site_url` de `live/<env>/site` |

Les Lambda tournent déjà avec l'image initiale (alias `live` sur la version 1) :
les prochains commits de `portfolio-api` seront déployés par son pipeline (nouvelle
version, bascule de l'alias, test de `/health`). Lance enfin le pipeline de
`portfolio-web` (**Actions → deploy → Run workflow**) pour publier le site.

## Pipelines

| Workflow | Quand | Quoi |
|---|---|---|
| `ci.yml` | pull request | fmt (Terraform + Terragrunt), tflint, checkov, plan de chaque pile (affiché dans le résumé du job) |
| `deploy.yml` | push sur `main` | apply `shared` → `dev` → validation → `prod` |
| `drift.yml` | chaque nuit | plan de `shared` et `prod` : échoue si AWS a été modifié à la main |

## Lire la clé d'administration
```bash
aws ssm get-parameter --with-decryption --name /portfolio/prod/admin-key --query Parameter.Value --output text
```
