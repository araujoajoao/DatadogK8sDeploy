# Laboratório de Observabilidade com Datadog e Kubernetes

[![English](https://img.shields.io/badge/📖_Language-🇺🇸_English-lightgrey?style=for-the-badge)](./README.md) [![Português](https://img.shields.io/badge/🇧🇷_Idioma-Português_(PT--BR)_(Ativo)-2ea44f?style=for-the-badge)](#)

[![Validate](https://github.com/araujoajoao/DatadogK8sDeploy/actions/workflows/validate.yml/badge.svg)](https://github.com/araujoajoao/DatadogK8sDeploy/actions/workflows/validate.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Terraform](https://img.shields.io/badge/terraform-%235835CC.svg?style=flat&logo=terraform&logoColor=white)](https://www.terraform.io/)
[![Kubernetes](https://img.shields.io/badge/kubernetes-%23326ce5.svg?style=flat&logo=kubernetes&logoColor=white)](https://kubernetes.io/)

> 👶 **Feito para Iniciantes do Absoluto Zero (Sem experiência prévia com Kubernetes ou Datadog):**
> Aprenda **observabilidade na prática** — como monitorar, rastrear e diagnosticar microsserviços modernos — utilizando o **Datadog** em um **cluster local Kubernetes 100% gratuito** no seu próprio computador. Sem surpresas na fatura da nuvem (custo $0), sem comandos complicados e sem precisar escrever uma única linha de código de instrumentação!

---

## 🆕 Novo em Observabilidade? Comece por aqui!

**Observabilidade** significa entender exatamente o que o seu sistema está fazendo através da análise de **traces (rastros)**, **logs (registros)** e **métricas** — em vez de tentar adivinhar quando algo quebra.

Aplicações modernas são compostas por dezenas de pequenos serviços conversando entre si. Quando ocorre uma lentidão ou falha, você precisa de 3 tipos de sinais para descobrir o motivo em segundos:

- 📊 **Métricas** — números medidos ao longo do tempo (uso de CPU %, consumo de memória, taxa de requisições por segundo, taxa de erros).
- 📝 **Logs** — mensagens de texto registradas com data e hora (`ERROR: falha ao conectar com o banco de dados`).
- 🔗 **Traces (Rastreamento Distribuído)** — o histórico completo do caminho que uma requisição percorre ao passar por múltiplos serviços, mostrando exatamente quanto tempo cada etapa demorou e onde ocorreu a falha.

Este laboratório ensina você a coletar esses três sinais automaticamente em um cluster local, **mesmo que você nunca tenha tocado em Kubernetes ou Datadog antes**.

---

### O que você vai aprender

Ao concluir este laboratório, você saberá:

1. ✅ Como o Kubernetes executa aplicativos em containers e como namespaces organizam recursos
2. ✅ O que é **APM (Application Performance Monitoring)** e como ele detecta gargalos
3. ✅ O que é **rastreamento distribuído** — acompanhando uma requisição entre vários serviços com o **mesmo Trace ID**
4. ✅ Como **correlacionar logs com traces** — clicar em um erro de log e ir direto para o trace correspondente
5. ✅ Como monitorar infraestrutura (servidor web Apache e mensageria RabbitMQ)
6. ✅ Como o **Datadog SSI (Single Step Instrumentation)** injeta bibliotecas de tracing automaticamente, sem alterar o código-fonte
7. ✅ Como definir alertas e painéis visuais como código usando o **Terraform**

---

## 🎯 Por que fazer este laboratório?

A maioria dos tutoriais de observabilidade assume que você já domina Kubernetes, redes e arquitetura distribuída. **Este laboratório não assume nada disso.**

Aqui você vai:
- 🏗️ **Subir** 6 apps poliglotas (.NET, Java, Python, Node.js, PHP) num cluster local gratuito com o [kind](https://kind.sigs.k8s.io/) (ou Apple Container em Macs Apple silicon)
- 🔗 **Rastrear** uma requisição entre **.NET → Python → .NET** com o **mesmo Trace ID**
- 📝 **Ver logs com ID de trace automático** em cada linha gerada
- 📊 **Visualizar métricas de infraestrutura** — Apache, RabbitMQ, Redis e PostgreSQL (com Database Monitoring)
- ⚡ **Usar instrumentação com zero esforço manual** — o Datadog SSI injeta só a biblioteca da linguagem de cada pod
- 📦 **Fazer deploy como um time de verdade** — um chart Helm + um `values.yaml` para todas as apps, operado por `Makefile`
- 🔔 **Criar alertas como código** *(opcional)* com Terraform
- 🧩 **Módulo avançado** *(opcional)* — coletar dados do Zabbix com uma integração de comunidade do Datadog

* **Custo:** R$ 0,00 — roda 100% no seu próprio computador.
* **Tempo estimado:** ~25 a 30 minutos.
* **Pré-requisitos de conhecimento:** Nenhum. Cada comando é detalhado passo a passo.

---

## 📚 Conceitos Essenciais para Iniciantes

| Termo | O que significa em português claro | O que faremos no Lab |
|---|---|---|
| **APM** | Monitoramento de performance da aplicação — tempos de resposta, lentidão e erros | Ver os traces de cada chamada no Datadog |
| **Rastreamento Distribuído** | Acompanhar uma requisição enquanto ela pula de um serviço para outro | Ver uma requisição ir de csharp-app → python-app → dotnet-app com o **mesmo Trace ID** |
| **Single Step Instrumentation (SSI)** | O Datadog injeta as bibliotecas de tracing nos pods automaticamente — você não altera o código | Uma configuração no Helm habilita para todas as apps, uma biblioteca por linguagem |
| **Correlação Log-Trace** | Cada linha de log ganha o mesmo `trace_id` do APM | Pular de um log de erro direto para o ponto exato da lentidão |
| **Métricas** | Dados numéricos ao longo do tempo — consumo de memória, CPU, tamanho de fila | Monitorar RabbitMQ, Apache, Redis e PostgreSQL |
| **Infraestrutura como Código (IaC)** | Criar alertas e painéis através de arquivos de texto declarativos em vez de cliques manuais na interface | Criar monitores e dashboards no Datadog com `terraform apply` |

> 📖 **Quer se aprofundar nos termos?** Consulte o [GLOSSARY.md](./GLOSSARY.md).

---

## 🏗️ Arquitetura do Sistema

```text
┌──────────────────────────────────────────────────────────────┐
│  Seu computador — cluster Kubernetes local (kind)            │
│                                                              │
│  namespace apps (um único chart Helm: charts/lab-apps)       │
│    csharp-app ──> python-app ──> dotnet-app   mesmo Trace ID │
│    java-app ──> PostgreSQL + Redis                           │
│    nodejs-app (fluxo de cadastro)    php-app                 │
│                                                              │
│  namespaces db + default: PostgreSQL, Redis, Apache, RabbitMQ│
│  namespace datadog: Agent, Cluster Agent, Cluster Checks     │
└──────────────────────────────────────────────────────────────┘
```

Uma requisição para `csharp-app /chain/order/101` chama a `python-app`, que chama a `dotnet-app` — o Datadog rastreia o caminho inteiro. O gerador de tráfego (`make traffic`) exercita todas as apps por você.

---

## ⚙️ Configuração Pós-Clone: O que Você Precisa Alterar

> [!IMPORTANT]
> **Resumo: Você só precisa editar UM único arquivo: [`.env`](.env).**
> Você **não** precisa de conta no Docker Hub e **não** precisa alterar nenhum manifesto YAML. O `make up` faz o build das imagens das apps na sua máquina e carrega no cluster automaticamente.

### 📋 Matriz de Configuração

| Arquivo / Componente | Variável | Tipo | O que fazer? |
|---|---|---|---|
| **[`.env`](.env)** | `DATADOG_API_KEY` | 🔴 **Obrigatório** | Cole sua chave de API gerada no Datadog |
| **[`.env`](.env)** | `DATADOG_APP_KEY` | 🔴 **Obrigatório** | Cole sua chave de aplicação gerada no Datadog (usada pelo Terraform) |
| **[`.env`](.env)** | `DATADOG_SITE` | 🟡 **Regional** | Altere apenas se sua conta Datadog estiver fora dos EUA (ex: `datadoghq.eu`, `us3.datadoghq.com`, `us5.datadoghq.com`). Padrão: `datadoghq.com` |
| **[`.env`](.env)** | `NOTIFICATION_EMAIL` | ⚪ **Opcional** | E-mail para receber notificações de alerta (padrão: `notify@example.com`) |
| `charts/lab-apps/values.yaml` | Todas as apps (tag, portas, source de logs, linguagem do APM) | 🟢 **Não Alterar** (até querer experimentar) | Um único arquivo descreve todas as apps |
| `helm/datadog-values.yaml` | Agente Datadog, SSI e logs | 🟢 **Não Alterar** | Single Step Instrumentation pré-configurado |
| `app/*.yaml` | Infraestrutura | 🟢 **Não Alterar** | Imagens oficiais (`postgres`, `redis`, `httpd`, `rabbitmq`) |
| `terraform/*.tf` | Alertas como Código | 🟢 **Não Alterar** | Lê as chaves do `.env` |

---

### 🔑 Passo a Passo da Configuração

```bash
# 1. Copie o arquivo de exemplo
cp .env.example .env

# 2. Abra o arquivo no seu editor preferido
nano .env   # ou: code .env, vim .env
```

Preencha os valores:
```bash
# 🔴 OBRIGATÓRIO: Obtenha em Datadog -> Organization Settings -> API Keys / Application Keys
DATADOG_API_KEY="sua_chave_api_aqui"
DATADOG_APP_KEY="sua_chave_app_aqui"

# 🟡 REGIONAL: Verifique a URL do seu navegador ao logar no Datadog
# Se for app.datadoghq.com  -> datadoghq.com (padrão dos EUA)
# Se for app.datadoghq.eu   -> datadoghq.eu (Europa)
# Se for app.us3.datadoghq.com -> us3.datadoghq.com
DATADOG_SITE="datadoghq.com"

# ⚪ OPCIONAL: E-mail que receberá os alertas dos monitores
NOTIFICATION_EMAIL="seu-email@exemplo.com"
```

---

## 🚀 Início Rápido (4 Passos)

```bash
# Passo 1: Instale as ferramentas (veja Pré-requisitos abaixo) e inicie o Docker
# Passo 2: Clone e acesse o repositório
git clone https://github.com/araujoajoao/DatadogK8sDeploy.git
cd DatadogK8sDeploy

# Passo 3: Configure suas credenciais (apenas o arquivo .env precisa de edição!)
cp .env.example .env
# Abra o .env e preencha DATADOG_API_KEY e DATADOG_APP_KEY

# Passo 4: Crie o cluster e faça o deploy de tudo (Agente Datadog, bancos, 6 apps e tráfego)
make up
```

O `make up` valida sua chave, cria o cluster kind `datadog-k8s-lab`, instala o Agente Datadog com Helm, faz o build e o carregamento das imagens, sobe tudo e gera um pouco de tráfego. Outros comandos úteis:

```bash
make help                                 # todos os comandos disponíveis
make status                               # pods de todos os namespaces
make traffic                              # gera mais requisições em todas as apps
make logs APP=python-app                  # acompanha os logs de uma app
make release APP=csharp-app TAG=1.0.2     # build + deploy de uma nova versão de uma app
make up WITH_TERRAFORM=true               # também cria os monitores e o dashboard no Datadog
make down                                 # remove o cluster
```

🎯 **Esta foi a versão expressa. Para o guia detalhado com explicações, veja o [deploy-guide.md](./deploy-guide.md).**

---

## ✅ Ferramentas Necessárias (Pré-requisitos)

Você só precisa destas ferramentas instaladas. No macOS use `brew install`; no Linux/Windows (WSL2), siga a página de instalação de cada ferramenta:

| Ferramenta | Para que serve | Comando de Instalação (macOS) |
|---|---|---|
| **Docker** | Roda containers (o kind usa para criar o cluster) | [Docker Desktop](https://docs.docker.com/get-docker/) ou outro Docker engine |
| **kind** | Cria um cluster Kubernetes dentro do Docker | `brew install kind` |
| **kubectl** | Linha de comando para interagir com o Kubernetes | `brew install kubectl` |
| **helm** | Gerenciador de pacotes para o Kubernetes | `brew install helm` |
| **make, jq, curl** | Executam os comandos do lab | `brew install jq` (make e curl já vêm no macOS) |
| **terraform** *(opcional)* | Cria os alertas e dashboards no Datadog como código | `brew install terraform` |

Você também precisa de:
- Uma conta gratuita no [Datadog](https://app.datadoghq.com) (versão trial com 14 dias grátis)
- Sua [API Key e Application Key do Datadog](https://docs.datadoghq.com/account_management/api-app-keys/)

> 🍏 **Mac Apple silicon sem Docker?** O lab também roda no [Apple Container](https://github.com/apple/container) ≥ 1.7: `make up CLUSTER_RUNTIME=apple`. Com o padrão `CLUSTER_RUNTIME=auto`, o kind é usado quando o Docker está rodando; caso contrário, o Apple Container.

---

## 📂 Estrutura do Projeto

| Pasta | O que contém | O que faz no Lab |
|---|---|---|
| `Makefile` | Todos os comandos do lab (`make help`) | O "controle remoto" do laboratório |
| `charts/lab-apps/` | Um chart Helm para as 6 apps (`values.yaml` + templates) | Como times reais fazem deploy de vários serviços com um template |
| `helm/` | Values do Helm do Agente Datadog (SSI, logs, APM, cluster checks) | A configuração do "vigia" Datadog |
| `cluster/` | Configuração do kind + CronJob de tráfego | O formato do seu cluster local |
| `app/` | PostgreSQL, Redis, Apache, RabbitMQ (+ Zabbix opcional) | Serviços de suporte monitorados |
| `configmap/` | Configurações de logging e scripts de init do banco | Garante a injeção do trace ID nos logs |
| `src/` | Código-fonte + Dockerfiles (.NET, Java, Python, Node.js, PHP) | As aplicações que você vai rastrear e observar |
| `scripts/` | `deploy-up.sh`, `deploy-down.sh`, build e tráfego | O que o `make` executa por baixo |
| `terraform/` | Monitores e Dashboard em código *(opcional)* | Cria alertas e dashboard automaticamente |
| `agent-zabbix/` | Imagem custom do Agente com a integração Zabbix *(avançado)* | Como adicionar uma integração de comunidade |
| `service-catalog/` | Definições do Software Catalog do Datadog | Responsáveis e metadados de cada serviço |

---

## 🔥 O que conferir no Datadog após o Deploy

Acesse [app.datadoghq.com](https://app.datadoghq.com) (ou o domínio da sua região) e explore:

| Aba no Datadog | O que você vai ver | Filtro sugerido |
|---|---|---|
| **APM → Traces** | O fluxo completo da requisição: csharp-app → python-app → dotnet-app | `env:k8s-lab` |
| **APM → Service Catalog** | O mapa de dependência visual dos seus microsserviços | `env:k8s-lab` |
| **Infrastructure → Containers** | Todos os seus pods, consumo de CPU e memória em tempo real | `kube_cluster_name:datadog-k8s-lab` |
| **APM → Database Monitoring** | Queries e planos de execução do PostgreSQL | `env:k8s-lab` |
| **Logs → Explorer** | Cada linha de log contendo automaticamente o `trace_id` clicável | `env:k8s-lab` |
| **Dashboards** *(com Terraform)* | Painel "Application Error Dashboard" criado via Terraform | Busque por `Error Dashboard` |
| **Monitors** *(com Terraform)* | Alertas de memória alta e CrashLoopBackOff | Busque por `[k8s-lab]` |

---

## 🛠️ Perguntas Frequentes (FAQ)

**P: Sou novo em Kubernetes e Docker — vou conseguir acompanhar?**
> **Sim!** O laboratório foi desenvolvido especificamente para iniciantes. Cada comando do [deploy-guide.md](./deploy-guide.md) possui explicações didáticas em linguagem simples.

**P: Preciso criar conta no Docker Hub ou fazer build das imagens?**
> **Não.** O `make up` faz o build das imagens a partir de `src/` na sua máquina e carrega no cluster — nada é enviado para registry nenhum. A infraestrutura usa imagens oficiais (`postgres`, `redis`, `httpd`, `rabbitmq`).

**P: Quais arquivos eu preciso alterar depois de clonar o repositório?**
> **Apenas o `.env`!** Basta copiar `.env.example` para `.env` e inserir sua `DATADOG_API_KEY` e `DATADOG_APP_KEY`. Nada nos arquivos YAML ou Terraform precisa ser editado.

**P: E se a minha conta Datadog for da Europa (`datadoghq.eu`) ou de outra região?**
> Basta alterar `DATADOG_SITE=datadoghq.eu` no seu arquivo `.env`. O `make up` valida sua chave nesse site e repassa o valor ao Helm e ao Terraform.

**P: O que é um "trace" em palavras simples?**
> Quando um usuário clica em um botão, uma requisição é disparada. Se essa requisição passar por 3 aplicações diferentes antes de responder, o **trace** grava todo esse caminho como uma linha do tempo, mostrando quanto tempo cada serviço levou e se houve erros.

**P: Preciso escrever código para instrumentar minhas aplicações?**
> **Não.** O Datadog SSI (Single Step Instrumentation) injeta as bibliotecas de APM automaticamente — e só a da linguagem de cada pod (veja `apm_language` em `charts/lab-apps/values.yaml`).

**P: Como faço para remover tudo e limpar meu computador ao final?**
> Basta rodar `make down` (acrescente `WITH_TERRAFORM=true` se você criou os monitores e o dashboard).

---

## 🤝 Contribuições

Contribuições são muito bem-vindas! Consulte o guia de contribuição em [CONTRIBUTING.md](./CONTRIBUTING.md) para entender nossas boas práticas de branching e pull requests.

## 📄 Licença

Distribuído sob a licença [MIT](./LICENSE).
