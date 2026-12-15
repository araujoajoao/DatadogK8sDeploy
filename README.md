# Datadog Kubernetes Observability Lab

[![English](https://img.shields.io/badge/📖_Language-🇺🇸_English_(Active)-2ea44f?style=for-the-badge)](#) [![Português](https://img.shields.io/badge/🇧🇷_Idioma-Português_(PT--BR)-lightgrey?style=for-the-badge)](./README.pt-br.md)

[![Validate](https://github.com/araujoajoao/DatadogK8sDeploy/actions/workflows/validate.yml/badge.svg)](https://github.com/araujoajoao/DatadogK8sDeploy/actions/workflows/validate.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Terraform](https://img.shields.io/badge/terraform-%235835CC.svg?style=flat&logo=terraform&logoColor=white)](https://www.terraform.io/)
[![Kubernetes](https://img.shields.io/badge/kubernetes-%23326ce5.svg?style=flat&logo=kubernetes&logoColor=white)](https://kubernetes.io/)

> 👶 **Designed for Complete Beginners (Zero Kubernetes & Datadog Experience Required):**
> Learn **observability** — how to inspect, trace, and debug modern distributed microservices — using **Datadog** on a **100% free local Kubernetes cluster** on your laptop. No cloud bills ($0 cost), no complex setup, and zero tracing code to write!

---

## 🆕 New to Observability? Start Here!

**Observability** means understanding what your software is doing by looking at its **traces**, **logs**, and **metrics** — instead of guessing.

Modern applications are made of many small services talking to each other. When something breaks, you need three types of signals to figure out why:

- 📊 **Metrics** — numbers measured over time (CPU %, memory usage, request count, error rate)
- 📝 **Logs** — timestamped text records of what happened inside each service (`ERROR: database connection failed`)
- 🔗 **Traces** — a complete record of one request's journey as it hops through multiple services, showing exactly where time was spent and which service failed

This lab teaches you how to collect all three automatically on a local cluster, **with zero prior experience**.

### What You Will Learn

By the end of this lab, you will understand:

1. ✅ How Kubernetes runs apps in containers and how namespaces organize them
2. ✅ What **APM (Application Performance Monitoring)** is and why it matters
3. ✅ What **distributed tracing** is — following one request across multiple apps
4. ✅ What **logs** are and how to correlate them with traces
5. ✅ What **metrics** are and how to collect them from infrastructure (Apache, RabbitMQ)
6. ✅ How **Datadog SSI (Single Step Instrumentation)** auto-injects tracing with zero code changes
7. ✅ How to define alerts and dashboards as code with **Terraform**

---

## 🎯 Why This Lab?

Most observability tutorials assume you already know Kubernetes, Datadog, and distributed systems. **This one doesn't.**

You will:
- 🏗️ **Build** 6 polyglot apps (.NET, Java, Python, Node.js, PHP) on a **free local cluster** ([kind](https://kind.sigs.k8s.io/), or Apple Container on Apple silicon Macs)
- 🔗 **Trace** one request across **.NET → Python → .NET** — and see the **same trace ID** in every service
- 📝 **Correlate logs with traces** — every log line shows the `trace_id` automatically
- 📊 **See infrastructure metrics** — Apache, RabbitMQ, Redis and PostgreSQL (with Database Monitoring)
- ⚡ **Use zero-manual-instrumentation** — Datadog SSI injects only the tracing library each pod needs
- 📦 **Deploy like a real team** — one Helm chart + one `values.yaml` for all apps, driven by a `Makefile`
- 🔔 **Create alerts as code** *(optional)* — Terraform provisions Datadog monitors and a dashboard
- 🧩 **Advanced module** *(optional)* — collect Zabbix data with a Datadog community integration

**Cost:** $0 — runs entirely on your laptop.
**Time:** ~30 minutes (most of it is the first image build).
**Prerequisites:** None. We explain every tool as we use it.

---

## 📚 Key Concepts for Beginners

| Term | Plain English | What We'll Do |
|---|---|---|
| **APM** | Watching how your apps perform — response times, errors, slow endpoints | See APM traces in Datadog for every request |
| **Distributed Tracing** | Following one user request as it hops through multiple services | A request hits Java → Python → .NET, all with the **same trace ID** |
| **Single Step Instrumentation (SSI)** | Datadog automatically injects tracing code into your apps — you write **zero** tracing code | One YAML setting enables it for all apps |
| **Log-Trace Correlation** | Every log line carries the same `trace_id` as the APM trace, so you can jump from logs to traces instantly | See `dd.trace_id` in every container log |
| **Metrics** | Numbers measured over time — CPU, memory, request count | View RabbitMQ queues, Apache requests, Redis and PostgreSQL |
| **Infrastructure Monitoring** | Watching the "plumbing" — proxies, message brokers, databases | Monitor Apache and RabbitMQ alongside app traces |
| **Alerting as Code** | Defining when to notify you (e.g., "memory > 98%") in Terraform files instead of clicking in a UI | Deploy monitors and dashboards with `terraform apply` |

> 📖 **Want deeper definitions?** See [GLOSSARY.md](./GLOSSARY.md).

---

## 🏗️ Architecture (What You'll Build)

```
┌──────────────────────────────────────────────────────────────┐
│  Your laptop — local Kubernetes cluster (kind)               │
│                                                              │
│  namespace apps (one Helm chart: charts/lab-apps)            │
│    csharp-app ──> python-app ──> dotnet-app   same trace ID  │
│    java-app ──> PostgreSQL + Redis                           │
│    nodejs-app (sign-up flow)     php-app                     │
│                                                              │
│  namespaces db + default: PostgreSQL, Redis, Apache, RabbitMQ│
│  namespace datadog: Agent, Cluster Agent, Cluster Checks     │
└──────────────────────────────────────────────────────────────┘
```

A request to `csharp-app /chain/order/101` calls `python-app`, which calls `dotnet-app` — Datadog traces the whole journey. The traffic generator (`make traffic`) exercises every app for you.

---

## ⚙️ Post-Clone Setup: What You Need to Change

> [!IMPORTANT]
> **Summary: You only need to edit ONE file: [`.env`](.env).**
> You do **not** need a Docker Hub account and you do **not** need to edit any Kubernetes YAML. `make up` builds the app images locally and loads them into your cluster for you.

### 📋 Configuration Matrix

| File / Component | Setting / Variable | Type | Action Required |
|---|---|---|---|
| **[`.env`](.env)** | `DATADOG_API_KEY` | 🔴 **Mandatory** | Paste your Datadog API Key |
| **[`.env`](.env)** | `DATADOG_APP_KEY` | 🔴 **Mandatory** | Paste your Datadog Application Key (used by Terraform) |
| **[`.env`](.env)** | `DATADOG_SITE` | 🟡 **Regional** | Change only if your account is outside US1 (e.g., `datadoghq.eu`, `us3.datadoghq.com`, `us5.datadoghq.com`, `ap1.datadoghq.com`). Defaults to `datadoghq.com` |
| **[`.env`](.env)** | `NOTIFICATION_EMAIL` | ⚪ **Optional** | Email to receive monitor alert notifications (defaults to `notify@example.com`) |
| `charts/lab-apps/values.yaml` | All apps (image tag, ports, log source, APM language) | 🟢 **Do Not Edit** (until you want to experiment) | One file describes every app |
| `helm/datadog-values.yaml` | Datadog Agent, SSI, log collection | 🟢 **Do Not Edit** | Pre-configured Single Step Instrumentation |
| `app/*.yaml` | Infrastructure | 🟢 **Do Not Edit** | Official images (`postgres`, `redis`, `httpd`, `rabbitmq`) |
| `terraform/*.tf` | Alerts as Code | 🟢 **Do Not Edit** | Reads your credentials from `.env` |

---

### 🔑 Step-by-Step Setup

```bash
# 1. Copy the example environment file
cp .env.example .env

# 2. Open .env in your editor
nano .env   # or: code .env, vim .env
```

Fill in your real values:
```bash
# 🔴 REQUIRED: From Datadog -> Organization Settings -> API Keys / Application Keys
DATADOG_API_KEY="your_real_api_key_here"
DATADOG_APP_KEY="your_real_app_key_here"

# 🟡 REGIONAL: Match your Datadog login domain (defaults to datadoghq.com)
# Examples: datadoghq.com (US1), datadoghq.eu (EU), us3.datadoghq.com (US3), us5.datadoghq.com (US5)
DATADOG_SITE="datadoghq.com"

# ⚪ OPTIONAL: Email for monitor alerts (defaults to notify@example.com)
NOTIFICATION_EMAIL="your-email@example.com"
```

---

## 🚀 Quick Start (4 Steps)

```bash
# Step 1: Install the tools (see Prerequisites below) and start Docker
# Step 2: Clone this repo
git clone https://github.com/araujoajoao/DatadogK8sDeploy.git
cd DatadogK8sDeploy

# Step 3: Configure credentials (only .env needs editing!)
cp .env.example .env
# Open .env and fill in DATADOG_API_KEY and DATADOG_APP_KEY

# Step 4: Create the cluster and deploy everything (Datadog Agent, databases, 6 apps, traffic)
make up
```

`make up` checks your API key, creates the `datadog-k8s-lab` kind cluster, installs the Datadog Agent with Helm, builds and loads the app images, deploys everything and sends some traffic. Other useful commands:

```bash
make help                                 # every available command
make status                               # pods of every namespace
make traffic                              # send more requests to all apps
make logs APP=python-app                  # follow one app's logs
make release APP=csharp-app TAG=1.0.2     # build + deploy a new version of one app
make up WITH_TERRAFORM=true               # also create the Datadog monitors and dashboard
make down                                 # delete the cluster
```

🎯 **That was the short version. For the step-by-step guide with explanations, see [deploy-guide.md](./deploy-guide.md).**

---

## ✅ Prerequisites

You need these tools installed. On macOS, use `brew install`; on Linux/Windows (WSL2), follow each tool's install page:

| Tool | What It Does | Install Command (macOS) |
|---|---|---|
| **Docker** | Runs containers (kind uses it to create the cluster) | [Docker Desktop](https://docs.docker.com/get-docker/) or any Docker engine |
| **kind** | Runs a local Kubernetes cluster inside Docker | `brew install kind` |
| **kubectl** | Command-line tool to talk to Kubernetes | `brew install kubectl` |
| **helm** | Package manager for Kubernetes apps | `brew install helm` |
| **make, jq, curl** | Run the lab commands | `brew install jq` (make and curl come with macOS) |
| **terraform** *(optional)* | Infrastructure-as-code for Datadog resources | `brew install terraform` |

Also:
- [A free Datadog account](https://app.datadoghq.com)
- [A Datadog API Key and App Key](https://docs.datadoghq.com/account_management/api-app-keys/)

> 🍏 **Apple silicon Mac without Docker?** The lab also runs on [Apple Container](https://github.com/apple/container) ≥ 1.7: `make up CLUSTER_RUNTIME=apple`. With the default `CLUSTER_RUNTIME=auto`, kind is used when Docker is running, otherwise Apple Container.

---

## 📂 Project Structure

| Folder | What's Inside | For Beginners |
|---|---|---|
| `Makefile` | Every lab command (`make help`) | Your remote control for the lab |
| `charts/lab-apps/` | One Helm chart for all 6 apps (`values.yaml` + templates) | How real teams deploy many services with one template |
| `helm/` | Datadog Agent Helm values (SSI, logs, APM, cluster checks) | The Datadog "watchman" configuration |
| `cluster/` | kind cluster config + traffic CronJob | The shape of your local cluster |
| `app/` | PostgreSQL, Redis, Apache, RabbitMQ (+ optional Zabbix) | The shared infrastructure your apps depend on |
| `configmap/` | Logging patches and database init scripts | Tweaks to make logs and traces work together |
| `src/` | Source code + Dockerfiles (.NET, Java, Python, Node.js, PHP) | The applications you'll trace and monitor |
| `scripts/` | `deploy-up.sh`, `deploy-down.sh`, build and traffic scripts | What `make` runs under the hood |
| `terraform/` | Monitors + Dashboard as code *(optional)* | Code that creates alerts in Datadog — instead of clicking in the UI |
| `agent-zabbix/` | Custom Agent image with the Zabbix integration *(advanced)* | How to add a community integration |
| `service-catalog/` | Datadog Software Catalog definitions | Ownership and metadata for each service |

---

## 🔥 What to Check in Datadog After Deploying

Open [app.datadoghq.com](https://app.datadoghq.com) and look for:

| Tab | What You'll See | Filter |
|---|---|---|
| **APM → Traces** | Request flowing csharp-app → python-app → dotnet-app | `env:k8s-lab` |
| **APM → Services** | Service map of your 6 apps | `env:k8s-lab` |
| **Infrastructure → Containers** | Your pods and resource usage | `kube_cluster_name:datadog-k8s-lab` |
| **APM → Database Monitoring** | PostgreSQL queries and explain plans | `env:k8s-lab` |
| **Logs → Explorer** | Every log line with `trace_id` | `env:k8s-lab` |
| **Dashboards** *(with Terraform)* | Application Error Dashboard | Search "Error Dashboard" |
| **Monitors** *(with Terraform)* | Crash-loop and memory alerts | Search `[k8s-lab]` |

---

## 🛠️ Troubleshooting & FAQ

**Q: Which files do I need to edit after cloning?**
> **Only `.env`!** Copy `.env.example` to `.env` and fill in your `DATADOG_API_KEY` and `DATADOG_APP_KEY`. No Kubernetes YAMLs, Dockerfiles, or Terraform files need to be edited.

**Q: Do I need a Docker Hub account or do I need to build images myself?**
> **No.** `make up` builds the app images from `src/` on your machine and loads them into the cluster — nothing is pushed anywhere. Infrastructure uses official images (`postgres`, `redis`, `httpd`, `rabbitmq`).

**Q: What if my Datadog account is on the EU region (`datadoghq.eu`) or US3/US5?**
> Just set `DATADOG_SITE=datadoghq.eu` in your `.env`. `make up` validates your key against that site and passes it to Helm and Terraform.

**Q: I'm new to Kubernetes — is this too advanced?**
> Not at all. Every command is explained in the [deploy guide](./deploy-guide.md). You only need to copy-paste and run.

**Q: What is a "trace" in simple terms?**
> When a user clicks a button, that creates one request. If the request goes through 3 apps before responding, a **trace** records the entire journey — including how long each app took.

**Q: Do I need to write tracing code?**
> **No.** Datadog SSI injects tracing automatically — and only the library for each pod's language (see `apm_language` in `charts/lab-apps/values.yaml`).

**Q: What if something fails?**
> Every step in the [deploy guide](./deploy-guide.md) has a "Verify" section so you know if it worked.

**Q: How do I clean up?**
> Run `make down` (add `WITH_TERRAFORM=true` if you created the monitors and dashboard).

---

## 🛣️ Learning Path: What to Do Next

1. ✅ **Finish this lab** — deploy everything and see traces in Datadog
2. 📖 **Read [GLOSSARY.md](./GLOSSARY.md)** — deepen your understanding of observability terms
3. 🔧 **Modify the apps** — change a tag in `charts/lab-apps/values.yaml`, run `make deploy`, and watch Datadog update in real time
4. 🔔 **Edit Terraform** — change an alert threshold and run `make tf-apply`
5. 🧩 **Try the Zabbix module** — see the Zabbix section of [deploy-guide.md](./deploy-guide.md)
6. 🌐 **Try it on a real cloud provider** — replace `kind` with EKS, GKE, or AKS

---

## 🤝 Contributing

We welcome contributions! See [CONTRIBUTING.md](./CONTRIBUTING.md) for guidelines.

## 📄 License

[MIT License](./LICENSE)

---

> 💡 **Tip:** If you're ever stuck, every command in this repo is explained line-by-line in [deploy-guide.md](./deploy-guide.md). You don't need to memorize anything — just follow the steps!
