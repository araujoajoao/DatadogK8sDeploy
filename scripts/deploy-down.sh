#!/usr/bin/env bash
# ==============================================================================
# Datadog Kubernetes Observability Lab — Teardown (kind or Apple Container)
# Deletes the local cluster and its dedicated kubeconfig. Datadog resources
# (monitors/dashboard) are only destroyed with WITH_TERRAFORM=true.
# ==============================================================================
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-datadog-k8s-lab}"
WITH_TERRAFORM="${WITH_TERRAFORM:-false}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export KUBECONFIG="${LAB_KUBECONFIG:-$HOME/.kube/${CLUSTER_NAME}.kubeconfig}"
export LAB_DIR

# shellcheck source=scripts/lib/runtime.sh
source "$SCRIPT_DIR/lib/runtime.sh"
detect_runtime

echo "========================================================================"
echo "🛑 Tearing down the Datadog Kubernetes lab ($CLUSTER_RUNTIME)"
echo "   Cluster: $CLUSTER_NAME | Terraform destroy: $WITH_TERRAFORM"
echo "========================================================================"

if [ "$WITH_TERRAFORM" = "true" ] && [ -d "$LAB_DIR/terraform" ]; then
  if [ -f "$LAB_DIR/.env" ]; then
    set -a
    # shellcheck source=/dev/null
    source "$LAB_DIR/.env"
    set +a
  fi
  export TF_VAR_datadog_api_key="${DATADOG_API_KEY:-}"
  export TF_VAR_datadog_app_key="${DATADOG_APP_KEY:-}"
  export TF_VAR_api_url="https://api.${DATADOG_SITE:-datadoghq.com}/"
  echo "▶ Destroying Terraform monitors and dashboard..."
  (cd "$LAB_DIR/terraform" && terraform destroy -input=false -auto-approve || true)
fi

cluster_delete

if [ -f "$KUBECONFIG" ]; then
  rm -f "$KUBECONFIG"
  echo "→ Removed $KUBECONFIG"
fi

echo "✅ Teardown complete."
