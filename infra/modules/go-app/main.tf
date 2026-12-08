# EN-US: Everything one Go app needs to use the reusable pipelines: an ECR repository, an IAM
# role that only the app's GitHub repository can assume (OIDC), and access to its namespace in
# the EKS cluster.
# PT-BR: Tudo o que uma aplicação Go precisa para usar as pipelines reutilizáveis: um repositório
# ECR, uma role IAM que só o repositório GitHub da aplicação pode assumir (OIDC) e acesso ao
# namespace dela no cluster EKS.

# EN-US: Cluster and GitHub OIDC provider (created once per account by infra/platform).
# PT-BR: Cluster e provider OIDC do GitHub (criado uma vez por conta pelo infra/platform).
data "aws_eks_cluster" "this" {
  name = var.cluster_name
}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

# EN-US: Shared names and tags.
# PT-BR: Nomes e tags compartilhados.
locals {
  ecr_repository_name = coalesce(var.ecr_repository_name, var.name)
  namespace           = coalesce(var.namespace, var.name)
  kubernetes_group    = "${var.name}-deployer"

  # EN-US: OIDC subject of the allowed workflows. Repositories with immutable subjects (the
  # default for new ones) put the numeric owner and repository IDs in it; those IDs never move
  # to another repository, even if the name is reused.
  # PT-BR: Subject OIDC dos workflows permitidos. Repositórios com subject imutável (o padrão
  # dos novos) incluem nele os IDs numéricos do dono e do repositório; esses IDs nunca passam
  # para outro repositório, mesmo que o nome seja reaproveitado.
  github_owner = split("/", var.github_repository)[0]
  github_repo  = split("/", var.github_repository)[1]
  github_subject = (
    var.github_repository_id != null
    ? "repo:${local.github_owner}@${var.github_owner_id}/${local.github_repo}@${var.github_repository_id}:ref:refs/heads/${var.github_branch}"
    : "repo:${var.github_repository}:ref:refs/heads/${var.github_branch}"
  )

  tags = merge(var.tags, {
    ManagedBy = "Terraform"
    App       = var.name
  })
}

# ---------------------------------------------------------------------------
# EN-US: ECR repository. Immutable tags: a commit hash always means the same image.
# PT-BR: Repositório ECR. Tags imutáveis: um hash de commit sempre aponta para a mesma imagem.
# ---------------------------------------------------------------------------
resource "aws_ecr_repository" "app" {
  name                 = local.ecr_repository_name
  image_tag_mutability = "IMMUTABLE"
  force_delete         = var.ecr_force_delete

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = local.tags
}

# EN-US: Keeps only the newest images so the repository does not grow forever.
# PT-BR: Mantém só as imagens mais recentes para o repositório não crescer sem limite.
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Mantem as ${var.ecr_keep_images} imagens mais recentes"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = var.ecr_keep_images
      }
      action = { type = "expire" }
    }]
  })
}

# ---------------------------------------------------------------------------
# EN-US: Role for GitHub Actions. Only workflows of the app repository, on the allowed branch,
# can assume it; reusable workflows run with the caller's identity.
# PT-BR: Role do GitHub Actions. Só workflows do repositório da aplicação, na branch permitida,
# podem assumi-la; workflows reutilizáveis rodam com a identidade de quem os chama.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "github_assume" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.github_subject]
    }
  }
}

resource "aws_iam_role" "github_actions" {
  name               = "${var.name}-github-actions"
  assume_role_policy = data.aws_iam_policy_document.github_assume.json
  tags               = local.tags

  # EN-US: The immutable subject needs both IDs.
  # PT-BR: O subject imutável precisa dos dois IDs.
  lifecycle {
    precondition {
      condition     = (var.github_repository_id == null) == (var.github_owner_id == null)
      error_message = "Informe github_owner_id e github_repository_id juntos (ou nenhum dos dois)."
    }
  }
}

# EN-US: Image push, plus what the deploy workflow needs from the EKS API.
# PT-BR: Envio de imagens e o que o workflow de deploy precisa da API do EKS.
data "aws_iam_policy_document" "github_actions" {
  # EN-US: The ECR login token has no resource scope.
  # PT-BR: O token de login do ECR não tem escopo de recurso.
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  # EN-US: Push and inspect images of this repository only.
  # PT-BR: Enviar e consultar imagens somente deste repositório.
  statement {
    sid = "PushImages"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:DescribeImages",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = [aws_ecr_repository.app.arn]
  }

  # EN-US: kubeconfig, plus adding and removing the runner IP on the public endpoint. IAM cannot
  # narrow UpdateClusterConfig to one field, so this role can change any cluster setting.
  # PT-BR: kubeconfig, mais incluir e remover o IP do runner no endpoint público. O IAM não
  # consegue limitar o UpdateClusterConfig a um campo, então esta role pode mudar qualquer
  # configuração do cluster.
  statement {
    sid       = "ClusterAccess"
    actions   = ["eks:DescribeCluster", "eks:UpdateClusterConfig", "eks:DescribeUpdate"]
    resources = [data.aws_eks_cluster.this.arn]
  }
}

resource "aws_iam_role_policy" "github_actions" {
  name   = "${var.name}-pipelines"
  role   = aws_iam_role.github_actions.id
  policy = data.aws_iam_policy_document.github_actions.json
}

# EN-US: Maps the role to a Kubernetes group; the RBAC in the deployer_rbac_manifest output
# limits that group to the app namespace.
# PT-BR: Liga a role a um grupo do Kubernetes; o RBAC da saída deployer_rbac_manifest limita
# esse grupo ao namespace da aplicação.
resource "aws_eks_access_entry" "github_actions" {
  cluster_name      = var.cluster_name
  principal_arn     = aws_iam_role.github_actions.arn
  kubernetes_groups = [local.kubernetes_group]
  type              = "STANDARD"
  tags              = local.tags
}
