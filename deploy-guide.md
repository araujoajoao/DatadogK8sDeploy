# Datadog Kubernetes Observability Lab — Deploy Guide

Step-by-step commands to deploy the full stack from scratch, by hand.

> 💡 **First time?** Don't worry if these terms are new. Every tool and command is explained below. Just copy each block and paste it into your terminal. If a command fails, check the **Known Issues** section at the bottom.
>
> ⚡ **In a hurry?** `make up` runs every step of this guide for you, and `make down` removes everything. This guide shows what happens under the hood, so you can learn each piece.

All commands run from the **repository root**.

## Prerequisites

```bash
brew install kind kubectl helm jq
brew install --cask docker      # or any Docker-compatible runtime that is running
brew install terraform          # optional, only for Step 10
```

Verify:

```bash
docker info >/dev/null && echo "docker OK"
kind version && kubectl version --client && helm version
```

> 🍏 **On macOS with Apple Container instead of Docker?** The scripts detect it automatically (`CLUSTER_RUNTIME=auto`). Use `make up` in that case; the manual commands below assume **kind + Docker**.

You need:
- 🐶 A Datadog account (a free trial works) at [app.datadoghq.com](https://app.datadoghq.com)
- 🔑 An **API Key** and an **Application Key** from **Organization Settings**
- 📄 A `.env` file with your keys

Set up `.env` before running anything:

```bash
cp .env.example .env
# Edit .env: DATADOG_API_KEY, DATADOG_APP_KEY and DATADOG_SITE (datadoghq.com, datadoghq.eu, ...)
set -a; source .env; set +a
```

> ⚠️ `.env` is in `.gitignore`. Never commit real keys.

Every manual step below uses a dedicated kubeconfig, so the lab never touches your other clusters:

```bash
export CLUSTER_NAME=datadog-k8s-lab
export KUBECONFIG="$HOME/.kube/$CLUSTER_NAME.kubeconfig"
```

---

## Step 1 — Create the kind Cluster

> **What this does:** Spins up a Kubernetes cluster inside Docker containers on your laptop. It is free and takes about 2 minutes.
>
> 💡 **Beginner tip:** We use `kind` ("Kubernetes in Docker") because it's the fastest way to get a real Kubernetes cluster locally without cloud credentials.

```bash
kind create cluster --name "$CLUSTER_NAME" --config cluster/kind-config.yaml --kubeconfig "$KUBECONFIG"
```

Verify the nodes are `Ready`:

```bash
kubectl get nodes
```

---

## Step 2 — Add the Datadog Helm Repository

> **What this does:** The Datadog Helm chart is the official way to install the Datadog Agent on Kubernetes. All of its configuration lives in a single file: `helm/datadog-values.yaml`.
>
> 💡 **Beginner tip:** Helm is like `apt` or `brew` for Kubernetes. It installs and manages apps using pre-packaged "charts".

```bash
helm repo add datadog https://helm.datadoghq.com
helm repo update datadog
```

---

## Step 3 — Create the Datadog Secret

> **What this does:** A Kubernetes **Secret** stores sensitive data (your Datadog keys) inside the cluster. The Agent reads this Secret to authenticate with Datadog.
>
> 💡 **Beginner tip:** Never hardcode keys in YAML files. `helm/datadog-values.yaml` only points to the Secret by name (`datadog-secret`).

```bash
kubectl create namespace datadog
kubectl create secret generic datadog-secret \
  --from-literal=api-key="$DATADOG_API_KEY" \
  --from-literal=app-key="$DATADOG_APP_KEY" \
  -n datadog
```

---

## Step 4 — Build the Custom Agent Image (Zabbix)

> **What this does:** The **Cluster Checks Runners** use the official Agent image plus the community `datadog-zabbix` integration (see `agent-zabbix/Dockerfile`). We build it locally and load it into the cluster so the pods can start.
>
> 💡 **Beginner tip:** Not interested in Zabbix? You still need this image, because `helm/datadog-values.yaml` points the runners to it. The build takes about a minute.

```bash
docker build -t k8s-lab/agent:7.86.1-zabbix agent-zabbix/
kind load docker-image k8s-lab/agent:7.86.1-zabbix --name "$CLUSTER_NAME"
```

(`make build-agent` does the same.)

---

## Step 5 — Deploy the Datadog Agent

> **What this does:** The Datadog Agent collects **metrics**, **logs**, and **traces** from everything running in the cluster and sends them to Datadog.
>
> 💡 **Beginner tip:** The chart installs three parts:
> 1. a **DaemonSet** (`datadog`): one Agent pod per node;
> 2. the **Cluster Agent** (`datadog-cluster-agent`): watches the whole cluster and runs the admission controller that injects APM libraries (SSI);
> 3. the **Cluster Checks Runners** (`datadog-clusterchecks`): run checks that are not tied to a node, such as Zabbix.

```bash
helm upgrade --install datadog datadog/datadog \
  -n datadog \
  -f helm/datadog-values.yaml \
  --set datadog.site="${DATADOG_SITE:-datadoghq.com}"
```

Wait for the rollouts (that is, until the pods are ready):

```bash
kubectl rollout status daemonset/datadog -n datadog
kubectl rollout status deployment/datadog-cluster-agent -n datadog
kubectl rollout status deployment/datadog-clusterchecks -n datadog
```

Check in the Datadog UI: **Infrastructure → Kubernetes**, cluster `datadog-k8s-lab`. It appears in 2–3 minutes.

> 💡 **Beginner tip:** Don't worry if it takes a few minutes. The Agent needs to start, discover the cluster, and send its first batch of data.

---

## Step 6 — Namespaces, ConfigMaps and Lab Credentials

> **What this does:**
> - A **Namespace** is like a folder in Kubernetes. Apps go in `apps`, databases in `db`, and Apache/RabbitMQ stay in `default`.
> - A **ConfigMap** stores configuration files (like `httpd.conf`) outside the container image, so you can change settings without rebuilding.
> - The Secrets below hold **lab-only** passwords for RabbitMQ and PostgreSQL. They are not real credentials.

```bash
kubectl create namespace apps
kubectl create namespace db

kubectl apply -f configmap/apache-configmap.yaml
kubectl apply -f configmap/rabbitmq-configmap.yaml
kubectl apply -f configmap/postgres-init-config.yaml
kubectl apply -f configmap/java-logging-config.yaml
kubectl apply -f configmap/python-logging-patch.yaml

kubectl create secret generic rabbitmq-credentials \
  --from-literal=username=guest --from-literal=password=change-me-rabbitmq

for ns in default db apps; do
  kubectl create secret generic postgres-credentials \
    --from-literal=username=labuser \
    --from-literal=password=change-me-postgres \
    --from-literal=datadog-password=change-me-datadog \
    -n "$ns"
done
```

---

## Step 7 — Deploy the Infrastructure (Apache, RabbitMQ, PostgreSQL, Redis)

> **What this does:** Deploys the shared services the apps talk to:
> - **Apache**: a web server (the Agent reads `/server-status`)
> - **RabbitMQ**: a message broker
> - **PostgreSQL**: a database, monitored with **Database Monitoring (DBM)**
> - **Redis**: a cache
>
> 💡 **Beginner tip:** Each file has two parts: a **Deployment** (*what* to run) and a **Service** (*how* to reach it). The `ad.datadoghq.com/...` annotations tell the Agent which integration check to run on each pod (**Autodiscovery**).

```bash
kubectl apply -f app/apache-deployment.yaml \
              -f app/rabbitmq-deployment.yaml \
              -f app/postgres-deployment.yaml \
              -f app/redis.yaml

kubectl rollout status deployment/apache -n default
kubectl rollout status deployment/rabbitmq -n default
kubectl rollout status deployment/postgres -n db
kubectl rollout status deployment/redis -n db
```

Check that the Agent runs the integration checks (`agent check` runs on the node where the pod lives):

```bash
APACHE_NODE=$(kubectl get pod -l app=apache -o jsonpath='{.items[0].spec.nodeName}')
AGENT_POD=$(kubectl get pod -n datadog -l app=datadog \
  --field-selector spec.nodeName="$APACHE_NODE" -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n datadog "$AGENT_POD" -c agent -- agent check apache | tail -20
```

---

## Step 8 — (Optional) Deploy Zabbix

> **What this does:** Runs a Zabbix 7.0 server in the `zabbix` namespace and creates a read-only `datadog` user. The Cluster Checks Runner then pulls Zabbix metrics (`zabbix.*`) into Datadog.
>
> 💡 **Beginner tip:** This shows how Datadog can collect data from an *existing* monitoring tool through its API. You can skip it; the rest of the lab works without it.

```bash
kubectl create namespace zabbix
kubectl create secret generic zabbix-db-credentials \
  --from-literal=username=zabbix --from-literal=password=change-me-zabbix-db -n zabbix
kubectl apply -f app/zabbix.yaml
kubectl rollout status deployment/zabbix-server -n zabbix --timeout=300s
kubectl rollout status deployment/zabbix-web -n zabbix --timeout=300s
./scripts/zabbix-bootstrap.sh
```

Verify (after about 2 minutes): `make zabbix-status`, or search for `zabbix.` metrics in **Metrics → Explorer**.

---

## Step 9 — Build and Deploy the Applications

> **What this does:** Builds the 6 sample apps from `src/` and deploys them with **one Helm chart** (`charts/lab-apps`) and **one values file** (`charts/lab-apps/values.yaml`):
>
> | App | Language | Port |
> |---|---|---|
> | `csharp-app` | .NET (C#) | 8080 |
> | `python-app` | Python (Flask) | 5000 |
> | `dotnet-app` | .NET (ASP.NET Core) | 80 |
> | `java-app` | Java (Spring Boot) | 8080 |
> | `nodejs-app` | Node.js (Express) | 3000 |
> | `php-app` | PHP (Apache) | 80 |
>
> 💡 **Beginner tip:** Open `charts/lab-apps/values.yaml`. `defaults` applies to every app, and each entry under `apps:` overrides only what differs (port, log source, tag, APM language...). Adding an app is just a few lines there.

Build every image and load it into the cluster (takes a few minutes the first time):

```bash
make build-all
```

Each app is built with `docker build -t k8s-lab/<app>:<tag> src/<Dir>` and loaded with `kind load docker-image`.

Deploy the apps and the traffic generator:

```bash
helm upgrade --install lab-apps charts/lab-apps -n apps -f charts/lab-apps/values.yaml
kubectl apply -f cluster/populate-cronjob.yaml
kubectl get pods -n apps
```

Check that **Single Step Instrumentation (SSI)** injected only the library for each pod's language:

```bash
kubectl get pod -n apps -l app=java-app -o jsonpath='{.items[0].spec.initContainers[*].name}'; echo
# → datadog-lib-java-init datadog-init-apm-inject
```

> 💡 **Beginner tip:** SSI works by adding **init containers** that copy the tracing library into the pod *before* your app starts. You don't change any code. The pod label `lab-apps/apm-language` picks which library is injected (see `datadog.apm.instrumentation.targets` in `helm/datadog-values.yaml`).

Generate traffic (uses `kubectl port-forward`, nothing to expose):

```bash
make traffic
```

Or call one endpoint yourself:

```bash
kubectl port-forward -n apps svc/python-app 5000:5000 &
curl http://localhost:5000/api/dotnet     # Python → .NET: a distributed trace
kill %1
```

---

## Step 10 — (Optional) Deploy Monitors and Dashboard with Terraform

> **What this does:** Terraform creates **monitors** (alerts) and a **dashboard** in your Datadog account from code, instead of clicking through the UI.
>
> 💡 **Beginner tip:** **Infrastructure as Code (IaC)** means you describe what you want in files, and a tool (Terraform) makes it happen, and can also remove it cleanly when you're done.

```bash
export TF_VAR_datadog_api_key="$DATADOG_API_KEY"
export TF_VAR_datadog_app_key="$DATADOG_APP_KEY"
export TF_VAR_api_url="https://api.${DATADOG_SITE:-datadoghq.com}/"
export TF_VAR_notification_email="${NOTIFICATION_EMAIL:-notify@example.com}"

cd terraform
terraform init
terraform plan
terraform apply
cd ..
```

When Terraform asks `Do you want to perform these actions?`, type **yes**. (`make tf-plan` and `make tf-apply` do the same.)

Creates:

| Resource | Description |
|---|---|
| Monitor: **Pod Memory Usage Above 98%** | Warning at 95%, critical at 98%. Notifies by email. |
| Monitor: **Pod in CrashLoopBackOff** | Fires on a crash loop. Notifies by email. |
| Dashboard: **Application Error Dashboard** | Error rate, top errors, log stream, HTTP 5xx, service map. |

Verify:
- 🔔 **Monitors → Manage Monitors**: search `[k8s-lab]`
- 📊 **Dashboards → Dashboard List**: search `Application Error Dashboard`

---

## Step 11 — Validate the Full Stack

> **What this does:** Lists pods, services and the Agent status to confirm the deployment worked.
>
> 💡 **Beginner tip:** `kubectl get pods` is your best friend for debugging. If a pod shows `CrashLoopBackOff` or `Pending`, that's your first clue.

```bash
make status          # pods in apps, datadog, db, default and zabbix
make agent-status    # Agent hostname, checks and APM receiver
make logs APP=python-app
```

Or by hand:

```bash
kubectl get pods -A
helm list -A
AGENT_POD=$(kubectl get pod -n datadog -l app=datadog -o name | head -1)
kubectl exec -n datadog "$AGENT_POD" -c agent -- agent status | grep -E "APM Agent|Logs Agent|LogsProcessed" -A2
```

---

## Datadog UI

| What to check | Where | Filter |
|---|---|---|
| Cluster infrastructure | Infrastructure → Kubernetes | `kube_cluster_name:datadog-k8s-lab` |
| APM distributed traces | APM → Traces | `env:k8s-lab` |
| APM services | APM → Software Catalog | `env:k8s-lab` |
| Logs | Logs → Explorer | `env:k8s-lab` |
| Apache / RabbitMQ / Redis metrics | Metrics → Explorer | `apache.*`, `rabbitmq.*`, `redis.*` |
| PostgreSQL queries | APM → Database Monitoring | `env:k8s-lab` |
| Zabbix metrics (Step 8) | Metrics → Explorer | `zabbix.*` |
| Monitors (Step 10) | Monitors → Manage | `[k8s-lab]` |
| Dashboard (Step 10) | Dashboards → List | `Application Error Dashboard` |

---

## Teardown

> **What this does:** Removes the Datadog monitors and dashboard (if you used Terraform), then deletes the local cluster. Your laptop is back to its original state.
>
> 💡 **Beginner tip:** Run `terraform destroy` **before** deleting the cluster, so Terraform can still clean up what it created in Datadog.

```bash
# Only if you ran Step 10:
(cd terraform && terraform destroy)

kind delete cluster --name "$CLUSTER_NAME"
```

Or simply: `make down` (add `WITH_TERRAFORM=true` to also run `terraform destroy`).

---

## Known Issues & Fixes

| Issue | Root Cause | Fix Applied |
|---|---|---|
| `datadog-clusterchecks` pods in `ErrImagePull` | The custom Agent image (Step 4) was not built or not loaded into the cluster | Run `make build-agent` (or the Step 4 commands), then `kubectl rollout restart deployment/datadog-clusterchecks -n datadog` |
| App pods in `ErrImagePull` / `ImagePullBackOff` | The app images are built locally and never pulled from a registry | Run `make build-all` (or `make build APP=<name>`) before deploying |
| Apache 404 on `/server-status` | `mod_status` is not enabled in the default `httpd` config | `configmap/apache-configmap.yaml` enables it |
| All 5 APM libraries injected into every pod | SSI without targets injects every language library | `datadog.apm.instrumentation.targets` selects one library per pod via the `lab-apps/apm-language` label |
| python-app `dd.trace_id: "0"` in logs | `ddtrace` pre-installed in the image makes SSI skip injection | `configmap/python-logging-patch.yaml` loads `ddtrace.bootstrap.sitecustomize` |
| Zabbix metrics missing | The Datadog user was not created, or the Zabbix server is not in UTC | Run `make zabbix-bootstrap`; `app/zabbix.yaml` sets `TZ=UTC` |
| Migrated from Operator to Helm | Earlier versions of this lab used the Datadog Operator | Delete an old cluster first (`make down`) and start fresh with this guide |
| Helm schema error on `disabledNamespaces` | `enabledNamespaces` and `disabledNamespaces` are mutually exclusive | Only `enabledNamespaces` is used |
| Terraform asks for `api_key` | The `TF_VAR_*` variables are not exported | Export them as in Step 10, or use `make tf-plan` |
| `kind` not found / Docker not running | kind needs a running Docker daemon | Start Docker, or on macOS use Apple Container with `make up` |
