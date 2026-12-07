# Dynatrace Settings 2.0 objects, rendered from the same representation
# files Ansible uses (ansible/action_plugins/tf_template.py renders the
# identical files for Ansible; Terraform reads them natively here via
# templatefile()). Each file is already a complete {schemaId, scope, value}
# document -- jsondecode() it and hand schema/scope/value straight to
# dynatrace_generic_setting, matching exactly what the Ansible upsert tasks
# POST/PUT today.
#
# Deliberately not covered (see automation/terraform/README.md "Not yet
# covered" for the full writeup):
#   - l2i-openpipeline-routing-entries.json.j2 -- Ansible-only by design,
#     not a gap: builtin:openpipeline.logs.routing is a tenant-wide
#     singleton list shared with 5 unrelated integrations. Checked the
#     provider schema -- neither dynatrace_generic_setting nor the typed
#     dynatrace_openpipeline_v2_logs_routing can own a single list entry;
#     both would have to declare (and thus control) the entire list,
#     deleting every other owner's entries on apply. Ansible's
#     read-merge-write avoids that; Terraform has no equivalent resource.
#   - sgc-problem-notification-payload.json.j2 (a payload fragment that
#     gets wrapped into a builtin:problem.notifications object by the
#     caller, not a complete settings document itself)
#   - the two ServiceNow AMR files (different system, provider choice
#     pending)

locals {
  dt_integrations_dir = "${path.module}/../../specifications/dynatrace/integrations"
  dt_mz_dir           = "${path.module}/../../specifications/dynatrace/management-zones/spark-observability"

  management_zone = jsondecode(templatefile("${local.dt_mz_dir}/management-zone.json", {
    DT_MANAGEMENT_ZONE    = var.DT_MANAGEMENT_ZONE
    DT_HOST_GROUP         = var.DT_HOST_GROUP
    K8S_DYNATRACE_CLUSTER = local.k8s_dynatrace_cluster
  }))

  auto_tags = jsondecode(templatefile("${local.dt_mz_dir}/auto-tags.json.j2", {
    DT_HOST_GROUP         = var.DT_HOST_GROUP
    K8S_DYNATRACE_CLUSTER = local.k8s_dynatrace_cluster
    tags = [
      { key = "Project", value = "spark-observability" },
      { key = "Environment", value = var.DT_ENVIRONMENT },
      { key = "OwnedBy", value = var.DT_OWNED_BY },
    ]
  }))

  alerting_profile = jsondecode(templatefile("${local.dt_integrations_dir}/spark-alerting-profile.json.j2", {
    dt_sn_alerting_profile_name  = var.DT_SN_ALERTING_PROFILE_NAME
    dt_management_zone_object_id = dynatrace_generic_setting.management_zone.id
  }))

  host_disk_usage = jsondecode(templatefile("${local.dt_integrations_dir}/host-disk-usage-metric-event.json.j2", {
    dt_host_disk_usage_event_summary = var.DT_HOST_DISK_USAGE_EVENT_SUMMARY
    dt_host_disk_usage_threshold     = var.DT_HOST_DISK_USAGE_THRESHOLD
    dt_l2i_environment               = var.DT_ENVIRONMENT
  }))

  k8s_container_restarts = jsondecode(templatefile("${local.dt_integrations_dir}/k8s-container-restarts-metric-event.json.j2", {
    dt_k8s_restart_event_summary = var.DT_K8S_RESTART_EVENT_SUMMARY
    dt_k8s_restart_threshold     = var.DT_K8S_RESTART_THRESHOLD
    dt_l2i_environment           = var.DT_ENVIRONMENT
  }))

  cpu_metric_event = jsondecode(templatefile("${local.dt_integrations_dir}/spark-cpu-metric-event.json.j2", {
    DT_HOST_GROUP                  = var.DT_HOST_GROUP
    dt_l2i_environment             = var.DT_ENVIRONMENT
    dt_management_zone_resolved    = var.DT_MANAGEMENT_ZONE
    dt_sn_cpu_metric_event_summary = var.DT_SN_CPU_METRIC_EVENT_SUMMARY
  }))

  error_log_event = jsondecode(templatefile("${local.dt_integrations_dir}/spark-error-log-event.json.j2", {
    dt_sn_spark_error_log_event_summary = var.DT_SN_SPARK_ERROR_LOG_EVENT_SUMMARY
  }))

  custom_log_source = jsondecode(templatefile("${local.dt_integrations_dir}/standalone-short-log4j2-custom-source.json.j2", {
    dt_l2i_standalone_custom_source_name       = var.DT_L2I_STANDALONE_CUSTOM_SOURCE_NAME
    dt_l2i_standalone_log_path_pattern         = var.DT_L2I_STANDALONE_LOG_PATH_PATTERN
    dt_l2i_standalone_log_path_pattern_rotated = var.DT_L2I_STANDALONE_LOG_PATH_PATTERN_ROTATED
    dt_l2i_standalone_service_instance         = var.DT_L2I_STANDALONE_SERVICE_INSTANCE
  }))

  standalone_openpipeline = jsondecode(templatefile("${local.dt_integrations_dir}/standalone-short-log4j2-openpipeline.json.j2", {
    dt_l2i_standalone_openpipeline_display_name = var.DT_L2I_STANDALONE_OPENPIPELINE_DISPLAY_NAME
    dt_l2i_standalone_openpipeline_custom_id    = var.DT_L2I_STANDALONE_OPENPIPELINE_CUSTOM_ID
    dt_l2i_environment                          = var.DT_ENVIRONMENT
  }))

  k8s_openpipeline = jsondecode(templatefile("${local.dt_integrations_dir}/k8s-short-log4j2-openpipeline.json.j2", {
    dt_l2i_k8s_openpipeline_display_name = var.DT_L2I_K8S_OPENPIPELINE_DISPLAY_NAME
    dt_l2i_k8s_openpipeline_custom_id    = var.DT_L2I_K8S_OPENPIPELINE_CUSTOM_ID
    dt_l2i_environment                   = var.DT_ENVIRONMENT
  }))

  service_response_time = jsondecode(templatefile("${local.dt_integrations_dir}/spark-service-response-time-anomaly-detection.json.j2", {
    dt_spark_hostgroup_entity_id          = var.dt_spark_hostgroup_entity_id
    dt_service_rt_degradation_ms          = var.DT_SERVICE_RT_DEGRADATION_MS
    dt_service_rt_degradation_percent     = var.DT_SERVICE_RT_DEGRADATION_PERCENT
    dt_service_rt_slowest_ms              = var.DT_SERVICE_RT_SLOWEST_MS
    dt_service_rt_slowest_percent         = var.DT_SERVICE_RT_SLOWEST_PERCENT
    dt_service_rt_min_requests_per_minute = var.DT_SERVICE_RT_MIN_REQUESTS_PER_MINUTE
    dt_service_rt_minutes_abnormal        = var.DT_SERVICE_RT_MINUTES_ABNORMAL
  }))

  # eShop (namespace eshop). The routing entry that sends eShop container logs to this pipeline
  # lives in l2i-openpipeline-routing-entries.json.j2 and stays Ansible-only (tenant-wide
  # singleton list -- see the header of this file).
  eshop_openpipeline = jsondecode(templatefile("${local.dt_integrations_dir}/eshop-dotnet-log-alerts-openpipeline.json.j2", {
    dt_eshop_openpipeline_display_name = var.DT_ESHOP_OPENPIPELINE_DISPLAY_NAME
    dt_eshop_openpipeline_custom_id    = var.DT_ESHOP_OPENPIPELINE_CUSTOM_ID
    dt_l2i_environment                 = var.DT_ENVIRONMENT
  }))

  eshop_queue_backlog = jsondecode(templatefile("${local.dt_integrations_dir}/eshop-rabbitmq-queue-backlog-metric-event.json.j2", {
    dt_eshop_queue_backlog_event_summary = var.DT_ESHOP_QUEUE_BACKLOG_EVENT_SUMMARY
    dt_l2i_environment                   = var.DT_ENVIRONMENT
  }))

  eshop_queue_no_consumer = jsondecode(templatefile("${local.dt_integrations_dir}/eshop-rabbitmq-queue-no-consumer-metric-event.json.j2", {
    dt_eshop_queue_no_consumer_event_summary = var.DT_ESHOP_QUEUE_NO_CONSUMER_EVENT_SUMMARY
    dt_l2i_environment                       = var.DT_ENVIRONMENT
  }))
}

resource "dynatrace_generic_setting" "management_zone" {
  schema = local.management_zone.schemaId
  scope  = local.management_zone.scope
  value  = jsonencode(local.management_zone.value)
}

resource "dynatrace_generic_setting" "auto_tags" {
  for_each = { for t in local.auto_tags : t.value.name => t }

  schema = each.value.schemaId
  scope  = each.value.scope
  value  = jsonencode(each.value.value)
}

resource "dynatrace_generic_setting" "alerting_profile" {
  schema = local.alerting_profile.schemaId
  scope  = local.alerting_profile.scope
  value  = jsonencode(local.alerting_profile.value)
}

resource "dynatrace_generic_setting" "cpu_metric_event" {
  schema = local.cpu_metric_event.schemaId
  scope  = local.cpu_metric_event.scope
  value  = jsonencode(local.cpu_metric_event.value)
}

resource "dynatrace_generic_setting" "error_log_event" {
  schema = local.error_log_event.schemaId
  scope  = local.error_log_event.scope
  value  = jsonencode(local.error_log_event.value)
}

resource "dynatrace_generic_setting" "custom_log_source" {
  schema = local.custom_log_source.schemaId
  scope  = local.custom_log_source.scope
  value  = jsonencode(local.custom_log_source.value)
}

resource "dynatrace_generic_setting" "standalone_openpipeline" {
  schema = local.standalone_openpipeline.schemaId
  scope  = local.standalone_openpipeline.scope
  value  = jsonencode(local.standalone_openpipeline.value)
}

resource "dynatrace_generic_setting" "k8s_openpipeline" {
  schema = local.k8s_openpipeline.schemaId
  scope  = local.k8s_openpipeline.scope
  value  = jsonencode(local.k8s_openpipeline.value)
}

resource "dynatrace_generic_setting" "service_response_time" {
  schema = local.service_response_time.schemaId
  scope  = local.service_response_time.scope
  value  = jsonencode(local.service_response_time.value)
}

resource "dynatrace_generic_setting" "eshop_openpipeline" {
  schema = local.eshop_openpipeline.schemaId
  scope  = local.eshop_openpipeline.scope
  value  = jsonencode(local.eshop_openpipeline.value)
}

resource "dynatrace_generic_setting" "host_disk_usage" {
  schema = local.host_disk_usage.schemaId
  scope  = local.host_disk_usage.scope
  value  = jsonencode(local.host_disk_usage.value)
}

resource "dynatrace_generic_setting" "k8s_container_restarts" {
  schema = local.k8s_container_restarts.schemaId
  scope  = local.k8s_container_restarts.scope
  value  = jsonencode(local.k8s_container_restarts.value)
}

resource "dynatrace_generic_setting" "eshop_queue_backlog" {
  schema = local.eshop_queue_backlog.schemaId
  scope  = local.eshop_queue_backlog.scope
  value  = jsonencode(local.eshop_queue_backlog.value)
}

resource "dynatrace_generic_setting" "eshop_queue_no_consumer" {
  schema = local.eshop_queue_no_consumer.schemaId
  scope  = local.eshop_queue_no_consumer.scope
  value  = jsonencode(local.eshop_queue_no_consumer.value)
}
