#!/usr/bin/env bash
# ==============================================================================
# Local Kubernetes runtime abstraction (sourced by the lab scripts).
#
#   CLUSTER_RUNTIME=kind   kind + Docker (any OS — the default path for beginners)
#   CLUSTER_RUNTIME=apple  Apple Container >= 1.7 `container cluster` (macOS, Apple silicon)
#   CLUSTER_RUNTIME=auto   kind if a Docker daemon answers, otherwise Apple Container
#
# Requires: CLUSTER_NAME, KUBECONFIG and LAB_DIR set by the caller.
# ==============================================================================

detect_runtime() {
  case "${CLUSTER_RUNTIME:-auto}" in
    kind | apple) ;;
    auto)
      if command -v kind >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
        CLUSTER_RUNTIME=kind
      elif command -v container >/dev/null 2>&1 && container cluster --help >/dev/null 2>&1; then
        CLUSTER_RUNTIME=apple
      else
        echo "❌ No local Kubernetes runtime found. Install kind + Docker (any OS) or Apple Container >= 1.7 (macOS)." >&2
        return 1
      fi
      ;;
    *)
      echo "❌ CLUSTER_RUNTIME must be kind, apple or auto (got '${CLUSTER_RUNTIME}')." >&2
      return 1
      ;;
  esac
  export CLUSTER_RUNTIME
}

runtime_prereqs() {
  local bins
  if [ "$CLUSTER_RUNTIME" = "kind" ]; then bins="kind docker"; else bins="container"; fi
  for bin in $bins; do
    command -v "$bin" >/dev/null 2>&1 || { echo "❌ '$bin' not found in PATH (CLUSTER_RUNTIME=$CLUSTER_RUNTIME)." >&2; return 1; }
  done
  if [ "$CLUSTER_RUNTIME" = "kind" ] && ! docker info >/dev/null 2>&1; then
    echo "❌ Docker daemon is not running (start Docker Desktop or your Docker engine)." >&2
    return 1
  fi
  if [ "$CLUSTER_RUNTIME" = "apple" ]; then
    container cluster --help >/dev/null 2>&1 || { echo "❌ 'container cluster' unavailable. Requires Apple Container >= 1.7." >&2; return 1; }
    if ! container system status 2>/dev/null | grep -qE 'status[[:space:]]+running'; then
      container system start </dev/null
    fi
  fi
}

cluster_exists() {
  if [ "$CLUSTER_RUNTIME" = "kind" ]; then
    kind get clusters 2>/dev/null | grep -qx "$CLUSTER_NAME"
  else
    container cluster list -q 2>/dev/null | grep -qx "$CLUSTER_NAME"
  fi
}

# cluster_create — idempotent; writes the dedicated $KUBECONFIG
cluster_create() {
  mkdir -p "$(dirname "$KUBECONFIG")"
  if [ "$CLUSTER_RUNTIME" = "kind" ]; then
    if cluster_exists; then
      echo "✔ kind cluster '$CLUSTER_NAME' already exists."
    else
      echo "→ Creating kind cluster '$CLUSTER_NAME' ($LAB_DIR/cluster/kind-config.yaml)..."
      kind create cluster --name "$CLUSTER_NAME" --config "$LAB_DIR/cluster/kind-config.yaml" --kubeconfig "$KUBECONFIG"
    fi
    kind export kubeconfig --name "$CLUSTER_NAME" --kubeconfig "$KUBECONFIG" >/dev/null
  else
    if cluster_exists; then
      echo "✔ Apple Container cluster '$CLUSTER_NAME' already exists."
      # `container cluster` has no start subcommand: start any stopped node containers
      for node in $(container cluster list --nodes -q 2>/dev/null | grep -E "^${CLUSTER_NAME}([-_].*)?$" || true); do
        container start "$node" >/dev/null 2>&1 || true
      done
    else
      echo "→ Creating Apple Container cluster '$CLUSTER_NAME' (shared image store)..."
      local args=(--name "$CLUSTER_NAME" --cpus "${CPUS:-4}" --memory "${MEMORY:-8G}" --shared-image-store)
      [ "${WORKERS:-0}" -gt 0 ] && args+=(--workers "$WORKERS")
      container cluster create "${args[@]}"
    fi
    container cluster write-config --name "$CLUSTER_NAME" --kubeconfig "$KUBECONFIG"
  fi
  chmod 600 "$KUBECONFIG"

  kubectl wait --for=condition=Ready nodes --all --timeout=180s
  kubectl get nodes -o wide

  # Apple Container single-node cluster: allow workloads on the control-plane
  if [ "$CLUSTER_RUNTIME" = "apple" ] && [ "${WORKERS:-0}" -eq 0 ]; then
    kubectl taint nodes --all node-role.kubernetes.io/control-plane- >/dev/null 2>&1 || true
  fi
}

cluster_delete() {
  if ! cluster_exists; then
    echo "ℹ️  Cluster '$CLUSTER_NAME' not found ($CLUSTER_RUNTIME) — nothing to delete."
    return 0
  fi
  echo "▶ Deleting $CLUSTER_RUNTIME cluster '$CLUSTER_NAME'..."
  if [ "$CLUSTER_RUNTIME" = "kind" ]; then
    kind delete cluster --name "$CLUSTER_NAME"
  else
    container cluster delete --name "$CLUSTER_NAME"
  fi
}

# image_build <image> <context-dir> [extra build args...]
image_build() {
  local image="$1" context="$2"
  shift 2
  if [ "$CLUSTER_RUNTIME" = "kind" ]; then
    docker build "$@" -t "$image" "$context"
  else
    container build "$@" -t "$image" "$context"
  fi
}

# image_load <image> — make a locally built image available to the cluster nodes
image_load() {
  local image="$1"
  if [ "$CLUSTER_RUNTIME" = "kind" ]; then
    cluster_exists && kind load docker-image "$image" --name "$CLUSTER_NAME"
  else
    # Shared image store: nothing to load, but nodes keep their own containerd
    # cache and imagePullPolicy IfNotPresent would reuse a stale copy — drop it.
    for node in $(container cluster list --nodes -q 2>/dev/null || true); do
      if container exec "$node" crictl inspecti "docker.io/${image}" >/dev/null 2>&1; then
        echo "→ Removing cached docker.io/${image} from node ${node}..."
        container exec "$node" crictl rmi "docker.io/${image}" >/dev/null 2>&1 || true
      fi
    done
  fi
  return 0
}
