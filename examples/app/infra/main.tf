# EN-US: AWS side of one app: ECR repository, GitHub Actions role and cluster access.
# PT-BR: Lado AWS de uma aplicação: repositório ECR, role do GitHub Actions e acesso ao cluster.
terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.40, < 7.0"
    }
  }
}

variable "region" {
  description = "Região AWS do cluster EKS."
  type        = string
}

variable "cluster_name" {
  description = "Nome do cluster EKS."
  type        = string
}

provider "aws" {
  region = var.region
}

# EN-US: Pin the module to the same tag as the workflows.
# PT-BR: Fixe o módulo na mesma tag dos workflows.
module "app" {
  source = "git::https://github.com/lucas-siqueira-chagas/go-app-pipelines.git//infra/modules/go-app?ref=v1"

  name              = "hello"
  cluster_name      = var.cluster_name
  github_repository = "lucas-siqueira-chagas/hello"

  # EN-US: Repositories with immutable OIDC subjects (gh api repos/<owner>/<repo>/actions/oidc/customization/sub
  # shows "use_immutable_subject": true) need the numeric IDs: gh api repos/<owner>/<repo> -q '.owner.id, .id'
  # PT-BR: Repositórios com subject OIDC imutável (gh api repos/<dono>/<repo>/actions/oidc/customization/sub
  # mostra "use_immutable_subject": true) precisam dos IDs numéricos: gh api repos/<dono>/<repo> -q '.owner.id, .id'
  github_owner_id      = 167838009
  github_repository_id = 1234567890
}

# EN-US: Repository variables for the pipeline (Settings > Secrets and variables > Actions).
# PT-BR: Variáveis do repositório para a pipeline (Settings > Secrets and variables > Actions).
output "github_actions_variables" {
  value = {
    AWS_REGION     = var.region
    AWS_ROLE_ARN   = module.app.role_arn
    ECR_REPOSITORY = module.app.ecr_repository_name
    CLUSTER_NAME   = var.cluster_name
  }
}

# EN-US: Apply once: terraform output -raw deployer_rbac_manifest | kubectl apply -f -
# PT-BR: Aplique uma vez: terraform output -raw deployer_rbac_manifest | kubectl apply -f -
output "deployer_rbac_manifest" {
  value = module.app.deployer_rbac_manifest
}
