# =============================================================================
# Datadog K8s Lab — Makefile (kind or Apple Container + Helm)
# -----------------------------------------------------------------------------
# Usage (repo root):  make <target> [APP=... TAG=... CLUSTER_RUNTIME=kind|apple]
#
# Examples:
#   make up                                   # full lab (no Terraform)
#   make build APP=csharp-app TAG=1.0.1       # build one app image
#   make deploy-app APP=csharp-app TAG=1.0.1  # deploy one app (only it changes)
#   make release APP=csharp-app TAG=1.0.1     # build + deploy-app
#   make deploy-app APP=java-app TAG=1.0.1 DRY_RUN=true
#   make status | logs APP=python-app | traffic
# =============================================================================

SHELL := /bin/bash
.DEFAULT_GOAL := help

# ── Variables (override on the command line) ──────────────────────────────────
CLUSTER_NAME   ?= datadog-k8s-lab
CLUSTER_RUNTIME ?= auto
# Dedicated lab kubeconfig: ignores any KUBECONFIG inherited from your shell
LAB_KUBECONFIG ?= $(HOME)/.kube/$(CLUSTER_NAME).kubeconfig
NAMESPACE      ?= apps
RELEASE        ?= lab-apps
CHART          ?= charts/lab-apps
VALUES         ?= $(CHART)/values.yaml
IMAGE_REPO     ?= k8s-lab
APP            ?=
TAG            ?= 1.0.0
DRY_RUN        ?= false
WITH_TERRAFORM ?= false
SKIP_RESTART   ?= false

DD_RELEASE     ?= datadog
DD_NAMESPACE   ?= datadog
DD_VALUES      ?= helm/datadog-values.yaml

export KUBECONFIG := $(LAB_KUBECONFIG)
export LAB_KUBECONFIG
export CLUSTER_NAME
export CLUSTER_RUNTIME

# App -> source directory
SRC_csharp-app := src/CsharpApi
SRC_dotnet-app := src/DotnetApp
SRC_python-app := src/PythonApp
SRC_java-app   := src/JavaApp
SRC_nodejs-app := src/NodejsApp
SRC_php-app    := src/PhpApp
BUILDABLE_APPS := csharp-app dotnet-app python-app java-app nodejs-app php-app

ifeq ($(DRY_RUN),true)
HELM_DRY := --dry-run=client
else
HELM_DRY := --wait --timeout 5m
endif

# ── Guards ───────────────────────────────────────────────────────────────────
.PHONY: _require-app _require-src
_require-app:
	@if [ -z "$(APP)" ]; then echo "❌ Set APP=<name>. Apps in values: $$(awk '/^apps:/{f=1;next} f && /^  [a-z0-9-]+:$$/{gsub(/[: ]/,"");printf "%s ",$$0}' $(VALUES))"; exit 1; fi
	@if ! grep -qE '^  $(APP):$$' $(VALUES); then echo "❌ APP '$(APP)' is not defined in $(VALUES) (apps.<name>)."; exit 1; fi

_require-src: _require-app
	@if [ -z "$(SRC_$(APP))" ]; then echo "❌ '$(APP)' has no source code in this lab (image comes from the registry)."; exit 1; fi

# ── Help ─────────────────────────────────────────────────────────────────────
.PHONY: help
help: ## List available targets
	@echo "Datadog K8s Lab — targets (vars: APP, TAG, DRY_RUN, VALUES, CLUSTER_NAME, CLUSTER_RUNTIME, LAB_KUBECONFIG)"
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-16s\033[0m %s\n",$$1,$$2}'

# ── Lab lifecycle ──────────────────────────────────────────────────────────
.PHONY: up down
up: ## Create cluster + Datadog + infra + apps (WITH_TERRAFORM=false by default)
	WITH_TERRAFORM=$(WITH_TERRAFORM) ./scripts/deploy-up.sh

down: ## Delete the local cluster (WITH_TERRAFORM=true also destroys monitors/dashboard)
	WITH_TERRAFORM=$(WITH_TERRAFORM) ./scripts/deploy-down.sh

# ── Build ────────────────────────────────────────────────────────────────────
.PHONY: build build-all
build: _require-src ## Build one app image: APP=<name> TAG=<tag>
	IMAGE_REPO=$(IMAGE_REPO) IMAGE_TAG=$(TAG) SKIP_RESTART=$(SKIP_RESTART) ./scripts/build-and-load.sh $(APP) $(SRC_$(APP))

build-all: ## Build every app that has source code (TAG=<tag>)
	@for a in $(BUILDABLE_APPS); do $(MAKE) --no-print-directory build APP=$$a TAG=$(TAG) || exit 1; done

# ── Deploy (single Helm chart lab-apps) ──────────────────────────────────────
.PHONY: deploy deploy-app release rollback
deploy: ## Deploy ALL apps from values.yaml (source of truth)
	helm upgrade --install $(RELEASE) $(CHART) -n $(NAMESPACE) --create-namespace -f $(VALUES) $(HELM_DRY)

deploy-app: _require-app ## Deploy ONE app changing only its tag: APP=<name> TAG=<tag>
	helm upgrade --install $(RELEASE) $(CHART) -n $(NAMESPACE) --reuse-values \
	  --set apps.$(APP).tag=$(TAG) $(HELM_DRY)
	@if [ "$(DRY_RUN)" != "true" ]; then kubectl rollout status deployment/$(APP) -n $(NAMESPACE) --timeout=180s; fi

release: SKIP_RESTART := true
release: build deploy-app ## build + deploy-app: APP=<name> TAG=<tag>

rollback: ## Roll lab-apps back to the previous revision (optional REVISION=<n>)
	helm rollback $(RELEASE) $(REVISION) -n $(NAMESPACE) --wait

# ── Datadog Agent ────────────────────────────────────────────────────────────
.PHONY: agent-upgrade agent-status
agent-upgrade: ## Apply helm/datadog-values.yaml to the Datadog Agent release
	helm upgrade --install $(DD_RELEASE) datadog/datadog -n $(DD_NAMESPACE) -f $(DD_VALUES) $(HELM_DRY)

agent-status: ## Short agent status (hostname, checks, APM receiver)
	kubectl exec -n $(DD_NAMESPACE) ds/$(DD_RELEASE) -c agent -- agent status | sed -n '/Hostnames/,/^$$/p;/Running Checks/,/=====/p' | head -60

# ── Zabbix ──────────────────────────────────────────────────────────────────
.PHONY: build-agent zabbix-up zabbix-bootstrap zabbix-status
build-agent: ## Build the custom Agent image with datadog-zabbix (AGENT_VERSION, ZABBIX_CHECK_VERSION)
	./scripts/build-agent-image.sh

zabbix-up: ## Deploy Zabbix 7.0 (ns zabbix) and create the read-only Datadog user
	kubectl create namespace zabbix --dry-run=client -o yaml | kubectl apply -f - >/dev/null
	kubectl create secret generic zabbix-db-credentials --from-literal=username=zabbix --from-literal=password=change-me-zabbix-db -n zabbix --dry-run=client -o yaml | kubectl apply -f - >/dev/null
	kubectl apply -f app/zabbix.yaml
	@for d in zabbix-postgres zabbix-server zabbix-web; do kubectl rollout status deployment/$$d -n zabbix --timeout=300s; done
	./scripts/zabbix-bootstrap.sh

zabbix-bootstrap: ## (Re)create the read-only "datadog" user through the Zabbix API
	./scripts/zabbix-bootstrap.sh

zabbix-status: ## Zabbix pods + cluster check dispatch + zabbix check status on the runner
	@kubectl get pods -n zabbix; echo
	@kubectl exec -n $(DD_NAMESPACE) deploy/$(DD_RELEASE)-cluster-agent -- datadog-cluster-agent clusterchecks 2>/dev/null | grep -B2 -A8 -i zabbix || echo "⚠️  zabbix is not dispatched as a cluster check"
	@echo; kubectl exec -n $(DD_NAMESPACE) deploy/$(DD_RELEASE)-clusterchecks -- agent integration show datadog-zabbix 2>/dev/null | grep -v ' | CORE | ' || true
	@echo; for p in $$(kubectl get pods -n $(DD_NAMESPACE) -l app=$(DD_RELEASE)-clusterchecks -o name); do echo "== $$p"; kubectl exec -n $(DD_NAMESPACE) $$p -- agent status 2>/dev/null | sed -n '/^    zabbix/,/^$$/p'; done

# ── Validation ───────────────────────────────────────────────────────────────
.PHONY: lint template validate
lint: ## helm lint the lab-apps chart
	helm lint $(CHART) -f $(VALUES)

template: ## Render the chart (APP=<name> shows only that app's objects)
	@if [ -n "$(APP)" ]; then \
	  helm template $(RELEASE) $(CHART) -n $(NAMESPACE) -f $(VALUES) --set apps.$(APP).tag=$(TAG) \
	  | awk -v app="$(APP)" 'BEGIN{RS="\n---\n"} $$0 ~ "\n  name: "app"(-env)?\n" {print "---\n"$$0}'; \
	else helm template $(RELEASE) $(CHART) -n $(NAMESPACE) -f $(VALUES); fi

validate: lint ## lint + render the Datadog chart and the apps chart (client-side only)
	helm template $(DD_RELEASE) datadog/datadog -n $(DD_NAMESPACE) -f $(DD_VALUES) > /dev/null && echo "✔ datadog/datadog renders with $(DD_VALUES)"
	helm template $(RELEASE) $(CHART) -n $(NAMESPACE) -f $(VALUES) > /dev/null && echo "✔ lab-apps renders"

# ── Operations ────────────────────────────────────────────────────────────────
.PHONY: status logs restart traffic history
status: ## Pods in apps, datadog, db, default and zabbix
	@kubectl get pods -n $(NAMESPACE) -o wide; echo; kubectl get pods -n $(DD_NAMESPACE); echo; kubectl get pods -n db; kubectl get pods -n default; echo; kubectl get pods -n zabbix

logs: _require-app ## Tail app logs: APP=<name>
	kubectl logs -n $(NAMESPACE) deploy/$(APP) --tail=100 -f

restart: _require-app ## Restart an app: APP=<name>
	kubectl rollout restart deployment/$(APP) -n $(NAMESPACE)
	kubectl rollout status deployment/$(APP) -n $(NAMESPACE) --timeout=180s

traffic: ## Generate traffic on all apps (ROUNDS=<n>, default 3)
	./scripts/populate.sh $(or $(ROUNDS),3)

history: ## Revision history of the lab-apps release
	helm history $(RELEASE) -n $(NAMESPACE)

# ── Terraform (monitors + dashboard) ─────────────────────────────────────────
.PHONY: tf-plan tf-apply
tf-plan: ## terraform plan using the keys in .env
	@set -a; source .env; set +a; export TF_VAR_datadog_api_key=$$DATADOG_API_KEY TF_VAR_datadog_app_key=$$DATADOG_APP_KEY TF_VAR_api_url=https://api.$${DATADOG_SITE:-datadoghq.com}/; \
	  cd terraform && terraform init -input=false >/dev/null && terraform plan -input=false

tf-apply: ## terraform apply (asks for confirmation)
	@set -a; source .env; set +a; export TF_VAR_datadog_api_key=$$DATADOG_API_KEY TF_VAR_datadog_app_key=$$DATADOG_APP_KEY TF_VAR_api_url=https://api.$${DATADOG_SITE:-datadoghq.com}/; \
	  cd terraform && terraform init -input=false >/dev/null && terraform apply -input=false
