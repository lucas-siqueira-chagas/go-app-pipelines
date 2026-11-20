# EN-US: Values the app workflow passes to the reusable workflows.
# PT-BR: Valores que o workflow da aplicação passa para os workflows reutilizáveis.
output "role_arn" {
  description = "Role que o GitHub Actions assume via OIDC."
  value       = aws_iam_role.github_actions.arn
}

output "ecr_repository_name" {
  description = "Nome do repositório ECR."
  value       = aws_ecr_repository.app.name
}

output "ecr_repository_url" {
  description = "URL do repositório ECR."
  value       = aws_ecr_repository.app.repository_url
}

output "namespace" {
  description = "Namespace da aplicação."
  value       = local.namespace
}

# EN-US: Apply once with kubectl as a cluster admin. The deployer group gets the built-in "admin"
# role (which Argo Rollouts extends to Rollouts and AnalysisTemplates) in the app namespace only,
# plus HTTPRoutes, which no built-in role covers.
# PT-BR: Aplique uma vez com kubectl como admin do cluster. O grupo do deploy recebe a role
# "admin" nativa (que o Argo Rollouts estende a Rollouts e AnalysisTemplates) só no namespace da
# aplicação, mais HTTPRoutes, que nenhuma role nativa cobre.
output "deployer_rbac_manifest" {
  description = "Namespace e RBAC do grupo de deploy (kubectl apply -f -)."
  value = join("---\n", [for doc in [
    {
      apiVersion = "v1"
      kind       = "Namespace"
      metadata   = { name = local.namespace }
    },
    {
      apiVersion = "rbac.authorization.k8s.io/v1"
      kind       = "RoleBinding"
      metadata   = { name = local.kubernetes_group, namespace = local.namespace }
      roleRef    = { apiGroup = "rbac.authorization.k8s.io", kind = "ClusterRole", name = "admin" }
      subjects   = [{ apiGroup = "rbac.authorization.k8s.io", kind = "Group", name = local.kubernetes_group }]
    },
    {
      apiVersion = "rbac.authorization.k8s.io/v1"
      kind       = "Role"
      metadata   = { name = "${local.kubernetes_group}-gateway", namespace = local.namespace }
      rules = [{
        apiGroups = ["gateway.networking.k8s.io"]
        resources = ["httproutes"]
        verbs     = ["get", "list", "watch", "create", "update", "patch", "delete"]
      }]
    },
    {
      apiVersion = "rbac.authorization.k8s.io/v1"
      kind       = "RoleBinding"
      metadata   = { name = "${local.kubernetes_group}-gateway", namespace = local.namespace }
      roleRef    = { apiGroup = "rbac.authorization.k8s.io", kind = "Role", name = "${local.kubernetes_group}-gateway" }
      subjects   = [{ apiGroup = "rbac.authorization.k8s.io", kind = "Group", name = local.kubernetes_group }]
    },
  ] : yamlencode(doc)])
}
