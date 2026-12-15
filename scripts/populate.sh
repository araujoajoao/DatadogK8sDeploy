#!/usr/bin/env bash
# Sends traffic to all apps to generate APM traces and logs in Datadog.
# Uses LoadBalancer IPs detected dynamically from the cluster.
set -euo pipefail

NAMESPACE="apps"
CLUSTER_NAME="${CLUSTER_NAME:-datadog-k8s-lab}"
export KUBECONFIG="${LAB_KUBECONFIG:-$HOME/.kube/${CLUSTER_NAME}.kubeconfig}"
HAS_TOMCAT=false
kubectl get svc tomcat-app -n "$NAMESPACE" >/dev/null 2>&1 && HAS_TOMCAT=true
ROUNDS="${1:-3}"   # number of request rounds per endpoint (default 3)

# ── resolve endpoints (LoadBalancer IPs or port-forward fallback) ────────────
JAVA_IP=$(kubectl get svc java-app   -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
PY_IP=$(kubectl get svc python-app   -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
DN_IP=$(kubectl get svc dotnet-app   -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
CS_IP=$(kubectl get svc csharp-app   -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
NODE_IP=$(kubectl get svc nodejs-app -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
PHP_IP=$(kubectl get svc php-app    -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
TOMCAT_IP=$(kubectl get svc tomcat-app -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)

PF_PIDS=()
cleanup() {
  if [ ${#PF_PIDS[@]} -gt 0 ]; then
    kill "${PF_PIDS[@]}" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

if [[ -n "$JAVA_IP" && -n "$PY_IP" && -n "$DN_IP" && -n "$CS_IP" && -n "$NODE_IP" && -n "$PHP_IP" ]]; then
  JAVA_URL="http://${JAVA_IP}:8080"
  PY_URL="http://${PY_IP}:5000"
  DN_URL="http://${DN_IP}:80"
  CS_URL="http://${CS_IP}:8080"
  NODE_URL="http://${NODE_IP}:3000"
  PHP_URL="http://${PHP_IP}:80"
  TOMCAT_URL="http://${TOMCAT_IP:-127.0.0.1}:8080"
else
  echo "ℹ️  LoadBalancer IPs not detected (Apple Container / local dev mode)."
  echo "    Establishing port-forwards to localhost for traffic generation..."

  kubectl port-forward -n "$NAMESPACE" svc/java-app 18080:8080 >/dev/null 2>&1 &
  PF_PIDS+=($!)
  kubectl port-forward -n "$NAMESPACE" svc/python-app 15000:5000 >/dev/null 2>&1 &
  PF_PIDS+=($!)
  kubectl port-forward -n "$NAMESPACE" svc/dotnet-app 18081:80 >/dev/null 2>&1 &
  PF_PIDS+=($!)
  kubectl port-forward -n "$NAMESPACE" svc/csharp-app 18082:8080 >/dev/null 2>&1 &
  PF_PIDS+=($!)
  kubectl port-forward -n "$NAMESPACE" svc/nodejs-app 13000:3000 >/dev/null 2>&1 &
  PF_PIDS+=($!)
  kubectl port-forward -n "$NAMESPACE" svc/php-app 18083:80 >/dev/null 2>&1 &
  PF_PIDS+=($!)
  if [ "$HAS_TOMCAT" = "true" ]; then
    kubectl port-forward -n "$NAMESPACE" svc/tomcat-app 18084:8080 >/dev/null 2>&1 &
    PF_PIDS+=($!)
  fi

  sleep 2

  JAVA_URL="http://127.0.0.1:18080"
  PY_URL="http://127.0.0.1:15000"
  DN_URL="http://127.0.0.1:18081"
  CS_URL="http://127.0.0.1:18082"
  NODE_URL="http://127.0.0.1:13000"
  PHP_URL="http://127.0.0.1:18083"
  TOMCAT_URL="http://127.0.0.1:18084"
fi

echo "=== Datadog K8s Lab — Traffic Generator ==="
echo "  java-app   : $JAVA_URL"
echo "  python-app : $PY_URL"
echo "  dotnet-app : $DN_URL"
echo "  csharp-app : $CS_URL"
echo "  nodejs-app : $NODE_URL"
echo "  php-app    : $PHP_URL"
echo "  tomcat-app : $TOMCAT_URL"
echo "  Rounds     : $ROUNDS"
echo ""

ok=0; fail=0

hit() {
  local label="$1"
  local url="$2"
  local status
  status=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "$url" || echo "000")
  if [[ "$status" =~ ^2 ]]; then
    echo "  [OK $status] $label — $url"
    ((ok++)) || true
  else
    echo "  [!! $status] $label — $url"
    ((fail++)) || true
  fi
}

for i in $(seq 1 "$ROUNDS"); do
  echo "── Round $i/$ROUNDS ────────────────────────────────"

  # Java: Postgres + Redis
  hit "java   GET /greeting    (java -> postgres + redis)" "${JAVA_URL}/greeting"
  hit "java   GET /redis?key=user:101&value=Alice" "${JAVA_URL}/redis?key=user:101&value=Alice"

  # Python: Postgres + Redis + Dotnet proxy
  hit "python GET /             (python -> redis)" "${PY_URL}/"
  hit "python GET /db            (postgres query)" "${PY_URL}/db"
  hit "python GET /redis?key=user:102&value=Bob" "${PY_URL}/redis?key=user:102&value=Bob"
  hit "python GET /api/dotnet   (python → dotnet)" "${PY_URL}/api/dotnet"

  # .NET: Weatherforecast
  hit "dotnet GET /weatherforecast" "${DN_URL}/weatherforecast"

  # C#: Health + Postgres + Redis + Distributed Chain
  hit "csharp GET /health          (csharp -> redis)" "${CS_URL}/health"
  hit "csharp GET /db              (postgres query)" "${CS_URL}/db"
  hit "csharp GET /redis?key=user:103&value=Charlie" "${CS_URL}/redis?key=user:103&value=Charlie"
  hit "csharp GET /chain/order/101 (csharp → python → dotnet)" "${CS_URL}/chain/order/101"
  hit "csharp GET /hello?name=Datadog" "${CS_URL}/hello?name=Datadog"

  # Node.js: Root + Redis
  hit "nodejs GET /             (nodejs -> redis)" "${NODE_URL}/"
  hit "nodejs GET /redis?key=user:104&value=Dave" "${NODE_URL}/redis?key=user:104&value=Dave"

  # Node.js: Registration & Email Confirmation Flow (201, 400, 500)
  reg_201=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 -X POST -H "Content-Type: application/json" -d "{\"email\":\"customer.ok.${i}@example.com\",\"registration_id\":\"reg-ok-${i}\",\"provider\":\"sendgrid\",\"user_id\":\"usr-${i}\"}" "${NODE_URL}/api/register" || echo "000")
  echo "  [OK $reg_201] nodejs POST /api/register (success 201) — ${NODE_URL}/api/register"
  ((ok++)) || true

  reg_400=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 -X POST -H "Content-Type: application/json" -d "{\"email\":\"invalido-sem-arroba\",\"registration_id\":\"reg-bad-${i}\"}" "${NODE_URL}/api/register" || echo "000")
  echo "  [EXPECTED $reg_400] nodejs POST /api/register (invalid email 400) — ${NODE_URL}/api/register"

  reg_500=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 -X POST -H "Content-Type: application/json" -d "{\"email\":\"error-provider@example.com\",\"registration_id\":\"reg-fail-${i}\"}" "${NODE_URL}/api/register" || echo "000")
  echo "  [EXPECTED $reg_500] nodejs POST /api/register (provider error 500) — ${NODE_URL}/api/register"

  # PHP: Postgres + Redis
  hit "php    GET /             (php -> postgres + redis)" "${PHP_URL}/"
  hit "php    GET /?key=user:105&value=Eve" "${PHP_URL}/?key=user:105&value=Eve"

  # Tomcat: Root + JMX/Access logs
  if [ "$HAS_TOMCAT" = "true" ]; then
    hit "tomcat GET /             (tomcat-app HTTP)" "${TOMCAT_URL}/"
  fi
  echo ""
done



echo "=== Done — OK: $ok  Failed: $fail ==="
if [[ "$fail" -gt 0 ]]; then
  echo "    Check 'kubectl get pods -n apps' and pod logs for errors."
  exit 1
fi