#!/usr/bin/env bash
# ==============================================================================
# Build the custom Datadog Agent image with the Zabbix community integration
# (used only by the Cluster Checks Runners — see helm/datadog-values.yaml).
#
# Env: AGENT_VERSION=7.86.1  ZABBIX_CHECK_VERSION=1.2.0  IMAGE_REPO=k8s-lab
#      CLUSTER_RUNTIME=auto|kind|apple
# The resulting tag (<AGENT_VERSION>-zabbix) must match clusterChecksRunner.image
# (tag + tagSuffix) in helm/datadog-values.yaml.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CLUSTER_NAME="${CLUSTER_NAME:-datadog-k8s-lab}"
IMAGE_REPO="${IMAGE_REPO:-k8s-lab}"
AGENT_VERSION="${AGENT_VERSION:-7.86.1}"
ZABBIX_CHECK_VERSION="${ZABBIX_CHECK_VERSION:-1.2.0}"
IMAGE="${IMAGE_REPO}/agent:${AGENT_VERSION}-zabbix"
export KUBECONFIG="${LAB_KUBECONFIG:-$HOME/.kube/${CLUSTER_NAME}.kubeconfig}"
export LAB_DIR

# shellcheck source=scripts/lib/runtime.sh
source "$SCRIPT_DIR/lib/runtime.sh"
detect_runtime
runtime_prereqs

echo "→ Building ${IMAGE} (agent ${AGENT_VERSION} + datadog-zabbix==${ZABBIX_CHECK_VERSION}, $CLUSTER_RUNTIME)..."
image_build "$IMAGE" "$LAB_DIR/agent-zabbix" \
  --build-arg AGENT_VERSION="$AGENT_VERSION" \
  --build-arg ZABBIX_CHECK_VERSION="$ZABBIX_CHECK_VERSION"
image_load "$IMAGE"

if [ "${SKIP_RESTART:-false}" != "true" ] && [ -f "$KUBECONFIG" ] && kubectl get deployment/datadog-clusterchecks -n datadog >/dev/null 2>&1; then
  echo "→ Restarting cluster checks runners..."
  kubectl rollout restart deployment/datadog-clusterchecks -n datadog
  kubectl rollout status deployment/datadog-clusterchecks -n datadog --timeout=180s
fi

echo "✅ Done: ${IMAGE}"
