# Variable names here deliberately match vars/variables.yaml exactly
# (DT_HOST_GROUP, not dt_host_group) rather than conventional Terraform
# lower_snake_case. vars/contexts.yaml's "dynatrace-terraform" context
# (generate-contexts, context_variables.generate.write_terraform_vars)
# produces vars/contexts/dynatrace_terraform.auto.tfvars.json with these
# same names, unchanged, exactly like every other context writer in that
# project (ansible_vars, shell_env, etc. don't rename keys either) --
# load it with `terraform plan -var-file=../vars/contexts/dynatrace_terraform.auto.tfvars.json`.
# Regenerate after editing vars/variables.yaml:
#   generate-contexts --vars-dir ../vars dynatrace-terraform -f

variable "DT_API_URL" {
  description = "Dynatrace classic API base URL, e.g. https://xxxxx.live.dynatrace.com/api"
  type        = string
}

variable "DT_AUTOMATION_TOKEN" {
  description = "Dynatrace API token (settings.read, settings.write scopes)"
  type        = string
  sensitive   = true
}

variable "DT_HOST_GROUP" {
  description = "Dynatrace host group name partitioning this project's hosts"
  type        = string
}

variable "DT_MANAGEMENT_ZONE" {
  description = "Dynatrace management zone display name"
  type        = string
}

variable "DT_ENVIRONMENT" {
  description = "Environment label stamped into tags/alerts (sn-environment, etc.)"
  type        = string
}

variable "DT_OWNED_BY" {
  description = "Owner tag value"
  type        = string
}

variable "DT_L2I_STANDALONE_OPENPIPELINE_DISPLAY_NAME" {
  description = "Display name for the standalone short Log4j2 OpenPipeline (log alerts)"
  type        = string
}

variable "DT_L2I_STANDALONE_OPENPIPELINE_CUSTOM_ID" {
  description = "Custom ID for the standalone short Log4j2 OpenPipeline (log alerts)"
  type        = string
}

variable "DT_L2I_K8S_OPENPIPELINE_DISPLAY_NAME" {
  description = "Display name for the K8s short Log4j2 OpenPipeline (log alerts)"
  type        = string
}

variable "DT_L2I_K8S_OPENPIPELINE_CUSTOM_ID" {
  description = "Custom ID for the K8s short Log4j2 OpenPipeline (log alerts)"
  type        = string
}

variable "DT_SN_ALERTING_PROFILE_NAME" {
  description = "Display name for the Spark Observability / ServiceNow alerting profile"
  type        = string
}

variable "DT_SN_CPU_METRIC_EVENT_SUMMARY" {
  description = "Summary for the host CPU metric event (anomaly-detection.metric-events)"
  type        = string
}

variable "DT_SN_SPARK_ERROR_LOG_EVENT_SUMMARY" {
  description = "Summary for the Spark ERROR/WARN log event (logmonitoring.log-events)"
  type        = string
}

variable "DT_ESHOP_OPENPIPELINE_DISPLAY_NAME" {
  description = "Display name of the eShop .NET log-alert OpenPipeline"
  type        = string
}

variable "DT_ESHOP_OPENPIPELINE_CUSTOM_ID" {
  description = "Custom ID of the eShop .NET log-alert OpenPipeline"
  type        = string
}

variable "DT_HOST_DISK_USAGE_EVENT_SUMMARY" {
  type        = string
  description = "Summary (object identity) of the host disk usage metric event"
}

variable "DT_HOST_DISK_USAGE_THRESHOLD" {
  type        = number
  description = "Disk used percentage above which the host disk usage metric event fires"
}

variable "DT_SERVICE_RT_DEGRADATION_MS" {
  type        = number
  description = "Milliseconds a service must exceed its response-time baseline by before alerting"
}

variable "DT_SERVICE_RT_DEGRADATION_PERCENT" {
  type        = number
  description = "Percentage a service must exceed its response-time baseline by before alerting"
}

variable "DT_SERVICE_RT_SLOWEST_MS" {
  type        = number
  description = "Milliseconds the slowest 10% of requests must exceed their baseline by"
}

variable "DT_SERVICE_RT_SLOWEST_PERCENT" {
  type        = number
  description = "Percentage the slowest 10% of requests must exceed their baseline by"
}

variable "DT_SERVICE_RT_MIN_REQUESTS_PER_MINUTE" {
  type        = number
  description = "Request rate below which response-time anomaly detection stays quiet"
}

variable "DT_SERVICE_RT_MINUTES_ABNORMAL" {
  type        = number
  description = "Consecutive abnormal minutes before a response-time problem opens"
}

variable "DT_K8S_RESTART_EVENT_SUMMARY" {
  type        = string
  description = "Summary (object identity) of the Kubernetes container restart metric event"
}

variable "DT_K8S_RESTART_THRESHOLD" {
  type        = number
  description = "Restarts per interval above which a workload counts as crash-looping"
}

variable "DT_ESHOP_QUEUE_BACKLOG_EVENT_SUMMARY" {
  description = "Summary (identity) of the eShop RabbitMQ queue backlog metric event"
  type        = string
}

variable "DT_ESHOP_QUEUE_NO_CONSUMER_EVENT_SUMMARY" {
  description = "Summary (identity) of the eShop RabbitMQ queue no-consumer metric event"
  type        = string
}

variable "DT_L2I_STANDALONE_CUSTOM_SOURCE_NAME" {
  description = "config-item-title for the Standalone short Log4j2 custom log source"
  type        = string
}

variable "DT_L2I_STANDALONE_SERVICE_INSTANCE" {
  description = "service_instance stamped by the Standalone custom log source (client driver, not /opt/spark)"
  type        = string
}

variable "DT_L2I_STANDALONE_LOG_PATH_PATTERN" {
  description = "Client driver log file path pattern (SPARK_LOG_DIR, node-local, not /opt/spark)"
  type        = string
}

variable "DT_L2I_STANDALONE_LOG_PATH_PATTERN_ROTATED" {
  description = "Rotated client driver log file path pattern"
  type        = string
}

variable "K8S_CLUSTERS" {
  description = <<-EOT
    Registry of every Kubernetes cluster known to the shared ServiceNow
    instance (same list Ansible's K8S_CLUSTERS drives). Entries vary in
    which optional fields they carry, so typed loosely; the Dynatrace-
    enabled cluster name is derived from this in locals.tf, mirroring
    the filter Ansible's resolve_k8s_cluster.yml task applies.
  EOT
  type        = list(any)
}

variable "DT_OPERATOR_TOKEN" {
  description = "Dynatrace API token for the Operator (Dynakube secret apiToken)"
  type        = string
  sensitive   = true
}

variable "DT_INGEST_TOKEN" {
  description = "Dynatrace API token for metric/log ingest (Dynakube secret dataIngestToken)"
  type        = string
  sensitive   = true
}

variable "kubeconfig_path" {
  description = "Path to the admin kubeconfig for the target cluster"
  type        = string
  default     = "~/.kube/config"
}

variable "ES_URL" {
  description = "Elasticsearch base URL, e.g. https://Lab3.lan:9200"
  type        = string
  sensitive   = true
}

variable "ES_USER" {
  description = "Elasticsearch/Kibana superuser name (elastic)"
  type        = string
}

variable "ES_PASSWORD" {
  description = "Elasticsearch/Kibana superuser password"
  type        = string
  sensitive   = true
}

variable "KB_HOST" {
  description = "Kibana hostname"
  type        = string
}

variable "KB_PORT" {
  description = "Kibana port"
  type        = number
}

variable "dt_spark_hostgroup_entity_id" {
  description = <<-EOT
    Dynatrace HOST_GROUP entity ID for DT_HOST_GROUP, e.g. HOST_GROUP-xxxxxxxx.
    Not in variables.yaml: it's not a static config value, Ansible
    resolves it dynamically via an entities query. A real implementation
    here should do the same via a Dynatrace entities data source instead
    of a fixed default. Current live value, queried directly, for this
    proof of concept.
  EOT
  type        = string
  default     = "HOST_GROUP-23B2C0C9E7BEAC79"
}
