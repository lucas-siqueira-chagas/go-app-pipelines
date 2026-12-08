# EN-US: App identity: used for the role, the Kubernetes group and, by default, ECR and namespace.
# PT-BR: Identidade da aplicação: usada na role, no grupo do Kubernetes e, por padrão, no ECR e no namespace.
variable "name" {
  description = "Nome da aplicação (letras minúsculas, números e hífens)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]{0,40}[a-z0-9])?$", var.name))
    error_message = "Use letras minúsculas, números e hífens (até 42 caracteres)."
  }
}

variable "namespace" {
  description = "Namespace da aplicação no cluster; vazio usa o name."
  type        = string
  default     = ""
}

# EN-US: Target cluster (cluster_name output of kubernetes-aws-opentofu).
# PT-BR: Cluster alvo (saída cluster_name do kubernetes-aws-opentofu).
variable "cluster_name" {
  description = "Nome do cluster EKS."
  type        = string
}

# EN-US: GitHub repository allowed to push images and deploy (owner/name), and its branch.
# PT-BR: Repositório GitHub autorizado a enviar imagens e fazer deploy (dono/nome) e a branch dele.
variable "github_repository" {
  description = "Repositório GitHub da aplicação no formato dono/nome."
  type        = string
}

# EN-US: Numeric IDs for repositories with immutable OIDC subjects. Find them with:
# gh api repos/<owner>/<repo> -q '.owner.id, .id'
# PT-BR: IDs numéricos para repositórios com subject OIDC imutável. Descubra com:
# gh api repos/<dono>/<repo> -q '.owner.id, .id'
variable "github_owner_id" {
  description = "ID numérico do dono do repositório (subject imutável); null usa o formato antigo."
  type        = number
  default     = null
}

variable "github_repository_id" {
  description = "ID numérico do repositório (subject imutável); null usa o formato antigo."
  type        = number
  default     = null
}

variable "github_branch" {
  description = "Branch autorizada a enviar imagens e fazer deploy."
  type        = string
  default     = "main"
}

# EN-US: Image repository settings.
# PT-BR: Configurações do repositório de imagens.
variable "ecr_repository_name" {
  description = "Nome do repositório ECR; vazio usa o name."
  type        = string
  default     = ""
}

variable "ecr_keep_images" {
  description = "Quantas imagens manter no ECR; as mais antigas são apagadas."
  type        = number
  default     = 30
}

variable "ecr_force_delete" {
  description = "Permite apagar o repositório ECR mesmo com imagens (útil em ambientes de teste)."
  type        = bool
  default     = false
}

# EN-US: Extra tags merged into every resource.
# PT-BR: Tags extras aplicadas a todos os recursos.
variable "tags" {
  description = "Tags adicionais aplicadas aos recursos."
  type        = map(string)
  default     = {}
}
