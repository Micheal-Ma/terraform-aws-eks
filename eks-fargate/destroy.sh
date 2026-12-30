#!/bin/bash
# Safe teardown for this Terraform folder:
#   1. Delete the Kubernetes objects that create AWS load balancers (LoadBalancer Services
#      and Ingresses) and wait until AWS has actually removed those load balancers.
#   2. Run terraform destroy.
# Skipping step 1 leaves orphaned load balancers that block deleting the subnets and VPC.
#
# Usage:
#   ./destroy.sh --dry-run                              # only list what would be deleted
#   nohup ./destroy.sh > terraform-destroy.log 2>&1 &   # real run; survives SSH disconnects
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/bin:$PATH"   # kubectl lives in ~/bin on this box

DRY_RUN=false
[ "${1:-}" = "--dry-run" ] && DRY_RUN=true

CLUSTER=$(terraform output -raw cluster_name 2>/dev/null || true)
REGION=$(terraform output -raw region 2>/dev/null || echo us-east-1)

if [ -n "$CLUSTER" ] && aws eks describe-cluster --name "$CLUSTER" --region "$REGION" >/dev/null 2>&1; then
  echo "== Cluster $CLUSTER ($REGION): removing load balancers created by Kubernetes =="
  # Temporary kubeconfig, so this always targets this folder's cluster and leaves ~/.kube/config alone.
  KCFG=$(mktemp)
  trap 'rm -f "$KCFG"' EXIT
  aws eks update-kubeconfig --name "$CLUSTER" --region "$REGION" --kubeconfig "$KCFG" >/dev/null

  LB_SVCS=$(kubectl --kubeconfig "$KCFG" get svc -A --no-headers | awk '$3=="LoadBalancer"{print $1"/"$2}')
  INGRESSES=$(kubectl --kubeconfig "$KCFG" get ingress -A --no-headers 2>/dev/null | awk '{print $1"/"$2}')
  echo "LoadBalancer services: $(echo ${LB_SVCS:-none})"
  echo "Ingresses:             $(echo ${INGRESSES:-none})"

  if $DRY_RUN; then
    echo "(dry run: nothing deleted, terraform destroy not run)"
    exit 0
  fi

  # kubectl delete waits until the controller has deleted the AWS load balancer.
  for s in $LB_SVCS;   do kubectl --kubeconfig "$KCFG" delete svc     -n "${s%%/*}" "${s#*/}"; done
  for i in $INGRESSES; do kubectl --kubeconfig "$KCFG" delete ingress -n "${i%%/*}" "${i#*/}"; done
  echo "Kubernetes load balancers removed."
else
  echo "== No running cluster for this folder; skipping Kubernetes cleanup =="
  if $DRY_RUN; then
    echo "(dry run: terraform destroy not run)"
    exit 0
  fi
fi

echo "== terraform destroy =="
terraform destroy --auto-approve
