#!/usr/bin/env bash
# EN-US: Adds (allow) or removes (revoke) one CIDR in the public access list of the EKS API
# endpoint. GitHub-hosted runners use thousands of IP ranges and EKS accepts at most 40 CIDRs, so
# the deploy workflow allows only the runner's own /32 for the length of the job.
# PT-BR: Adiciona (allow) ou remove (revoke) um CIDR da lista de acesso público do endpoint da
# API do EKS. Os runners do GitHub usam milhares de faixas de IP e o EKS aceita no máximo 40
# CIDRs, então o workflow de deploy libera só o /32 do próprio runner enquanto o job dura.
#
# Usage / Uso: cluster-access.sh allow|revoke <cluster> <cidr>
set -euo pipefail

action=${1:?allow ou revoke}
cluster=${2:?nome do cluster}
cidr=${3:?CIDR, por exemplo 203.0.113.10/32}

# EN-US: Current public access list, as a JSON array.
# PT-BR: Lista atual de acesso público, como array JSON.
current_cidrs() {
  aws eks describe-cluster --name "$cluster" \
    --query 'cluster.resourcesVpcConfig.publicAccessCidrs' --output json
}

# EN-US: True when the list already has the state this action wants.
# PT-BR: Verdadeiro quando a lista já está no estado que esta ação quer.
done_already() {
  local cidrs=$1
  if [ "$action" = allow ]; then
    jq -e --arg c "$cidr" 'index($c) != null or index("0.0.0.0/0") != null' <<<"$cidrs" >/dev/null
  else
    jq -e --arg c "$cidr" 'index($c) == null' <<<"$cidrs" >/dev/null
  fi
}

# EN-US: Follows one cluster update until it finishes.
# PT-BR: Acompanha uma atualização do cluster até ela terminar.
wait_update() {
  local id=$1 status
  while true; do
    status=$(aws eks describe-update --name "$cluster" --update-id "$id" --query update.status --output text)
    case $status in
      Successful) return 0 ;;
      Failed | Cancelled)
        aws eks describe-update --name "$cluster" --update-id "$id" --query update.errors
        return 1
        ;;
    esac
    sleep 10
  done
}

# EN-US: The public endpoint must be on; otherwise no runner outside the VPC can reach the API.
# PT-BR: O endpoint público precisa estar ligado; senão nenhum runner fora da VPC chega à API.
public=$(aws eks describe-cluster --name "$cluster" --query 'cluster.resourcesVpcConfig.endpointPublicAccess' --output text)
if [ "$public" != True ]; then
  echo "O endpoint público do cluster $cluster está desligado" >&2
  exit 1
fi

# EN-US: Read, change and write the list. EKS runs one update at a time, so another pipeline may
# change the list between our read and write: we retry until our CIDR is in (or out of) the list.
# PT-BR: Lê, altera e grava a lista. O EKS faz uma atualização por vez, então outra pipeline pode
# mudar a lista entre a leitura e a gravação: tentamos de novo até o CIDR entrar (ou sair).
for attempt in $(seq 1 20); do
  cidrs=$(current_cidrs)
  if done_already "$cidrs"; then
    echo "$action $cidr: ok"
    exit 0
  fi

  if [ "$action" = allow ]; then
    new=$(jq -r --arg c "$cidr" '. + [$c] | unique | join(",")' <<<"$cidrs")
  else
    new=$(jq -r --arg c "$cidr" '. - [$c] | join(",")' <<<"$cidrs")
  fi
  # EN-US: An empty list would be rejected; it only happens if this CIDR was the only one.
  # PT-BR: Uma lista vazia seria recusada; só acontece se este CIDR fosse o único.
  if [ -z "$new" ]; then
    echo "Remover $cidr deixaria a lista vazia; ajuste publicAccessCidrs à mão" >&2
    exit 1
  fi

  # EN-US: ResourceInUseException means another update is running: wait and read the list again.
  # PT-BR: ResourceInUseException significa outra atualização em andamento: espera e relê a lista.
  echo "$action $cidr (tentativa $attempt): publicAccessCidrs=$new"
  if out=$(aws eks update-cluster-config --name "$cluster" \
    --resources-vpc-config "publicAccessCidrs=$new" --query update.id --output text 2>&1); then
    wait_update "$out"
  elif grep -q ResourceInUseException <<<"$out"; then
    sleep 20
  else
    echo "$out" >&2
    exit 1
  fi
done

echo "Não foi possível aplicar $action $cidr no cluster $cluster" >&2
exit 1
