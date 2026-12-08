# Go app pipelines

[English](README.md) | **Português**

Pipelines reutilizáveis do GitHub Actions que testam, empacotam e publicam qualquer serviço HTTP
em Go no cluster EKS do projeto
[kubernetes-aws-opentofu](https://github.com/lucas-siqueira-chagas/kubernetes-aws-opentofu),
com deploy canary conduzido pelo Argo Rollouts.

O deploy roda direto de um runner hospedado pelo GitHub, sem Argo CD e sem runner dentro do cluster.

## O que tem aqui

```
.github/workflows/
  go-ci.yaml        reutilizável: gofmt, go vet, go test -race (Postgres opcional)
  go-image.yaml     reutilizável: docker build; na main, envia ao ECR com a tag do hash curto do commit
  deploy.yaml       reutilizável: instala o chart go-app com Helm e conduz o canary do Argo Rollouts
  self-test.yaml    CI deste repositório
charts/go-app/      chart genérico: Rollout, Services stable/canary, HTTPRoute, HPA, PDB, smoke test
scripts/            cluster-access.sh: inclui/remove o IP do runner no endpoint público do EKS
infra/platform/     uma vez por cluster: provider OIDC do GitHub, metrics-server, driver EBS CSI
infra/modules/go-app/  uma vez por aplicação: ECR, role do GitHub Actions, access entry, RBAC
platform/           uma vez por cluster: values do Argo Rollouts, RBAC da Gateway API, StorageClass gp3
examples/app/       o que o repositório de uma aplicação precisa: pipeline, deploy/values.yaml e infra/
```

## Como um deploy funciona

```
push na main ─▶ go-ci ─▶ go-image ──(imagem :<sha>)──▶ ECR
                                        │
                                        ▼
                deploy (runner do GitHub, role da AWS via OIDC)
                  1. libera o IP/32 do runner no endpoint público do EKS
                  2. kubectl apply -k <manifests-path>     (extras da aplicação, opcional)
                  3. helm upgrade --install <app> charts/go-app
                  4. kubectl argo rollouts status   ─┬─ Healthy  ▶ sucesso
                                                     └─ Degraded/tempo esgotado ▶ abort ▶ falha
                  5. sempre: remove o IP do runner

Internet ─▶ ALB ─▶ Traefik Gateway ─▶ HTTPRoute ─┬─▶ <app>-stable  (peso 100 → 0)
                                                 └─▶ <app>-canary  (peso 0 → 100)
```

- **Canary:** por padrão, a versão nova recebe 10% do tráfego e precisa passar no smoke test.
  Depois vai para 30%, 60% e 100%, com pausas de 2 minutos. Se o smoke test falhar ou o tempo
  acabar, o rollout é abortado e todo o tráfego volta para a versão estável.
- **Acesso à API:** o endpoint público do cluster só aceita os `admin_cidrs`, e o EKS permite no
  máximo 40 CIDRs, bem menos que as faixas dos runners do GitHub. Em cada job, o workflow inclui
  o `/32` do próprio runner e o remove no final, mesmo quando há falha. Cada mudança é uma
  atualização do cluster no EKS e leva alguns minutos, então parte do deploy é gasta nisso.
- **Permissões:** cada aplicação tem a própria role IAM, que só a branch `main` do repositório
  dela pode assumir. No Kubernetes, a role recebe `admin` só no namespace da aplicação, mais HTTPRoutes.

## Instalação (uma vez por cluster)

É preciso ter o cluster do kubernetes-aws-opentofu com Karpenter, AWS Load Balancer Controller,
Gateway API e Traefik instalados, além de `kubectl` e `helm` com acesso a ele.

```sh
cd infra/platform
cp terraform.tfvars.example terraform.tfvars   # region e cluster_name
terraform init && terraform apply              # ou tofu
cd ../..

kubectl apply -f platform/storageclass-gp3.yaml
helm upgrade --install argo-rollouts argo-rollouts --repo https://argoproj.github.io/argo-helm \
  --version 2.43.12 --namespace argo-rollouts --create-namespace \
  --values platform/argo-rollouts-values.yaml --wait
kubectl apply -f platform/gatewayapi-rbac.yaml
```

Se a conta já tiver o provider OIDC do GitHub, use `create_github_oidc_provider = false`.

## Adicionar uma aplicação

O repositório da aplicação precisa de um `Dockerfile` que receba o build arg `VERSION` e de
endpoints HTTP de saúde (`/readyz` e `/healthz` por padrão). Veja [examples/app](examples/app).

1. **AWS:** copie `examples/app/infra` e ajuste o `name` e o `github_repository` da aplicação.
   Repositórios novos do GitHub usam subject OIDC imutável, que inclui os IDs numéricos do dono e
   do repositório: preencha `github_owner_id` e `github_repository_id`
   (`gh api repos/<dono>/<repo> -q '.owner.id, .id'`). Sem eles, a AWS recusa o login com
   `Not authorized to perform sts:AssumeRoleWithWebIdentity`.
   Rode `terraform apply` e depois
   `terraform output -raw deployer_rbac_manifest | kubectl apply -f -`.
2. **GitHub:** crie as variáveis do repositório com a saída `github_actions_variables`
   (*Settings > Secrets and variables > Actions > Variables*).
3. **Pipeline:** copie `examples/app/.github/workflows/pipeline.yaml` e ajuste `app-name` e
   `namespace`.
4. **Values do chart:** crie `deploy/values.yaml` com o que difere de
   [charts/go-app/values.yaml](charts/go-app/values.yaml): caminho da rota, variáveis de ambiente,
   recursos, script do smoke test, etapas do canary.
5. **Extras (opcional):** coloque objetos que não fazem parte do chart (um banco, ConfigMaps)
   num diretório kustomize e passe em `manifests-path`.

### Principais entradas do deploy.yaml

| Entrada | Padrão | Descrição |
|---|---|---|
| `app-name` | — | Nome do release Helm, do Rollout e dos Services |
| `namespace` | — | Namespace da aplicação (criado pelo manifest de RBAC) |
| `image-repository`, `image-tag` | — | Imagem a publicar (saídas do go-image) |
| `cluster-name`, `aws-region`, `aws-role-arn` | — | Cluster e role |
| `values-file` | `deploy/values.yaml` | Values do chart go-app |
| `manifests-path` | vazio | Diretório kustomize aplicado antes do chart |
| `pipelines-ref` | `main` | Ref deste repositório para o chart e os scripts; use a mesma do `uses` |
| `rollout-timeout` | `20m` | Tempo máximo do canary |
| `environment` | vazio | Environment do GitHub, para aprovação manual |

### Smoke test

O script em `smokeTest.script` roda com `sh -eu` numa imagem do `curl`. Ele recebe `CANARY_URL`,
que só chega à versão nova. Qualquer saída diferente de zero aborta o rollout. A etapa
`- smokeTest: true` em `canary.steps` define quando ele roda.

## Acompanhar um canary

O log do job de deploy mostra o estado final. Para acompanhar ao vivo:

```sh
kubectl argo rollouts get rollout <app> -n <namespace> --watch
kubectl argo rollouts promote <app> -n <namespace>   # pula a pausa atual
kubectl argo rollouts abort <app> -n <namespace>     # devolve todo o tráfego à versão estável
```

## Versionamento

Quem usa fixa uma tag (`@v1`) no `uses`, no `pipelines-ref` e no `source` do módulo. Mover a tag
`v1` entrega correções a todas as aplicações. Mudanças incompatíveis vão para a `v2`.

## Cuidados

- **A role da pipeline pode alterar o cluster:** o IAM não consegue limitar o
  `eks:UpdateClusterConfig` à lista de acesso público, então quem controla a `main` da aplicação
  pode mudar qualquer configuração do cluster. Proteja a branch e, se precisar, use `environment`
  com revisores obrigatórios.
- **Deploys simultâneos:** deploys da mesma aplicação rodam um por vez. Aplicações diferentes
  dividem a lista do endpoint. O script relê a lista e tenta de novo até o CIDR dele entrar ou
  sair, mas cada atualização espera a anterior terminar.
- **OpenTofu do cluster:** um `tofu apply` durante um deploy volta a lista para os `admin_cidrs`
  e corta o acesso do runner. Evite aplicar o cluster enquanto há deploys rodando.
- **Desligamento noturno:** com o [eks-node-scheduler](https://github.com/lucas-siqueira-chagas/eks-node-scheduler)
  ativo, não há nodes das 22h às 8h. Um deploy nesse horário esgota o tempo e é abortado.
