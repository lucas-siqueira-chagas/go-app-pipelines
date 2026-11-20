# EN-US: Provider requirements. The caller configures the AWS provider (region of the cluster).
# PT-BR: Requisitos de providers. Quem chama o módulo configura o provider AWS (região do cluster).
terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.40, < 7.0"
    }
  }
}
