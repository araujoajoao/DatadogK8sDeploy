#!/usr/bin/env bash
# ==============================================================================
# Build an app image and make it available to the local cluster.
#   kind  : docker build + kind load docker-image
#   apple : container build into the shared image store (no load step needed)
#
# Usage: build-and-load.sh <app-name> <source-dir>
# Env:   CLUSTER_RUNTIME=auto|kind|apple  IMAGE_REPO=k8s-lab  IMAGE_TAG=1.0.0
# ==============================================================================
set -euo pipefail

APP_NAME="${1:?usage: $0 <app-name> <source-dir>}"
SRC_DIR="${2:?usage: $0 <app-name> <source-dir>}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CLUSTER_NAME="${CLUSTER_NAME:-datadog-k8s-lab}"
IMAGE_REPO="${IMAGE_REPO:-k8s-lab}"
IMAGE_TAG="${IMAGE_TAG:-1.0.0}"
IMAGE="${IMAGE_REPO}/${APP_NAME}:${IMAGE_TAG}"
export KUBECONFIG="${LAB_KUBECONFIG:-$HOME/.kube/${CLUSTER_NAME}.kubeconfig}"
export LAB_DIR

# shellcheck source=scripts/lib/runtime.sh
source "$SCRIPT_DIR/lib/runtime.sh"
detect_runtime
runtime_prereqs

echo "→ Building ${IMAGE} from ${SRC_DIR} ($CLUSTER_RUNTIME)..."
image_build "$IMAGE" "$SRC_DIR"
image_load "$IMAGE"

# SKIP_RESTART=true: the caller (e.g. `make release`) rolls out the new tag via Helm
if [ "${SKIP_RESTART:-false}" != "true" ] && [ -f "$KUBECONFIG" ] && kubectl get deployment/"${APP_NAME}" -n apps >/dev/null 2>&1; then
  echo "→ Restarting deployment ${APP_NAME}..."
  kubectl rollout restart deployment/"${APP_NAME}" -n apps
  kubectl rollout status deployment/"${APP_NAME}" -n apps --timeout=120s
fi

echo "✅ Done: ${IMAGE}"
