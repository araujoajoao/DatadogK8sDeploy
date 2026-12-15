#!/usr/bin/env bash
# ==============================================================================
# Datadog Kubernetes Observability Lab — Deploy Up
# Creates a local Kubernetes cluster (kind or Apple Container), installs the
# Datadog Agent via Helm, deploys backing services + apps, optionally applies
# Terraform (monitors + dashboard) and generates traffic.
#
# Env overrides:
#   CLUSTER_RUNTIME=auto|kind|apple  CLUSTER_NAME=datadog-k8s-lab
#   CPUS=4  MEMORY=8G  WORKERS=0        (Apple Container only)
#   SKIP_BUILD=false  RUN_TRAFFIC=true  WITH_TERRAFORM=false
#   DATADOG_SITE=datadoghq.com          (or set it in .env)
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
export LAB_DIR

CLUSTER_NAME="${CLUSTER_NAME:-datadog-k8s-lab}"
SKIP_BUILD="${SKIP_BUILD:-false}"
RUN_TRAFFIC="${RUN_TRAFFIC:-true}"
WITH_TERRAFORM="${WITH_TERRAFORM:-false}"

# Dedicated kubeconfig: isolates the lab from any other cluster you use
export KUBECONFIG="${LAB_KUBECONFIG:-$HOME/.kube/${CLUSTER_NAME}.kubeconfig}"

# shellcheck source=scripts/lib/runtime.sh
source "$SCRIPT_DIR/lib/runtime.sh"
detect_runtime

echo "========================================================================"
echo "🚀 Deploying the Datadog Kubernetes lab ($CLUSTER_RUNTIME)"
echo "   Cluster: $CLUSTER_NAME | Terraform: $WITH_TERRAFORM | Kubeconfig: $KUBECONFIG"
echo "========================================================================"

# ── 1. Validate Prerequisites ────────────────────────────────────────────────
echo "▶ Checking prerequisites..."
for bin in kubectl helm jq curl; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "❌ '$bin' not found in PATH."
    exit 1
  fi
done
if [ "$WITH_TERRAFORM" = "true" ] && ! command -v terraform >/dev/null 2>&1; then
  echo "❌ 'terraform' not found (or run with WITH_TERRAFORM=false)."
  exit 1
fi
runtime_prereqs

# Single source of credentials: .env at the repository root
if [ -f "$LAB_DIR/.env" ]; then
  set -a
  # shellcheck source=/dev/null
  source "$LAB_DIR/.env"
  set +a
else
  echo "❌ $LAB_DIR/.env not found. Run: cp .env.example .env  and set DATADOG_API_KEY / DATADOG_APP_KEY."
  exit 1
fi

if [ -z "${DATADOG_API_KEY:-}" ]; then
  echo "❌ DATADOG_API_KEY is not set in .env."
  exit 1
fi

# Datadog site: DATADOG_SITE (.env) wins over datadog.site in helm/datadog-values.yaml
DD_SITE_VALUES=$(awk '/^  site:/ {print $2; exit}' "$LAB_DIR/helm/datadog-values.yaml")
DATADOG_SITE="${DATADOG_SITE:-${DD_SITE_VALUES:-datadoghq.com}}"
echo "→ Validating Datadog API key against site $DATADOG_SITE..."
KEY_STATUS=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 \
  -H "DD-API-KEY: $DATADOG_API_KEY" "https://api.$DATADOG_SITE/api/v1/validate" || echo "000")
if [ "$KEY_STATUS" != "200" ]; then
  echo "❌ DATADOG_API_KEY rejected by $DATADOG_SITE (HTTP $KEY_STATUS). Check the key or DATADOG_SITE."
  exit 1
fi
echo "✔ API key valid on $DATADOG_SITE"

# ── 2-3. Create the local cluster (idempotent) ──────────────────────────────
echo "▶ Preparing $CLUSTER_RUNTIME cluster '$CLUSTER_NAME'..."
cluster_create

# ── 4. Deploy Datadog Agent & Cluster Agent ─────────────────────────────────
echo "▶ Setting up Datadog Helm chart..."
helm repo add datadog https://helm.datadoghq.com >/dev/null 2>&1 || true
helm repo update datadog >/dev/null

kubectl create namespace datadog --dry-run=client -o yaml | kubectl apply -f - >/dev/null

echo "→ Creating/updating datadog-secret..."
kubectl create secret generic datadog-secret \
  --from-literal=api-key="$DATADOG_API_KEY" \
  --from-literal=app-key="${DATADOG_APP_KEY:-}" \
  -n datadog --dry-run=client -o yaml | kubectl apply -f - >/dev/null

# Cluster Checks Runners use a custom image (agent + datadog-zabbix): it must be
# available to the nodes before the Helm install, or the pods end up in ErrImagePull.
echo "→ Building custom Agent image for cluster checks (Zabbix integration)..."
SKIP_RESTART=true CLUSTER_NAME="$CLUSTER_NAME" "$SCRIPT_DIR/build-agent-image.sh"

echo "→ Installing/Upgrading Datadog Agent release..."
helm upgrade --install datadog datadog/datadog \
  --namespace datadog \
  -f "$LAB_DIR/helm/datadog-values.yaml" \
  --set datadog.site="$DATADOG_SITE"

echo "→ Waiting for Datadog agents to be ready..."
kubectl rollout status daemonset/datadog -n datadog --timeout=300s
kubectl rollout status deployment/datadog-cluster-agent -n datadog --timeout=300s
kubectl rollout status deployment/datadog-clusterchecks -n datadog --timeout=300s

# ── 5. Deploy ConfigMaps & Credentials ──────────────────────────────────────
echo "▶ Creating namespaces and deploying ConfigMaps..."
kubectl create namespace apps --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl create namespace db --dry-run=client -o yaml | kubectl apply -f - >/dev/null

kubectl apply -f "$LAB_DIR/configmap/apache-configmap.yaml"
kubectl apply -f "$LAB_DIR/configmap/rabbitmq-configmap.yaml"
kubectl apply -f "$LAB_DIR/configmap/postgres-init-config.yaml"
kubectl apply -f "$LAB_DIR/configmap/java-logging-config.yaml"
kubectl apply -f "$LAB_DIR/configmap/python-logging-patch.yaml"

echo "→ Creating infrastructure secrets (lab-only credentials)..."
kubectl create secret generic rabbitmq-credentials \
  --from-literal=username=guest \
  --from-literal=password=change-me-rabbitmq \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null

for ns in default db apps; do
  kubectl create secret generic postgres-credentials \
    --from-literal=username=labuser \
    --from-literal=password=change-me-postgres \
    --from-literal=datadog-password=change-me-datadog \
    -n "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
done

# ── 6. Deploy Infrastructure (DB, Cache, Queue, Web) ────────────────────────
echo "▶ Deploying infrastructure (Apache, RabbitMQ, PostgreSQL, Redis)..."
kubectl apply -f "$LAB_DIR/app/apache-deployment.yaml" \
              -f "$LAB_DIR/app/rabbitmq-deployment.yaml" \
              -f "$LAB_DIR/app/postgres-deployment.yaml" \
              -f "$LAB_DIR/app/redis.yaml"

echo "→ Waiting for infrastructure deployments..."
kubectl rollout status deployment/apache -n default --timeout=180s
kubectl rollout status deployment/rabbitmq -n default --timeout=180s
kubectl rollout status deployment/postgres -n db --timeout=180s
kubectl rollout status deployment/redis -n db --timeout=180s

# ── 6.1 Zabbix (data source for the Datadog zabbix integration) ─────────────────────────
echo "▶ Deploying Zabbix 7.0 LTS (namespace zabbix)..."
kubectl create namespace zabbix --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl create secret generic zabbix-db-credentials \
  --from-literal=username=zabbix \
  --from-literal=password=change-me-zabbix-db \
  -n zabbix --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -f "$LAB_DIR/app/zabbix.yaml"
for d in zabbix-postgres zabbix-server zabbix-web; do
  kubectl rollout status deployment/"$d" -n zabbix --timeout=300s
done
CLUSTER_NAME="$CLUSTER_NAME" "$SCRIPT_DIR/zabbix-bootstrap.sh" || echo "⚠️  Zabbix bootstrap failed — run: make zabbix-bootstrap"

# ── 7. Build app images into the shared image store ─────────────────────────
# app-name:source-dir — every app is built locally from src/
APP_SOURCES=(
  "csharp-app:CsharpApi"
  "dotnet-app:DotnetApp"
  "python-app:PythonApp"
  "java-app:JavaApp"
  "nodejs-app:NodejsApp"
  "php-app:PhpApp"
)
LAB_APPS_VALUES="${LAB_APPS_VALUES:-$LAB_DIR/charts/lab-apps/values.yaml}"
# Each app is built with the tag the chart will deploy (apps.<app>.tag or defaults.tag)
RENDERED_IMAGES=$(helm template lab-apps "$LAB_DIR/charts/lab-apps" -f "$LAB_APPS_VALUES" | awk '$1=="image:"{gsub(/"/,"",$2); print $2}')
if [ "$SKIP_BUILD" != "true" ]; then
  for entry in "${APP_SOURCES[@]}"; do
    app="${entry%%:*}"; src="$LAB_DIR/src/${entry#*:}"
    tag=$(printf '%s\n' "$RENDERED_IMAGES" | awk -F: -v a="/$app" 'index($1,a)==length($1)-length(a)+1 {print $NF; exit}')
    if [ -f "$src/Dockerfile" ]; then
      echo "▶ Building $app:${tag:-1.0.0} from $src..."
      IMAGE_TAG="${tag:-1.0.0}" CLUSTER_NAME="$CLUSTER_NAME" "$SCRIPT_DIR/build-and-load.sh" "$app" "$src" || echo "⚠️  Build failed for $app"
    else
      echo "ℹ️  No Dockerfile for $app in $src — skipping build."
    fi
  done
fi

# ── 8. Deploy Applications, Services, and Traffic CronJob ──────────────────
echo "▶ Deploying microservices via Helm chart lab-apps (single values.yaml)..."
helm upgrade --install lab-apps "$LAB_DIR/charts/lab-apps" \
  --namespace apps \
  -f "$LAB_APPS_VALUES"

echo "→ Deploying traffic CronJob..."
kubectl apply -f "$LAB_DIR/cluster/populate-cronjob.yaml"

echo "→ Waiting for microservices rollout in 'apps' namespace..."
FAILED_APPS=()
for deploy in $(kubectl get deployments -n apps -l app.kubernetes.io/part-of=lab-apps -o name); do
  app="${deploy#deployment.apps/}"
  if ! kubectl rollout status "$deploy" -n apps --timeout=240s; then
    FAILED_APPS+=("$app")
    echo "⚠️  $app not ready:"
    kubectl get pods -n apps -l "name=$app" 2>/dev/null || true
  fi
done

# ── 9. Deploy Datadog Monitors & Dashboard via Terraform ─────────────────────
if [ "$WITH_TERRAFORM" = "true" ] && [ -d "$LAB_DIR/terraform" ] && [ -n "${DATADOG_APP_KEY:-}" ]; then
  echo "▶ Deploying Datadog monitors & dashboard via Terraform..."
  export TF_VAR_datadog_api_key="$DATADOG_API_KEY"
  export TF_VAR_datadog_app_key="$DATADOG_APP_KEY"
  export TF_VAR_api_url="https://api.${DATADOG_SITE}/"
  [ -n "${NOTIFICATION_EMAIL:-}" ] && export TF_VAR_notification_email="$NOTIFICATION_EMAIL"
  (cd "$LAB_DIR/terraform" && terraform init -input=false >/dev/null && terraform apply -input=false -auto-approve)
else
  echo "ℹ️  Skipping Terraform monitors & dashboard (WITH_TERRAFORM=$WITH_TERRAFORM)"
fi

# ── 10. Traffic Generation ───────────────────────────────────────────────────
if [ "$RUN_TRAFFIC" = "true" ] && [ -f "$SCRIPT_DIR/populate.sh" ]; then
  echo "▶ Generating test traffic across all services..."
  "$SCRIPT_DIR/populate.sh" 1 || true
fi

echo ""
echo "========================================================================"
if [ ${#FAILED_APPS[@]} -eq 0 ]; then
  echo "✅ Stack deployment completed successfully!"
else
  echo "⚠️  Stack deployed with app failures: ${FAILED_APPS[*]}"
fi
echo "========================================================================"
echo "Use this kubeconfig:  export KUBECONFIG=$KUBECONFIG"
kubectl cluster-info
echo ""
echo "Pods (datadog):"; kubectl get pods -n datadog
echo ""
echo "Pods (apps):";    kubectl get pods -n apps

if [ "$WITH_TERRAFORM" = "true" ] && [ -f "$LAB_DIR/terraform/terraform.tfstate" ]; then
  DASH_URL=$(cd "$LAB_DIR/terraform" && terraform output -raw dashboard_url 2>/dev/null || true)
  [ -n "$DASH_URL" ] && echo "" && echo "📊 Datadog Dashboard: $DASH_URL"
fi

[ ${#FAILED_APPS[@]} -eq 0 ] || exit 1
