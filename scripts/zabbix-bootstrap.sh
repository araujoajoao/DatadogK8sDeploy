#!/usr/bin/env bash
# ==============================================================================
# Creates (idempotently) the read-only "datadog" Zabbix user through the JSON-RPC API.
#   - usergroup "Datadog read-only" with read permission (2) on the hostgroup
#     "Zabbix servers"
#   - user "datadog" with the default "User role" (roleid 1)
# The Datadog integration only needs host.get / item.get / history.get (read).
#
# Env: ZBX_ADMIN_USER=Admin ZBX_ADMIN_PASS=zabbix (image defaults — lab only)
#      ZBX_DD_USER=datadog  ZBX_DD_PASS (must match zabbix.yaml in
#      helm/datadog-values.yaml → clusterAgent.confd)
#      ZBX_HOSTGROUP="Zabbix servers"
# ==============================================================================
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-datadog-k8s-lab}"
export KUBECONFIG="${LAB_KUBECONFIG:-$HOME/.kube/${CLUSTER_NAME}.kubeconfig}"
ZBX_ADMIN_USER="${ZBX_ADMIN_USER:-Admin}"
ZBX_ADMIN_PASS="${ZBX_ADMIN_PASS:-zabbix}"
ZBX_DD_USER="${ZBX_DD_USER:-datadog}"
ZBX_DD_PASS="${ZBX_DD_PASS:-Change-Me-Dd-Zbx-2026}"
ZBX_HOSTGROUP="${ZBX_HOSTGROUP:-Zabbix servers}"
LOCAL_PORT="${LOCAL_PORT:-18080}"
API="http://127.0.0.1:${LOCAL_PORT}/api_jsonrpc.php"

kubectl rollout status deployment/zabbix-web -n zabbix --timeout=300s >/dev/null

kubectl port-forward -n zabbix svc/zabbix-web "${LOCAL_PORT}:8080" >/dev/null 2>&1 &
PF_PID=$!
trap 'kill "$PF_PID" 2>/dev/null || true' EXIT

# rpc <method> <params-json> [token]
rpc() {
  local auth=()
  [ -n "${3:-}" ] && auth=(-H "Authorization: Bearer $3")
  curl -sS -m 15 -H 'Content-Type: application/json-rpc' ${auth[@]+"${auth[@]}"} \
    -d "{\"jsonrpc\":\"2.0\",\"method\":\"$1\",\"params\":$2,\"id\":1}" "$API"
}

# The DB schema is created by zabbix-server on first start: wait until login works
echo "→ Waiting for Zabbix API login..."
TOKEN=""
for _ in $(seq 1 60); do
  TOKEN=$(rpc user.login "$(jq -nc --arg u "$ZBX_ADMIN_USER" --arg p "$ZBX_ADMIN_PASS" '{username:$u,password:$p}')" 2>/dev/null | jq -r '.result // empty' 2>/dev/null || true)
  [ -n "$TOKEN" ] && break
  sleep 5
done
[ -n "$TOKEN" ] || { echo "❌ Zabbix API login failed (${ZBX_ADMIN_USER})."; exit 1; }
echo "→ Zabbix API $(rpc apiinfo.version '{}' | jq -r .result)"

GROUPID=$(rpc hostgroup.get "$(jq -nc --arg n "$ZBX_HOSTGROUP" '{output:["groupid"],filter:{name:[$n]}}')" "$TOKEN" | jq -r '.result[0].groupid // empty')
[ -n "$GROUPID" ] || { echo "❌ Hostgroup '$ZBX_HOSTGROUP' not found."; exit 1; }

UGRP=$(rpc usergroup.get '{"output":["usrgrpid"],"filter":{"name":["Datadog read-only"]}}' "$TOKEN" | jq -r '.result[0].usrgrpid // empty')
if [ -z "$UGRP" ]; then
  UGRP=$(rpc usergroup.create "$(jq -nc --arg g "$GROUPID" '{name:"Datadog read-only",hostgroup_rights:[{id:$g,permission:2}]}')" "$TOKEN" | jq -r '.result.usrgrpids[0] // empty')
  [ -n "$UGRP" ] || { echo "❌ usergroup.create failed."; exit 1; }
  echo "→ Created usergroup 'Datadog read-only' (read on '$ZBX_HOSTGROUP')"
fi

USERID=$(rpc user.get "$(jq -nc --arg u "$ZBX_DD_USER" '{output:["userid"],filter:{username:[$u]}}')" "$TOKEN" | jq -r '.result[0].userid // empty')
if [ -z "$USERID" ]; then
  RESP=$(rpc user.create "$(jq -nc --arg u "$ZBX_DD_USER" --arg p "$ZBX_DD_PASS" --arg g "$UGRP" '{username:$u,passwd:$p,roleid:"1",usrgrps:[{usrgrpid:$g}]}')" "$TOKEN")
  echo "$RESP" | jq -e '.result.userids[0]' >/dev/null || { echo "❌ user.create failed: $(echo "$RESP" | jq -c .error)"; exit 1; }
  echo "→ Created user '$ZBX_DD_USER'"
else
  echo "→ User '$ZBX_DD_USER' already exists"
fi

# Read check using the Datadog user itself
DD_TOKEN=$(rpc user.login "$(jq -nc --arg u "$ZBX_DD_USER" --arg p "$ZBX_DD_PASS" '{username:$u,password:$p}')" | jq -r '.result // empty')
[ -n "$DD_TOKEN" ] || { echo "❌ Login as '$ZBX_DD_USER' failed."; exit 1; }
HOSTS=$(rpc host.get '{"output":["host"]}' "$DD_TOKEN" | jq -r '[.result[].host] | join(", ")')
echo "✅ '$ZBX_DD_USER' can read hosts: ${HOSTS:-<none>}"
rpc user.logout '{}' "$DD_TOKEN" >/dev/null || true
rpc user.logout '{}' "$TOKEN" >/dev/null || true
