# EN-US: Target region and cluster.
# PT-BR: Região e cluster alvo.
variable "region" {
  description = "Região AWS do cluster EKS."
  type        = string
}

variable "cluster_name" {
  description = "Nome do cluster EKS (saída cluster_name do kubernetes-aws-opentofu)."
  type        = string
}

# EN-US: An AWS account has only one GitHub OIDC provider. Set false if it already exists.
# PT-BR: Uma conta AWS tem um único provider OIDC do GitHub. Use false se ele já existir.
variable "create_github_oidc_provider" {
  description = "Cria o provider OIDC do GitHub Actions na conta."
  type        = bool
  default     = true
}

# EN-US: Cluster add-ons.
# PT-BR: Add-ons do cluster.
variable "install_metrics_server" {
  description = "Instala o add-on metrics-server (necessário para o HPA)."
  type        = bool
  default     = true
}

variable "install_ebs_csi_driver" {
  description = "Instala o add-on aws-ebs-csi-driver (volumes EBS para aplicações com estado)."
  type        = bool
  default     = true
}

# EN-US: Extra tags merged into every resource.
# PT-BR: Tags extras aplicadas a todos os recursos.
variable "tags" {
  description = "Tags adicionais aplicadas aos recursos."
  type        = map(string)
  default     = {}
}
