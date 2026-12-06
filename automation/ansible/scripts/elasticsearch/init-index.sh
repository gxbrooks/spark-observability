#!/usr/bin/bash

# Combined Elasticsearch and Kibana initialization script
# This script initializes Elasticsearch indices, ILM policies, templates, and Kibana data views
# Based on "Getting started with the Elastic Stack and Docker Compose: Part 1"
# See https://www.elastic.co/blog/getting-started-with-the-elastic-stack-and-docker-compose

# exit the script immediately if any command fails
set -e

echo "=== INIT-INDEX DIAGNOSTICS ==="
echo "Hostname: $(hostname)"
echo "Date: $(date)"
echo "User: $(whoami)"
echo "Working Directory: $(pwd)"
echo "Environment Variables:"
echo "  ES_DIR: ${ES_DIR}"
echo "  ES_CONFIG_DIR: ${ES_CONFIG_DIR}"
echo "  ES_OUTPUTS_DIR: ${ES_OUTPUTS_DIR}"
echo "  ES_BIN_DIR: ${ES_BIN_DIR}"
echo "  ES_HOST: ${ES_HOST}"
echo "  ES_PORT: ${ES_PORT}"
echo "  ES_USER: ${ES_USER}"
echo "  ES_PASSWORD: ${ES_PASSWORD}"
echo "  CA_CERT: ${CA_CERT}"
echo "  KB_HOST: ${KB_HOST}"
echo "  KB_PORT: ${KB_PORT}"
echo "  KB_PASSWORD: ${KB_PASSWORD}"
echo "================================="

# Export ES_* variables for developer use (can be copy/pasted into shell)
# Standardized naming: ES_* for Elasticsearch (ES already stands for Elasticsearch)
# All variables must be provided via .env from vars/variables.yaml (fail-fast, no defaults)
export ES_DIR="${ES_DIR}"
export ES_CONFIG_DIR="${ES_CONFIG_DIR}"
export ES_OUTPUTS_DIR="${ES_OUTPUTS_DIR}"
export ES_BIN_DIR="${ES_BIN_DIR}"
export CA_CERT="${CA_CERT}"
export ES_HOST="${ES_HOST}"
export ES_PORT="${ES_PORT}"
export ES_USER="${ES_USER}"
export ES_PASSWORD="${ES_PASSWORD}"
export KB_HOST="${KB_HOST}"
export KB_PORT="${KB_PORT}"
export KB_PASSWORD="${KB_PASSWORD}"

echo ""
echo "=== PATH CONFIGURATION ==="
echo "ES_DIR: ${ES_DIR}"
echo "ES_CONFIG_DIR: ${ES_CONFIG_DIR}"
echo "ES_OUTPUTS_DIR: ${ES_OUTPUTS_DIR}"
echo "ES_BIN_DIR: ${ES_BIN_DIR}"
echo "================================="
echo ""
echo "=== ES_* ENVIRONMENT VARIABLES (for developer use) ==="
echo "Copy/paste these into your shell to use esapi/kapi commands:"
echo "export ES_DIR=\"${ES_DIR}\""
echo "export ES_CONFIG_DIR=\"${ES_CONFIG_DIR}\""
echo "export ES_OUTPUTS_DIR=\"${ES_OUTPUTS_DIR}\""
echo "export ES_BIN_DIR=\"${ES_BIN_DIR}\""
echo "export CA_CERT=\"${CA_CERT}\""
echo "export ES_HOST=\"${ES_HOST}\""
echo "export ES_PORT=\"${ES_PORT}\""
echo "export ES_USER=\"${ES_USER}\""
echo "export ES_PASSWORD=\"${ES_PASSWORD}\""
echo "export KB_HOST=\"${KB_HOST}\""
echo "export KB_PORT=\"${KB_PORT}\""
echo "export KB_PASSWORD=\"${KB_PASSWORD}\""
echo "export PATH=\"\${PATH}:${ES_BIN_DIR}\""
echo "================================="

# Add bin directory to PATH for esapi/kapi scripts
PATH="${PATH}:${ES_BIN_DIR}"

# Change to elasticsearch directory so relative paths work
cd "${ES_DIR}"

# Verify required environment variables (fail-fast: all must be provided via .env from vars/variables.yaml)
REQUIRED_VARS=(
  "ES_DIR"
  "ES_CONFIG_DIR"
  "ES_OUTPUTS_DIR"
  "ES_BIN_DIR"
  "CA_CERT"
  "ES_HOST"
  "ES_PORT"
  "ES_USER"
  "ES_PASSWORD"
  "KB_HOST"
  "KB_PORT"
  "KB_PASSWORD"
)

MISSING_VARS=()
for var in "${REQUIRED_VARS[@]}"; do
  if [[ -z "${!var}" ]]; then
    MISSING_VARS+=("$var")
  fi
done

if [[ ${#MISSING_VARS[@]} -gt 0 ]]; then
  echo "❌ Fatal error: Required environment variables not set (must be provided via .env from vars/variables.yaml):"
  printf "   %s\n" "${MISSING_VARS[@]}"
  echo ""
  echo "This is a fail-fast check. All variables must be explicitly defined in vars/variables.yaml"
  echo "and passed through the .env file. No default values are allowed."
  exit 1
fi

# Verify CA_CERT file exists
if [[ ! -f "$CA_CERT" ]]; then
  echo "❌ Fatal error: CA_CERT='$CA_CERT' is not a file or does not exist"
  exit 1
fi

# ============================================================================
# STEP 1: Wait for Elasticsearch availability
# ============================================================================
echo ""
echo "=== STEP 1: WAITING FOR ELASTICSEARCH AVAILABILITY ==="
MAX_RETRIES=20
RETRY_COUNT=0
while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
  echo "Elasticsearch health check attempt $((RETRY_COUNT + 1))/$MAX_RETRIES"
  if esapi --noauth GET / > /dev/null 2>&1; then
    echo "✅ Elasticsearch is available and responding"
    break
  else
    echo "⏳ Elasticsearch not ready yet, waiting 5 seconds..."
    sleep 5
    RETRY_COUNT=$((RETRY_COUNT + 1))
  fi
done

if [ $RETRY_COUNT -eq $MAX_RETRIES ]; then
  echo "❌ Elasticsearch health check failed after $MAX_RETRIES attempts"
  exit 1
fi

# ============================================================================
# STEP 2: Wait for Kibana availability
# ============================================================================
echo ""
echo "=== STEP 2: WAITING FOR KIBANA AVAILABILITY ==="
MAX_RETRIES=60
KIBANA_RETRY_DELAY=5
RETRY_COUNT=0
while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
  echo "Kibana health check attempt $((RETRY_COUNT + 1))/$MAX_RETRIES"
  if kapi --noauth GET /api/status > /dev/null 2>&1; then
    echo "✅ Kibana is available and responding"
    break
  else
    echo "⏳ Kibana not ready yet, waiting ${KIBANA_RETRY_DELAY} seconds..."
    sleep ${KIBANA_RETRY_DELAY}
    RETRY_COUNT=$((RETRY_COUNT + 1))
  fi
done

if [ $RETRY_COUNT -eq $MAX_RETRIES ]; then
  echo "❌ Kibana health check failed after $MAX_RETRIES attempts"
  exit 1
fi

# ============================================================================
# STEP 3: Create outputs directory
# ============================================================================
echo ""
echo "=== STEP 3: PREPARING OUTPUT DIRECTORIES ==="
# Outputs directory should be created by ansible playbook with correct ownership
# Create it here as fallback if running manually
mkdir -p "${ES_OUTPUTS_DIR}" 2>/dev/null || true
echo "✅ Output directories ready"

# ============================================================================
# STEP 4: Elasticsearch license (lab: Trial for Watcher)
# ============================================================================
echo ""
echo "=== STEP 4: ELASTICSEARCH LICENSE (WATCHER / LAB) ==="
# Policy (self-managed): https://www.elastic.co/docs/deploy-manage/license
# - Basic: free; security works; Watcher *actions* do not execute on Basic.
# - Trial: ~30 days, stack features including Watcher (one start_trial per cluster UUID).
# - Paid: Platinum / Enterprise (Gold tier was retired for new sales; use current docs).
#
# compose sets xpack.license.self_generated.type from LICENSE (see vars/variables.yaml).
# LICENSE env below is passed into this container so we can compare intent vs reality.
echo "Compose LICENSE (intent): ${LICENSE:-not set}"
echo "Lab: Do NOT call POST /_license/start_basic if you need Watcher/Grafana watcher-fed panels."
echo "     Basic cannot run Watcher actions; restoring Trial requires start_trial (if eligible) or new cluster data."

LICENSE_STATUS=$(mktemp)
if esapi GET /_license > "$LICENSE_STATUS" 2>&1; then
  LICENSE_TYPE=$(python3 -c "import sys, json; d=json.load(sys.stdin); print(d.get('license', {}).get('type', 'unknown'))" < "$LICENSE_STATUS" 2>/dev/null || echo "unknown")
  LICENSE_STATUS_VALUE=$(python3 -c "import sys, json; d=json.load(sys.stdin); print(d.get('license', {}).get('status', 'unknown'))" < "$LICENSE_STATUS" 2>/dev/null || echo "unknown")
  LICENSE_EXPIRY=$(python3 -c "import sys, json; d=json.load(sys.stdin); print(d.get('license', {}).get('expiry_date', 'N/A'))" < "$LICENSE_STATUS" 2>/dev/null || echo "N/A")
  echo "Cluster license type: $LICENSE_TYPE (status: $LICENSE_STATUS_VALUE, expiry: $LICENSE_EXPIRY)"

  TRIAL_STATUS_FILE=$(mktemp)
  if esapi GET /_license/trial_status > "$TRIAL_STATUS_FILE" 2>&1; then
    echo "Trial API status (/_license/trial_status):"
    head -c 800 "$TRIAL_STATUS_FILE" || true
    echo ""
  fi
  rm -f "$TRIAL_STATUS_FILE"

  if echo "$LICENSE_TYPE" | grep -qiE "(trial|platinum|enterprise|gold)"; then
    if [ "$LICENSE_STATUS_VALUE" = "expired" ]; then
      echo "❌ License EXPIRED ($LICENSE_TYPE on $LICENSE_EXPIRY). Watcher actions will not run."
      echo "   Lab reset (destroys ES/Kibana data, new cluster id → new trial eligibility):"
      echo "   ansible-playbook -i ansible/inventory.yml ansible/playbooks/observability/stop.yml -e delete_volumes=true"
      echo "   ansible-playbook -i ansible/inventory.yml ansible/playbooks/observability/start.yml"
      echo "   Or install a current paid license JSON via PUT /_license."
    else
      echo "✅ License supports Watcher: $LICENSE_TYPE ($LICENSE_STATUS_VALUE)"
    fi
  else
    echo "Current license is Basic — Watcher watches may be stored but actions (e.g. index to application-events-metrics-ds) will not execute."
    echo "Attempting POST /_license/start_trial?acknowledge=true ..."
    TRIAL_RESULT=$(esapi POST /_license/start_trial?acknowledge=true 2>&1) || true
    if echo "$TRIAL_RESULT" | grep -q '"trial_was_started".*true'; then
      echo "✅ Trial started — Watcher enabled for this trial period."
    else
      echo "⚠️  Could not start trial (often: trial already used on this cluster persistence)."
      echo "    Response snippet:"
      echo "$TRIAL_RESULT" | head -8
      echo "    Lab: wipe Elasticsearch data volume(s) and redeploy, or apply a paid license."
    fi
  fi
else
  echo "⚠️  Could not GET /_license"
fi
rm -f "$LICENSE_STATUS"

# ============================================================================
# STEP 5: Initialize Batch Events (Index, ILM, Watchers, Data Views)
# ============================================================================
echo ""
echo "=== STEP 5: INITIALIZING BATCH EVENTS ==="

echo "Creating batch-events ILM policy..."
esapi PUT /_ilm/policy/batch-events ${ES_CONFIG_DIR}/batch-events/batch-events.ilm.json \
  > ${ES_OUTPUTS_DIR}/batch-events.ilm.out.json

echo "Creating batch-events index template..."
esapi PUT /_index_template/batch-events ${ES_CONFIG_DIR}/batch-events/batch-events.template.json \
  > ${ES_OUTPUTS_DIR}/batch-events.template.out.json

echo "Creating batch-events-000001 index if it doesn't exist..."
if ! esapi GET /batch-events-000001 >& /dev/null; then
  esapi PUT /batch-events-000001 ${ES_CONFIG_DIR}/batch-events/batch-events.index.json \
    > ${ES_OUTPUTS_DIR}/batch-events.index.out.json
else
  echo "  (index already exists, skipping)"
fi

echo "Creating batch-match-join watcher..."
esapi PUT /_watcher/watch/batch-match-join ${ES_CONFIG_DIR}/batch-events/match-join.watcher.json \
  > /dev/null 2>&1

echo "Creating batch-events data view..."
kapi POST /api/data_views/data_view \
  ${ES_CONFIG_DIR}/batch-events/batch-events.dataview.json \
  > ${ES_OUTPUTS_DIR}/batch-events.dataview.out.json

echo "Creating batch-events searches..."
kapi POST /api/saved_objects/search/batch-events-events?overwrite=true \
  ${ES_CONFIG_DIR}/batch-events/batch-events-events.search.json > /dev/null 2>&1
kapi POST /api/saved_objects/search/active-batches?overwrite=true \
  ${ES_CONFIG_DIR}/batch-events/active-batches.search.json > /dev/null 2>&1

echo "✅ Batch events initialized"

# ============================================================================
# STEP 6: Initialize Watcher Data View
# ============================================================================
echo ""
echo "=== STEP 6: INITIALIZING WATCHER DATA VIEW ==="

echo "Creating watcher data view..."
kapi POST /api/data_views/data_view ${ES_CONFIG_DIR}/batch-events/watcher-dataview.dataview.json \
  > ${ES_OUTPUTS_DIR}/watcher.dataview.out.json

echo "Creating watcher searches..."
kapi POST /api/saved_objects/search/match-mustache-watcher-runs?overwrite=true \
  ${ES_CONFIG_DIR}/batch-events/match-mustache-watcher-runs.search.json > /dev/null 2>&1
kapi POST /api/saved_objects/search/match-join-watcher-runs?overwrite=true \
  ${ES_CONFIG_DIR}/batch-events/match-join-watcher-runs.search.json > /dev/null 2>&1

echo "✅ Watcher data view initialized"

# ============================================================================
# STEP 7: Initialize System Metrics (ILM with Downsampling)
# ============================================================================
echo ""
echo "=== STEP 7: INITIALIZING SYSTEM METRICS ==="

echo "Creating system-metrics-downsampled ILM policy..."
esapi PUT /_ilm/policy/system-metrics-downsampled ${ES_CONFIG_DIR}/system-metrics/system-metrics-downsampled.ilm.json \
  > ${ES_OUTPUTS_DIR}/system-metrics-downsampled.ilm.out.json

echo "Attaching policy to existing system metrics data streams..."
for ds in metrics-system.cpu-default metrics-system.memory-default metrics-system.network-default metrics-system.diskio-default metrics-system.load-default metrics-system.filesystem-default; do
  if esapi --allow-errors GET "/_data_stream/${ds}" > /dev/null 2>&1; then
    echo "  Attaching to ${ds}..."
    esapi PUT "/${ds}/_settings" -d '{"index.lifecycle.name":"system-metrics-downsampled"}' > /dev/null \
      || echo "  ⚠️  Failed to attach system-metrics-downsampled to ${ds}"
  fi
done

echo "✅ System metrics initialized"

# ============================================================================
# STEP 7.8: Initialize GPU Metrics (Data Stream)
# ============================================================================
echo ""
echo "=== STEP 7.8: INITIALIZING GPU METRICS ==="

echo "Creating gpu-metrics ILM policy..."
esapi PUT /_ilm/policy/gpu-metrics ${ES_CONFIG_DIR}/gpu-metrics/gpu-metrics.ilm.json \
  > ${ES_OUTPUTS_DIR}/gpu-metrics.ilm.out.json

echo "Creating gpu-metrics index template..."
esapi PUT /_index_template/metrics-gpu-default ${ES_CONFIG_DIR}/gpu-metrics/metrics-gpu-default.template.json \
  > ${ES_OUTPUTS_DIR}/gpu-metrics.template.out.json

echo "Creating metrics-gpu-default data stream if it doesn't exist..."
if ! esapi GET /_data_stream/metrics-gpu-default >& /dev/null; then
  esapi PUT /_data_stream/metrics-gpu-default \
    > ${ES_OUTPUTS_DIR}/gpu-metrics.datastream.out.json 2>&1
else
  echo "  (data stream already exists, skipping)"
fi

echo "Creating gpu-metrics data view..."
kapi POST /api/data_views/data_view \
  ${ES_CONFIG_DIR}/gpu-metrics/gpu-metrics.dataview.json \
  > ${ES_OUTPUTS_DIR}/gpu-metrics.dataview.out.json

echo "Creating gpu-metrics saved search..."
kapi POST /api/saved_objects/search/gpu-metrics-default?overwrite=true \
  ${ES_CONFIG_DIR}/gpu-metrics/gpu-metrics-default.search.json > /dev/null 2>&1

echo "✅ GPU metrics initialized"

# ============================================================================
# STEP 7.85: Initialize Spark OTLP Metrics (Data Stream)
# ============================================================================
echo ""
echo "=== STEP 7.85: INITIALIZING SPARK OTLP METRICS ==="

echo "Creating spark-metrics ILM policy..."
esapi PUT /_ilm/policy/spark-metrics ${ES_CONFIG_DIR}/spark-metrics/spark-metrics.ilm.json \
  > ${ES_OUTPUTS_DIR}/spark-metrics.ilm.out.json

echo "Creating spark-metrics index template..."
esapi PUT /_index_template/metrics-spark-default ${ES_CONFIG_DIR}/spark-metrics/metrics-spark-default.template.json \
  > ${ES_OUTPUTS_DIR}/spark-metrics.template.out.json

echo "Creating spark-metrics ingest pipeline..."
esapi PUT /_ingest/pipeline/spark-metrics-defaults ${ES_CONFIG_DIR}/spark-metrics/spark-metrics-defaults.pipeline.json \
  > ${ES_OUTPUTS_DIR}/spark-metrics.pipeline.out.json

echo "Creating metrics-spark-default data stream if it doesn't exist..."
if ! esapi GET /_data_stream/metrics-spark-default >& /dev/null; then
  esapi PUT /_data_stream/metrics-spark-default \
    > ${ES_OUTPUTS_DIR}/spark-metrics.datastream.out.json 2>&1
else
  echo "  (data stream already exists, skipping)"
fi

echo "Creating spark-metrics data view..."
kapi POST /api/data_views/data_view \
  ${ES_CONFIG_DIR}/spark-metrics/spark-metrics.dataview.json \
  > ${ES_OUTPUTS_DIR}/spark-metrics.dataview.out.json

echo "Creating spark-metrics saved search..."
kapi POST /api/saved_objects/search/spark-metrics-default?overwrite=true \
  ${ES_CONFIG_DIR}/spark-metrics/spark-metrics-default.search.json > /dev/null 2>&1

echo "✅ Spark OTLP metrics initialized"

# ============================================================================
# STEP 7.9: Initialize Elastic Agent Logs (ILM Policy)
# ============================================================================
echo ""
echo "=== STEP 7.9: INITIALIZING ELASTIC AGENT LOGS ILM POLICY ==="

echo "Creating elastic-agent-logs ILM policy (14 days OR 1GB retention)..."
esapi PUT /_ilm/policy/elastic-agent-logs ${ES_CONFIG_DIR}/elastic-agent-logs/elastic-agent-logs.ilm.json \
  > ${ES_OUTPUTS_DIR}/elastic-agent-logs.ilm.out.json

echo "Attaching policy to existing elastic agent log data streams..."
for ds in logs-elastic_agent-default logs-elastic_agent.filebeat-default logs-elastic_agent.metricbeat-default; do
  if esapi --allow-errors GET "/_data_stream/${ds}" > /dev/null 2>&1; then
    echo "  Attaching to ${ds}..."
    esapi PUT "/${ds}/_settings" -d '{"index.lifecycle.name":"elastic-agent-logs"}' > /dev/null \
      || echo "  ⚠️  Failed to attach elastic-agent-logs to ${ds}"
  fi
done

echo "✅ Elastic Agent logs ILM policy initialized"

# ============================================================================
# STEP 7.95: Initialize Elastic Agent Metrics (ILM Policy)
# ============================================================================
echo ""
echo "=== STEP 7.95: INITIALIZING ELASTIC AGENT METRICS ILM POLICY ==="

echo "Creating elastic-agent-metrics ILM policy (14 days OR 1GB retention)..."
esapi PUT /_ilm/policy/elastic-agent-metrics ${ES_CONFIG_DIR}/elastic-agent-metrics/elastic-agent-metrics.ilm.json \
  > ${ES_OUTPUTS_DIR}/elastic-agent-metrics.ilm.out.json

echo "Attaching policy to existing elastic agent metrics data streams..."
for ds in metrics-elastic_agent.elastic_agent-default metrics-elastic_agent.filebeat-default metrics-elastic_agent.filebeat_input-default metrics-elastic_agent.metricbeat-default; do
  if esapi --allow-errors GET "/_data_stream/${ds}" > /dev/null 2>&1; then
    echo "  Attaching to ${ds}..."
    esapi PUT "/${ds}/_settings" -d '{"index.lifecycle.name":"elastic-agent-metrics"}' > /dev/null \
      || echo "  ⚠️  Failed to attach elastic-agent-metrics to ${ds}"
  fi
done

echo "✅ Elastic Agent metrics ILM policy initialized"

# ============================================================================
# STEP 7.10: Initialize Kubernetes Metrics (ILM with Downsampling)
# ============================================================================
echo ""
echo "=== STEP 7.10: INITIALIZING KUBERNETES METRICS ==="

echo "Creating kubernetes-metrics-downsampled ILM policy..."
esapi PUT /_ilm/policy/kubernetes-metrics-downsampled ${ES_CONFIG_DIR}/kubernetes-metrics/kubernetes-metrics-downsampled.ilm.json \
  > ${ES_OUTPUTS_DIR}/kubernetes-metrics-downsampled.ilm.out.json

echo "Creating kubernetes-metrics index template..."
esapi PUT /_index_template/kubernetes-metrics ${ES_CONFIG_DIR}/kubernetes-metrics/kubernetes-metrics.template.json \
  > ${ES_OUTPUTS_DIR}/kubernetes-metrics.template.out.json 2>&1

# After OTel exporter mapping changes (e.g. ECS → OTel for metrics), old backing indices may
# keep incompatible mappings. Set RECREATE_K8S_METRICS_STREAM=true to drop the stream; the
# next Prometheus remote_write bulk will recreate it from the template above.
if [[ "${RECREATE_K8S_METRICS_STREAM:-}" == "true" ]]; then
  echo "RECREATE_K8S_METRICS_STREAM=true: deleting data stream metrics-kubernetes-default..."
  esapi DELETE /_data_stream/metrics-kubernetes-default \
    > ${ES_OUTPUTS_DIR}/kubernetes-metrics.datastream-delete.out.json 2>&1 || true
fi

echo "Creating kubernetes-metrics data view (delete first to ensure clean fieldAttrs)..."
kapi DELETE /api/data_views/data_view/kubernetes-metrics > /dev/null 2>&1 || true
if ! kapi POST /api/data_views/data_view \
  ${ES_CONFIG_DIR}/kubernetes-metrics/kubernetes-metrics.dataview.json \
  > ${ES_OUTPUTS_DIR}/kubernetes-metrics.dataview.out.json 2>&1; then
  echo "  ⚠️  Data view create failed; see ${ES_OUTPUTS_DIR}/kubernetes-metrics.dataview.out.json"
  cat "${ES_OUTPUTS_DIR}/kubernetes-metrics.dataview.out.json" 2>/dev/null | head -20
fi

echo "Creating kubernetes-metrics saved search (title: Kubernetes Metrics, id: kubernetes-metrics-default)..."
if ! kapi POST /api/saved_objects/search/kubernetes-metrics-default?overwrite=true \
  ${ES_CONFIG_DIR}/kubernetes-metrics/kubernetes-metrics-default.search.json \
  > ${ES_OUTPUTS_DIR}/kubernetes-metrics.search.out.json 2>&1; then
  echo "  ⚠️  Saved search create failed; see ${ES_OUTPUTS_DIR}/kubernetes-metrics.search.out.json"
  cat "${ES_OUTPUTS_DIR}/kubernetes-metrics.search.out.json" 2>/dev/null | head -30
else
  echo "  Saved search 'Kubernetes Metrics' created. In Discover use Open → look for 'Kubernetes Metrics'."
fi

echo "Applying settings to existing kubernetes metrics data stream backing indices (when present)..."
if esapi --allow-errors GET "/_data_stream/metrics-kubernetes-default" > /dev/null 2>&1; then
  esapi PUT "/metrics-kubernetes-default/_settings" \
    -d '{"index.lifecycle.name":"kubernetes-metrics-downsampled","index.mapping.total_fields.limit":10000}' \
    > /dev/null 2>&1 || true
fi

echo "✅ Kubernetes metrics initialized"

# ============================================================================
# STEP 8: Initialize Docker Metrics (ILM with Downsampling)
# ============================================================================
echo ""
echo "=== STEP 8: INITIALIZING DOCKER METRICS ==="

echo "Creating docker-metrics-downsampled ILM policy..."
esapi PUT /_ilm/policy/docker-metrics-downsampled ${ES_CONFIG_DIR}/docker-metrics/docker-metrics-downsampled.ilm.json \
  > ${ES_OUTPUTS_DIR}/docker-metrics-downsampled.ilm.out.json

echo "Attaching policy to existing docker metrics data streams..."
for ds in metrics-docker.cpu-default metrics-docker.memory-default metrics-docker.network-default; do
  if esapi --allow-errors GET "/_data_stream/${ds}" > /dev/null 2>&1; then
    echo "  Attaching to ${ds}..."
    esapi PUT "/${ds}/_settings" -d '{"index.lifecycle.name":"docker-metrics-downsampled"}' > /dev/null \
      || echo "  ⚠️  Failed to attach docker-metrics-downsampled to ${ds}"
  fi
done

echo "✅ Docker metrics initialized"

# ============================================================================
# STEP 9: Initialize Spark Logs (ILM, Templates, Data Views)
# ============================================================================
echo ""
echo "=== STEP 9: INITIALIZING SPARK LOGS ==="

echo "Creating spark-logs ILM policy..."
esapi PUT /_ilm/policy/spark-logs ${ES_CONFIG_DIR}/spark-logs/spark-logs.ilm.json \
  > /dev/null 2>&1

echo "Creating logs-spark-default index template..."
esapi PUT /_index_template/logs-spark-default \
  ${ES_CONFIG_DIR}/spark-logs/logs-spark-default.template.json \
  > /dev/null 2>&1

echo "Creating spark-logs data view..."
kapi POST /api/data_views/data_view \
  ${ES_CONFIG_DIR}/spark-logs/spark-logs.dataview.json \
  > ${ES_OUTPUTS_DIR}/spark-logs.dataview.out.json

echo "Creating spark-logs default search..."
kapi POST /api/saved_objects/search/spark-logs-default?overwrite=true \
  ${ES_CONFIG_DIR}/spark-logs/spark-logs-default.search.json > /dev/null 2>&1

echo "✅ Spark logs initialized"

# ============================================================================
# STEP 10: Initialize Batch Traces (ILM, Templates, Data Views)
# ============================================================================
echo ""
echo "=== STEP 10: INITIALIZING BATCH TRACES ==="

echo "Creating batch-traces ILM policy..."
esapi PUT /_ilm/policy/batch-traces ${ES_CONFIG_DIR}/batch-traces/batch-traces.ilm.json \
  > /dev/null 2>&1

echo "Creating batch-traces index template..."
esapi PUT /_index_template/batch-traces ${ES_CONFIG_DIR}/batch-traces/batch-traces.template.json \
  > /dev/null 2>&1

echo "Creating batch-traces data view..."
kapi POST /api/data_views/data_view ${ES_CONFIG_DIR}/batch-traces/batch-traces.dataview.json \
  > ${ES_OUTPUTS_DIR}/batch-traces.dataview.out.json

echo "Creating batch-traces searches..."
kapi POST /api/saved_objects/search/completed-batch-jobs?overwrite=true \
  ${ES_CONFIG_DIR}/batch-traces/completed-batch-jobs.search.json > /dev/null 2>&1

echo "✅ Batch traces initialized"

# ============================================================================
# STEP 11: Batch Metrics — DEPRECATED (skipped)
# The batch-metrics-ds watcher/data-stream approach is deprecated.
# It was non-functional prior to deprecation (watcher never fired because
# all Start events were already matched=true and no new batch-events were
# being ingested).  "Active Application Jobs" (application-events-metrics-ds)
# now provides equivalent tracking.
#
# To initialize manually, run:
#   config/batch-metrics/init-index-batch-metrics.sh
# ============================================================================
echo ""
echo "=== STEP 11: BATCH METRICS — DEPRECATED (skipped) ==="
echo "  See config/batch-metrics/init-index-batch-metrics.sh to initialize manually."

# ============================================================================
# STEP 12: Initialize Spark GC (ILM, Templates, Ingest Pipelines, Data Views, Downsampling)
# ============================================================================
echo ""
echo "=== STEP 12: INITIALIZING SPARK GC ==="

echo "Creating spark-gc ILM policy..."
esapi PUT /_ilm/policy/spark-gc ${ES_CONFIG_DIR}/spark-gc/spark-gc.ilm.json \
  > ${ES_OUTPUTS_DIR}/spark-gc.ilm.out.json

echo "Creating spark-gc-downsampled ILM policy..."
esapi PUT /_ilm/policy/spark-gc-downsampled ${ES_CONFIG_DIR}/spark-gc/spark-gc-downsampled.ilm.json \
  > ${ES_OUTPUTS_DIR}/spark-gc-downsampled.ilm.out.json

echo "Creating spark-gc index template..."
esapi PUT /_index_template/spark-gc-ds ${ES_CONFIG_DIR}/spark-gc/spark-gc-ds.template.json \
  > /dev/null 2>&1

echo "Creating spark-gc ingest pipeline..."
esapi PUT /_ingest/pipeline/logs-spark_gc-default ${ES_CONFIG_DIR}/spark-gc/logs-spark_gc-default.pipeline.json \
  > ${ES_OUTPUTS_DIR}/spark-gc-pipeline.out.json

echo "Attaching downsampling policy to GC data stream..."
if esapi --allow-errors GET "/_data_stream/logs-spark_gc-default" > /dev/null 2>&1; then
  esapi PUT "/logs-spark_gc-default/_settings" -d '{"index.lifecycle.name":"spark-gc-downsampled"}' > /dev/null \
    || echo "  ⚠️  Failed to attach spark-gc-downsampled to logs-spark_gc-default"
fi

echo "Creating spark-gc data view..."
kapi POST /api/data_views/data_view ${ES_CONFIG_DIR}/spark-gc/spark-gc-dv.dataview.json \
  > ${ES_OUTPUTS_DIR}/spark-gc.dataview.out.json

echo "Creating spark-gc searches..."
kapi POST /api/saved_objects/search/spark-gc-search?overwrite=true \
  ${ES_CONFIG_DIR}/spark-gc/spark-gc-search.search.json \
  > ${ES_OUTPUTS_DIR}/spark-gc.search.out.json

echo "✅ Spark GC initialized"

# ============================================================================
# STEP 12.5: Retention floor index templates
# ============================================================================
# Elasticsearch's built-in "logs" and "metrics" index templates (priority 100) roll over but
# have no delete phase, so any data stream that lands on them grows for the life of the
# cluster -- which is how metrics-kubernetes-default reached 460 GB and filled Lab3's root
# filesystem. Attaching a policy to the stream only settles its current backing indices; the
# next rollover takes its settings from whichever template matches.
#
# These templates sit at priority 150: above the built-ins, below this project's full
# specification templates (200+), which set the same policy alongside their own mappings. They
# carry nothing but index.lifecycle.name and compose the stock component templates, so mappings
# are untouched whether or not the full template is installed.
echo ""
echo "=== STEP 12.5: INSTALLING RETENTION FLOOR INDEX TEMPLATES ==="

for lifecycle_template in \
  system-metrics/system-metrics-lifecycle \
  elastic-agent-metrics/elastic-agent-metrics-lifecycle \
  elastic-agent-logs/elastic-agent-logs-lifecycle \
  kubernetes-metrics/kubernetes-metrics-lifecycle \
  gpu-metrics/gpu-metrics-lifecycle \
  spark-gc/spark-gc-lifecycle; do
  lifecycle_name="$(basename "${lifecycle_template}")"
  echo "  Installing ${lifecycle_name}..."
  esapi PUT "/_index_template/${lifecycle_name}" \
    "${ES_CONFIG_DIR}/${lifecycle_template}.template.json" \
    > "${ES_OUTPUTS_DIR}/${lifecycle_name}.template.out.json" \
    || echo "  ⚠️  Failed to install ${lifecycle_name}"
done

echo "✅ Retention floor index templates installed"

# ============================================================================
# STEP 13: Initialize Spark Application Logs (ILM, Templates, Ingest Pipelines, Data Views, Transform, Downsampling)
# ============================================================================
echo ""
echo "=== STEP 13: INITIALIZING SPARK APPLICATION LOGS ==="

echo "Creating spark-logs ILM policy..."
esapi PUT /_ilm/policy/spark-logs ${ES_CONFIG_DIR}/spark-logs/spark-logs.ilm.json \
  > ${ES_OUTPUTS_DIR}/spark-logs.ilm.out.json

echo "Creating spark-logs ingest pipeline..."
esapi PUT /_ingest/pipeline/spark-logs-pipeline ${ES_CONFIG_DIR}/spark-logs/spark-logs-pipeline.pipeline.json \
  > ${ES_OUTPUTS_DIR}/spark-logs-pipeline.out.json

echo "Creating logs-spark-default index template..."
esapi PUT /_index_template/logs-spark-default ${ES_CONFIG_DIR}/spark-logs/logs-spark-default.template.json \
  > ${ES_OUTPUTS_DIR}/logs-spark-default.template.out.json 2>&1

echo "Creating logs-spark-default data stream (force creation for transform)..."
if ! esapi --allow-errors GET /_data_stream/logs-spark-default > /dev/null 2>&1; then
  esapi PUT /_data_stream/logs-spark-default \
    > ${ES_OUTPUTS_DIR}/logs-spark-default.datastream.out.json 2>&1
  echo "  Data stream created"
else
  echo "  (data stream already exists, skipping)"
fi

echo "Creating spark-logs data view..."
kapi POST /api/data_views/data_view ${ES_CONFIG_DIR}/spark-logs/spark-logs.dataview.json \
  > ${ES_OUTPUTS_DIR}/spark-logs.dataview.out.json 2>&1

echo "Creating spark-logs default search..."
kapi POST /api/saved_objects/search/spark-logs-default?overwrite=true \
  ${ES_CONFIG_DIR}/spark-logs/spark-logs-default.search.json \
  > ${ES_OUTPUTS_DIR}/spark-logs.search.out.json 2>&1

# Transform output index (metrics-spark-logs-default): no rollover — dedicated ILM policy.
echo "Creating spark-log-metrics ILM policy (transform output index)..."
esapi PUT /_ilm/policy/spark-log-metrics ${ES_CONFIG_DIR}/spark-logs/spark-log-metrics.ilm.json \
  > ${ES_OUTPUTS_DIR}/metrics-spark-logs.ilm.out.json

echo "Creating spark-logs-metrics-downsampled ILM policy..."
esapi PUT /_ilm/policy/spark-logs-metrics-downsampled ${ES_CONFIG_DIR}/spark-logs/spark-logs-metrics-downsampled.ilm.json \
  > ${ES_OUTPUTS_DIR}/spark-logs-metrics-downsampled.ilm.out.json

echo "Creating metrics index template..."
esapi PUT /_index_template/metrics-spark-logs-default ${ES_CONFIG_DIR}/spark-logs/metrics-spark-logs-default.template.json \
  > ${ES_OUTPUTS_DIR}/metrics-spark-logs.template.out.json 2>&1

echo "Creating metrics data view..."
kapi POST /api/data_views/data_view ${ES_CONFIG_DIR}/spark-logs/spark-log-metrics.dataview.json \
  > ${ES_OUTPUTS_DIR}/metrics-spark-logs.dataview.out.json 2>&1

echo "Creating metrics default search..."
kapi POST /api/saved_objects/search/spark-log-metrics-default?overwrite=true \
  ${ES_CONFIG_DIR}/spark-logs/spark-log-metrics-default.search.json \
  > ${ES_OUTPUTS_DIR}/metrics-spark-logs.search.out.json 2>&1

# Create or update spark-log-metrics transform
echo "Checking if spark-log-metrics transform exists..."
if esapi --allow-errors GET /_transform/spark-log-metrics > /dev/null 2>&1; then
  TRANSFORM_EXISTS=$?
  if [ $TRANSFORM_EXISTS -eq 0 ]; then
    echo "Transform exists, updating..."
    # Stop existing transform
    esapi POST /_transform/spark-log-metrics/_stop?force=true \
      > ${ES_OUTPUTS_DIR}/spark-log-metrics-stop.out.json 2>&1 || true
    # Delete existing transform
    esapi DELETE /_transform/spark-log-metrics?force=true \
      > ${ES_OUTPUTS_DIR}/spark-log-metrics-delete.out.json 2>&1 || true
  else
    echo "Transform does not exist, will create..."
  fi
else
  echo "Transform does not exist, will create..."
fi

# Create transform (index now exists)
echo "Creating spark-log-metrics transform..."
esapi PUT /_transform/spark-log-metrics \
  ${ES_CONFIG_DIR}/spark-logs/spark-log-metrics.transform.json \
  > ${ES_OUTPUTS_DIR}/spark-log-metrics-transform.out.json 2>&1

# Start transform
echo "Starting spark-log-metrics transform..."
esapi POST /_transform/spark-log-metrics/_start \
  > ${ES_OUTPUTS_DIR}/spark-log-metrics-start.out.json 2>&1

echo "✅ Transform created and started"

echo "Applying spark-log-metrics ILM to transform output index..."
if esapi --allow-errors GET "/metrics-spark-logs-default" > /dev/null 2>&1; then
  esapi POST "/metrics-spark-logs-default/_ilm/remove" \
    > ${ES_OUTPUTS_DIR}/metrics-spark-logs.ilm-remove.out.json 2>&1 || true
  esapi PUT "/metrics-spark-logs-default/_settings" \
    -d '{"index.lifecycle.name":"spark-log-metrics","index.lifecycle.rollover_alias":null}' \
    > ${ES_OUTPUTS_DIR}/metrics-spark-logs.settings.out.json 2>&1 || true
  esapi POST "/metrics-spark-logs-default/_ilm/retry" \
    > ${ES_OUTPUTS_DIR}/metrics-spark-logs.ilm-retry.out.json 2>&1 || true
fi

echo "Restoring spark-metrics ILM policy (OTLP data stream)..."
esapi PUT /_ilm/policy/spark-metrics ${ES_CONFIG_DIR}/spark-metrics/spark-metrics.ilm.json \
  > ${ES_OUTPUTS_DIR}/spark-metrics.ilm.restore.out.json

echo "✅ Spark Application Logs initialized"

# ============================================================================
# STEP 14: Initialize OpenTelemetry Traces (ILM, Templates, Data Views)
# ============================================================================
echo ""
echo "=== STEP 14: INITIALIZING OPENTELEMETRY TRACES (DATA STREAM) ==="

echo "Creating extract-application-fields ingest pipeline..."
esapi PUT /_ingest/pipeline/extract-application-fields \
  ${ES_CONFIG_DIR}/otel-traces/extract-application-fields.pipeline.json \
  > ${ES_OUTPUTS_DIR}/otel-traces.pipeline.out.json

echo "Creating spark-semantic-enrichment ingest pipeline..."
esapi PUT /_ingest/pipeline/spark-semantic-enrichment \
  ${ES_CONFIG_DIR}/otel-traces/spark-semantic-enrichment.pipeline.json \
  > ${ES_OUTPUTS_DIR}/otel-traces.semantic-pipeline.out.json

echo "Creating otel-traces ILM policy..."
esapi PUT /_ilm/policy/otel-traces \
  ${ES_CONFIG_DIR}/otel-traces/otel-traces.ilm.json \
  > ${ES_OUTPUTS_DIR}/otel-traces.ilm.out.json

echo "Creating otel-traces data stream template..."
esapi PUT /_index_template/otel-traces \
  ${ES_CONFIG_DIR}/otel-traces/otel-traces.template.json \
  > ${ES_OUTPUTS_DIR}/otel-traces.template.out.json

echo "Creating traces-otel-default data stream if it doesn't exist..."
if ! esapi GET /_data_stream/traces-otel-default >& /dev/null; then
  esapi PUT /_data_stream/traces-otel-default \
    > ${ES_OUTPUTS_DIR}/otel-traces.datastream.out.json 2>&1
  echo "  Data stream created"
else
  echo "  (data stream already exists, skipping)"
fi

echo "Creating/updating otel-traces data view..."
# Note: Kibana doesn't have a cache flush API. When the title/index pattern changes,
# we need to delete and recreate the data view to ensure Kibana UI picks up the change.
# The override: true parameter may not be sufficient if Kibana has cached the old metadata.
# Extract desired title from JSON (using grep/sed as fallback if python3/jq unavailable)
DESIRED_TITLE=$(grep -o '"title"[[:space:]]*:[[:space:]]*"[^"]*"' ${ES_CONFIG_DIR}/otel-traces/otel-traces.dataview.json 2>/dev/null | sed 's/.*"title"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' || echo "")
if [ -n "$DESIRED_TITLE" ]; then
  # Check if data view exists and get its current title
  if kapi --allow-errors GET /api/data_views/data_view/otel-traces > /tmp/otel-dataview-check.json 2>&1; then
    CURRENT_TITLE=$(grep -o '"title"[[:space:]]*:[[:space:]]*"[^"]*"' /tmp/otel-dataview-check.json 2>/dev/null | sed 's/.*"title"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | head -1 || echo "")
    if [ "$CURRENT_TITLE" != "$DESIRED_TITLE" ] && [ -n "$CURRENT_TITLE" ]; then
      echo "  Title mismatch (current: '$CURRENT_TITLE', desired: '$DESIRED_TITLE'), deleting old data view..."
      kapi DELETE /api/data_views/data_view/otel-traces > /dev/null 2>&1 || true
      sleep 1  # Brief pause to ensure deletion completes
    fi
  fi
fi
kapi POST /api/data_views/data_view \
  ${ES_CONFIG_DIR}/otel-traces/otel-traces.dataview.json \
  > ${ES_OUTPUTS_DIR}/otel-traces.dataview.out.json

echo "Creating otel-traces searches..."
kapi POST /api/saved_objects/search/otel-traces?overwrite=true \
  ${ES_CONFIG_DIR}/otel-traces/otel-traces.search.json > /dev/null 2>&1
kapi POST /api/saved_objects/search/spark-applications?overwrite=true \
  ${ES_CONFIG_DIR}/otel-traces/spark-applications.search.json > /dev/null 2>&1
kapi POST /api/saved_objects/search/spark-errors?overwrite=true \
  ${ES_CONFIG_DIR}/otel-traces/spark-errors.search.json > /dev/null 2>&1

echo "✅ OpenTelemetry traces (data stream) initialized"

# ============================================================================
# STEP 15: Initialize Application Events (ILM, Templates, Index, Data Views)
# ============================================================================
echo ""
echo "=== STEP 15: INITIALIZING APPLICATION EVENTS ==="

echo "Creating application-events ILM policy..."
esapi PUT /_ilm/policy/application-events \
  ${ES_CONFIG_DIR}/application-events/application-events.ilm.json \
  > ${ES_OUTPUTS_DIR}/application-events.ilm.out.json

echo "Creating application-events index template..."
esapi PUT /_index_template/application-events \
  ${ES_CONFIG_DIR}/application-events/application-events.template.json \
  > ${ES_OUTPUTS_DIR}/application-events.template.out.json

echo "Creating app-events-000001 index if it doesn't exist..."
if ! esapi GET /app-events-000001 >& /dev/null; then
  # Create app-events-000001 index with alias app-events pointing to it
  esapi PUT /app-events-000001 \
    ${ES_CONFIG_DIR}/application-events/application-events.index.json \
    > ${ES_OUTPUTS_DIR}/application-events.index.out.json
else
  echo "  (app-events-000001 index already exists, skipping)"
fi

echo "Creating application-events data view..."
kapi POST /api/data_views/data_view \
  ${ES_CONFIG_DIR}/application-events/app-events.dataview.json \
  > ${ES_OUTPUTS_DIR}/application-events.dataview.out.json

echo "Creating application-events searches..."
kapi POST /api/saved_objects/search/application-events?overwrite=true \
  ${ES_CONFIG_DIR}/application-events/application-events.search.json > /dev/null 2>&1
kapi POST /api/saved_objects/search/open-operations?overwrite=true \
  ${ES_CONFIG_DIR}/application-events/open-operations.search.json > /dev/null 2>&1
kapi POST /api/saved_objects/search/active-applications?overwrite=true \
  ${ES_CONFIG_DIR}/application-events/active-applications.search.json > /dev/null 2>&1

echo "✅ Application events initialized"

# ============================================================================
# STEP 16: Initialize Application Events Metrics (Templates, Data Streams, Watchers, Data Views)
# ============================================================================
echo ""
echo "=== STEP 16: INITIALIZING APPLICATION EVENTS METRICS ==="

echo "Creating application-events-metrics ILM policy..."
esapi PUT /_ilm/policy/application-events-metrics ${ES_CONFIG_DIR}/application-events-metrics/application-events-metrics.ilm.json \
  > ${ES_OUTPUTS_DIR}/application-events-metrics.ilm.out.json

echo "Creating application-events-metrics index template..."
esapi PUT /_index_template/application-events-metrics-ds ${ES_CONFIG_DIR}/application-events-metrics/application-events-metrics-ds.template.json \
  > /dev/null 2>&1

echo "Creating application-events-metrics data stream if it doesn't exist..."
if ! esapi GET /_data_stream/application-events-metrics-ds >& /dev/null; then
  esapi PUT /_data_stream/application-events-metrics-ds > /dev/null 2>&1
else
  echo "  (data stream already exists, skipping)"
fi

echo "Creating application-events-metrics watcher..."
echo "  (Requires Trial or paid license — Basic does not execute Watcher actions.)"
esapi PUT /_watcher/watch/application-events-metrics ${ES_CONFIG_DIR}/application-events-metrics/application-events-metrics.watcher.json \
  > /dev/null 2>&1

echo "Creating application-events-metrics data view..."
kapi POST /api/data_views/data_view ${ES_CONFIG_DIR}/application-events-metrics/application-events-metrics-ds.dataview.json \
  > ${ES_OUTPUTS_DIR}/application-events-metrics.dataview.out.json

echo "Creating application-events-metrics searches..."
kapi POST /api/saved_objects/search/application-events-counts?overwrite=true \
  ${ES_CONFIG_DIR}/application-events-metrics/application-events-counts.search.json > /dev/null 2>&1

echo "✅ Application events metrics initialized"

# ============================================================================
# STEP 17: Initialize Spark OTel Errors (Index Template, ILM Policy, Data View, Saved Search)
# ============================================================================
echo ""
echo "=== STEP 17: INITIALIZING SPARK OTEL ERRORS ==="

echo "Creating spark-otel-errors ILM policy..."
esapi PUT /_ilm/policy/spark-otel-errors \
  ${ES_CONFIG_DIR}/spark-otel-errors/spark-otel-errors.ilm.json \
  > /dev/null 2>&1

echo "Creating spark-otel-errors index template..."
esapi PUT /_index_template/spark-otel-errors ${ES_CONFIG_DIR}/spark-otel-errors/spark-otel-errors.template.json \
  > /dev/null 2>&1

echo "Creating spark-otel-errors data stream if it doesn't exist..."
if ! esapi GET /_data_stream/logs-spark-otel-errors-default >& /dev/null; then
  esapi PUT /_data_stream/logs-spark-otel-errors-default > /dev/null 2>&1
else
  echo "  (data stream already exists, skipping)"
fi

echo "Creating spark-otel-errors data view..."
kapi POST /api/data_views/data_view ${ES_CONFIG_DIR}/spark-otel-errors/spark-otel-errors.dataview.json \
  > ${ES_OUTPUTS_DIR}/spark-otel-errors.dataview.out.json

echo "Creating spark-otel-errors searches..."
kapi POST /api/saved_objects/search/spark-otel-errors?overwrite=true \
  ${ES_CONFIG_DIR}/spark-otel-errors/spark-otel-errors.search.json > /dev/null 2>&1

echo "✅ Spark OTel errors initialized"

# ============================================================================
# STEP 18: Initialize Watcher History Cleanup (ILM Policy, Template, Cleanup Watcher)
# ============================================================================
echo ""
echo "=== STEP 18: INITIALIZING WATCHER HISTORY CLEANUP ==="

echo "Creating watcher-history ILM policy..."
esapi PUT /_ilm/policy/watcher-history \
  ${ES_CONFIG_DIR}/watcher-history/watcher-history.ilm.json \
  > ${ES_OUTPUTS_DIR}/watcher-history.ilm.out.json

echo "Creating watcher-history index template..."
esapi PUT /_index_template/watcher-history \
  ${ES_CONFIG_DIR}/watcher-history/watcher-history.template.json \
  > ${ES_OUTPUTS_DIR}/watcher-history.template.out.json

echo "Applying ILM policy to existing watcher history indices..."
# Apply ILM policy to any existing watcher history indices
esapi POST "/.watcher-history-*/_settings" -d '{"index.lifecycle.name":"watcher-history"}' > /dev/null 2>&1 || true

echo "Creating watcher-history-cleanup watcher..."
esapi PUT /_watcher/watch/watcher-history-cleanup \
  ${ES_CONFIG_DIR}/watcher-history/watcher-history-cleanup.watcher.json \
  > ${ES_OUTPUTS_DIR}/watcher-history-cleanup.watcher.out.json

echo "✅ Watcher history cleanup initialized"

# ============================================================================
# STEP 18.5: Verify Watcher License and UI Access
# ============================================================================
echo ""
echo "=== STEP 18.5: VERIFYING WATCHER LICENSE AND UI ACCESS ==="

echo "Checking Elasticsearch license for Watcher support..."
LICENSE_INFO=$(esapi GET /_license 2>/dev/null)

if [ $? -eq 0 ] && [ -n "$LICENSE_INFO" ]; then
  LICENSE_TYPE=$(echo "$LICENSE_INFO" | python3 -c "
import sys, json
try:
    d = json.load(sys.stdin)
    license = d.get('license', {})
    license_type = license.get('type', 'unknown')
    print(license_type)
except:
    print('unknown')
" 2>/dev/null || echo "unknown")
  
  # Watcher actions require Trial or a paid tier — not Basic (see elastic.co/subscriptions).
  WATCHER_LICENSES="trial gold platinum enterprise"
  if echo "$WATCHER_LICENSES" | grep -qi "$LICENSE_TYPE"; then
    echo "  ✅ License type: $LICENSE_TYPE (Watcher actions allowed if not expired)"
  else
    echo "  ❌ License type: $LICENSE_TYPE — Watcher actions are not available on Basic."
    echo "     Start Trial (init Step 4), apply a paid license, or reset cluster data for a new trial."
  fi
else
  echo "  ⚠️  Could not retrieve license information"
fi

echo ""
echo "Checking elastic user roles for Watcher access..."
USER_INFO=$(esapi GET /_security/user/elastic 2>/dev/null)

if [ $? -eq 0 ] && [ -n "$USER_INFO" ]; then
  USER_ROLES=$(echo "$USER_INFO" | python3 -c "
import sys, json
try:
    d = json.load(sys.stdin)
    user_info = d.get('elastic', {})
    roles = user_info.get('roles', [])
    print(','.join(roles))
except:
    print('')
" 2>/dev/null || echo "")
  
  if echo "$USER_ROLES" | grep -q "superuser"; then
    echo "  ✅ elastic user has superuser role (includes full Watcher permissions)"
  elif echo "$USER_ROLES" | grep -q "watcher_admin"; then
    echo "  ✅ elastic user has watcher_admin role"
  else
    echo "  ⚠️  elastic user does not have explicit watcher permissions"
    echo "      (Watcher access may still work if user has cluster admin privileges)"
  fi
  echo "  Current roles: $USER_ROLES"
else
  echo "  ⚠️  Could not retrieve elastic user information"
fi

echo ""
echo "✅ Watcher license and UI access verification completed"
echo ""
if echo "$LICENSE_TYPE" | grep -qiE "(trial|gold|platinum|enterprise)"; then
  echo "To access Watcher UI in Kibana:"
  echo "  1. Log in to Kibana at http://\${KB_HOST}:\${KB_PORT}"
  echo "  2. Navigate to: Stack Management > Alerts and Insights > Watcher"
  echo "  3. The elastic user should have full Watcher access via superuser role"
else
  echo "⚠️  Watcher actions are NOT available with license type: $LICENSE_TYPE (Basic)."
  echo "   Fix: POST /_license/start_trial?acknowledge=true (if eligible), or paid license, or"
  echo "   observability stop with delete_volumes + start (lab reset — new trial)."
  echo "   Avoid POST /_license/start_basic on clusters that need Watcher."
fi
echo ""

# ============================================================================
# COMPLETION
# ============================================================================
echo ""
echo "========================================"
echo "✅ ALL INITIALIZATIONS COMPLETE"
echo "========================================"
echo ""
echo "Summary:"
echo "  - Elasticsearch: Available and configured"
echo "  - Kibana: Available with password set"
echo "  - ILM Policies: Created for all indices"
echo "  - Index Templates: Created for all indices"
echo "  - Watchers: Configured for batch events, metrics, and history cleanup"
echo "  - Data Views: Created for all data sources"
echo "  - Searches: Created for all data views"
echo ""
echo "Next steps:"
echo "  1. Verify services at https://\${ES_HOST}:9200 and http://\${KB_HOST}:5601"
echo "  2. Check Kibana data views in Stack Management"
echo "  3. Start sending data from Spark applications"
echo ""
