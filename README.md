# Go app pipelines

**English** | [Português](README.pt-BR.md)

Reusable GitHub Actions pipelines that test, build and deploy any Go HTTP service to the EKS
cluster of the [kubernetes-aws-opentofu](https://github.com/lucas-siqueira-chagas/kubernetes-aws-opentofu)
project, with canary releases driven by Argo Rollouts.

The deploy runs directly from a GitHub-hosted runner. There is no Argo CD and no in-cluster runner.

## What is in here

```
.github/workflows/
  go-ci.yaml        reusable: gofmt, go vet, go test -race (optional Postgres service)
  go-image.yaml     reusable: docker build; on main, push to ECR tagged with the short commit hash
  deploy.yaml       reusable: Helm install of the go-app chart + Argo Rollouts canary
  self-test.yaml    CI of this repository
charts/go-app/      generic chart: Rollout, stable/canary Services, HTTPRoute, HPA, PDB, smoke test
scripts/            cluster-access.sh: adds/removes the runner IP on the EKS public endpoint
infra/platform/     once per cluster: GitHub OIDC provider, metrics-server, EBS CSI driver
infra/modules/go-app/  once per app: ECR repository, GitHub Actions role, access entry, RBAC
platform/           once per cluster: Argo Rollouts values, Gateway API RBAC, gp3 StorageClass
examples/app/       what an app repository needs: pipeline, deploy/values.yaml and infra/
```

## How a deploy works

```
push to main ─▶ go-ci ─▶ go-image ──(image :<sha>)──▶ ECR
                                        │
                                        ▼
                deploy (GitHub-hosted runner, AWS role via OIDC)
                  1. allow runner IP/32 on the EKS public endpoint
                  2. kubectl apply -k <manifests-path>     (optional app extras)
                  3. helm upgrade --install <app> charts/go-app
                  4. kubectl argo rollouts status   ─┬─ Healthy  ▶ success
                                                     └─ Degraded/timeout ▶ abort ▶ failure
                  5. always: remove runner IP

Internet ─▶ ALB ─▶ Traefik Gateway ─▶ HTTPRoute ─┬─▶ <app>-stable  (weight 100 → 0)
                                                 └─▶ <app>-canary  (weight 0 → 100)
```

- **Canary:** by default the new version gets 10% of the traffic and must pass a smoke test.
  It then moves to 30%, 60% and 100%, with 2-minute pauses. A failed smoke test or a timeout
  aborts the rollout, and all traffic goes back to the stable version.
- **Reaching the API:** the cluster public endpoint only accepts `admin_cidrs`, and EKS allows at
  most 40 CIDRs, far fewer than the GitHub runner ranges. During each job the workflow adds the
  runner's own `/32` and removes it at the end, even after failures. Each change is an EKS cluster
  update and takes a few minutes, so a deploy spends some time on it.
- **Permissions:** each app has its own IAM role, and only its repository's `main` branch can
  assume it. In Kubernetes the role gets `admin` on the app namespace only, plus HTTPRoutes.

## Setup (once per cluster)

You need the cluster from kubernetes-aws-opentofu with Karpenter, the AWS Load Balancer
Controller, Gateway API and Traefik already installed, plus `kubectl` and `helm` with access to it.

```sh
cd infra/platform
cp terraform.tfvars.example terraform.tfvars   # region and cluster_name
terraform init && terraform apply              # or tofu
cd ../..

kubectl apply -f platform/storageclass-gp3.yaml
helm upgrade --install argo-rollouts argo-rollouts --repo https://argoproj.github.io/argo-helm \
  --version 2.43.12 --namespace argo-rollouts --create-namespace \
  --values platform/argo-rollouts-values.yaml --wait
kubectl apply -f platform/gatewayapi-rbac.yaml
```

If the account already has the GitHub OIDC provider, set `create_github_oidc_provider = false`.

## Adding an app

The app repository needs a `Dockerfile` that takes the `VERSION` build arg, plus HTTP health
endpoints (`/readyz` and `/healthz` by default). See [examples/app](examples/app).

1. **AWS:** copy `examples/app/infra`, then set the app `name` and `github_repository`. New
   GitHub repositories use immutable OIDC subjects, which include the numeric owner and
   repository IDs: set `github_owner_id` and `github_repository_id`
   (`gh api repos/<owner>/<repo> -q '.owner.id, .id'`). Without them, AWS rejects the login with
   `Not authorized to perform sts:AssumeRoleWithWebIdentity`. Run
   `terraform apply`, then `terraform output -raw deployer_rbac_manifest | kubectl apply -f -`.
2. **GitHub:** create the repository variables from the `github_actions_variables` output
   (*Settings > Secrets and variables > Actions > Variables*).
3. **Pipeline:** copy `examples/app/.github/workflows/pipeline.yaml` and set `app-name` and
   `namespace`.
4. **Chart values:** create `deploy/values.yaml` with what differs from
   [charts/go-app/values.yaml](charts/go-app/values.yaml): route path, env, resources, smoke test
   script, canary steps.
5. **Extras (optional):** put objects that are not part of the chart (a database, ConfigMaps)
   in a kustomize directory and pass it as `manifests-path`.

### Main deploy.yaml inputs

| Input | Default | Description |
|---|---|---|
| `app-name` | — | Helm release, Rollout and Service names |
| `namespace` | — | App namespace (created by the RBAC manifest) |
| `image-repository`, `image-tag` | — | Image to deploy (outputs of go-image) |
| `cluster-name`, `aws-region`, `aws-role-arn` | — | Cluster and role |
| `values-file` | `deploy/values.yaml` | go-app chart values |
| `manifests-path` | empty | kustomize directory applied before the chart |
| `pipelines-ref` | `main` | Ref of this repository for the chart and scripts; use the same as in `uses` |
| `rollout-timeout` | `20m` | Maximum time for the canary |
| `environment` | empty | GitHub environment, for manual approvals |

### Smoke test

The script in `smokeTest.script` runs with `sh -eu` in a `curl` image. It gets `CANARY_URL`,
which reaches only the new version. Any non-zero exit aborts the rollout. The
`- smokeTest: true` step in `canary.steps` controls when it runs.

## Following a canary

The deploy job log shows the final state. To watch it live:

```sh
kubectl argo rollouts get rollout <app> -n <namespace> --watch
kubectl argo rollouts promote <app> -n <namespace>   # skip the current pause
kubectl argo rollouts abort <app> -n <namespace>     # send all traffic back to stable
```

## Versioning

Callers pin a tag (`@v1`) in `uses`, in `pipelines-ref` and in the module `source`. Moving the
`v1` tag delivers fixes to every app. Breaking changes go to `v2`.

## Caveats

- **The pipeline role can change the cluster:** IAM cannot limit `eks:UpdateClusterConfig` to
  the public access list, so whoever controls the app's `main` branch can change any cluster
  setting. Protect the branch, and use `environment` with required reviewers if needed.
- **Concurrent deploys:** deploys of the same app run one at a time. Different apps share the
  endpoint list. The script rereads the list and retries until its CIDR is in or out of it, but
  each update still waits for the previous one.
- **OpenTofu of the cluster:** a `tofu apply` during a deploy resets the list to `admin_cidrs`
  and cuts the runner off. Avoid applying the cluster while deploys run.
- **Nightly shutdown:** with [eks-node-scheduler](https://github.com/lucas-siqueira-chagas/eks-node-scheduler)
  active, there are no nodes from 22:00 to 08:00. A deploy in that window times out and is aborted.
