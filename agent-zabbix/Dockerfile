# Datadog Agent + Zabbix community integration (DataDog/integrations-extras)
# Ref: https://docs.datadoghq.com/agent/guide/use-community-integrations/
#      https://docs.datadoghq.com/integrations/zabbix/
#
# Used only by the Cluster Checks Runners (clusterChecksRunner.image in Helm):
# Zabbix is a remote endpoint (JSON-RPC API), so the check runs as a cluster check.
ARG AGENT_VERSION=7.86.1
FROM registry.datadoghq.com/agent:${AGENT_VERSION}

ARG ZABBIX_CHECK_VERSION=1.2.0
RUN agent integration install -r -t datadog-zabbix==${ZABBIX_CHECK_VERSION}
