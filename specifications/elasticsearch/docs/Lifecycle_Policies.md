# Elasticsearch Lifecycle Policies for Metrics Downsampling

## Overview

Index Lifecycle Management (ILM) policies with automatic downsampling reduce storage costs while maintaining historical data access. Elasticsearch automatically downsamples metrics data through progressive intervals as it ages.

## Metric Collection Frequency

**Base Sampling Rate**: System metrics are collected at intervals specified by `ES_METRIC_SAMPLING_INTERVAL` (currently **10 seconds**).

- Source: Variable `ES_METRIC_SAMPLING_INTERVAL` in `/vars/variables.yaml`
- Current value: `10s` (Elastic Agent `system/metrics` input default period)
- Configuration: See `elastic-agent/elastic-agent.linux.yml.j2`
- Affects: All system metric data streams (CPU, memory, network, disk, load)
- **Future**: Elastic best practice is 0.5s sampling, to be implemented after aligning on derivative graphing approach

**Note**: Elasticsearch cannot downsample in the Frozen phase, only in Hot, Warm, and Cold.

## Policies

### system-metrics-downsampled

**Location**: `system-metrics/system-metrics-downsampled.ilm.json`

**Applies to**:
- `metrics-system.cpu-default`
- `metrics-system.memory-default`
- `metrics-system.network-default`
- `metrics-system.diskio-default`
- `metrics-system.load-default`

### docker-metrics-downsampled

**Location**: `docker-metrics/docker-metrics-downsampled.ilm.json`

**Applies to**:
- `metrics-docker.cpu-default`
- `metrics-docker.memory-default`
- `metrics-docker.network-default`

### spark-gc-downsampled

**Location**: `spark-gc/spark-gc-downsampled.ilm.json`

**Applies to**:
- `logs-spark_gc-default`

### spark-log-metrics

**Location**: `spark-logs/spark-log-metrics.ilm.json`

**Applies to**:
- `metrics-spark-logs-default` (transform output index; **no rollover**)

### spark-logs-metrics-downsampled

**Location**: `spark-logs/spark-logs-metrics-downsampled.ilm.json`

**Applies to**:
- *(reserved — not used for transform output; transform indices cannot use rollover ILM)*

## Configuration

Retention periods are defined in `/vars/variables.yaml` (lines 36-53) using the following variables:

| Variable | Default Value | Description | ILM Phase Mapping |
|----------|---------------|-------------|-------------------|
| `ES_METRIC_SAMPLING_INTERVAL` | `10s` | Base metric collection frequency | Used in Grafana queries and downsampling |
| `ES_RETENTION_BASE` | `2d` | Hot phase retention (original sampling interval data) | Hot phase duration |
| `ES_RETENTION_5MIN` | `4d` | Warm phase start age (5-minute downsampled data) | Warm phase `min_age` |
| `ES_RETENTION_15MIN` | `8d` | Cold phase start age (15-minute downsampled data) | Cold phase `min_age` |
| `ES_RETENTION_60MIN` | `730d` | Delete threshold (60-minute downsampled data, 2 years) | Delete phase `min_age` |

**ILM Policy Configuration** (from `system-metrics-downsampled.ilm.json`):

| Phase | min_age | Downsample Interval | Variable Reference |
|-------|---------|---------------------|-------------------|
| **Hot** | `0ms` | 5m (after rollover) | `ES_RETENTION_BASE` = 2d (actual hot retention) |
| **Warm** | `4d` | 15m | `ES_RETENTION_5MIN` = 4d |
| **Cold** | `8d` | 60m | `ES_RETENTION_15MIN` = 8d |
| **Delete** | `730d` | - | `ES_RETENTION_60MIN` = 730d (2 years) |

**Note**: The ILM policy uses **absolute ages** (not cumulative). The variables represent the transition points:
- Data remains in Hot phase until `ES_RETENTION_5MIN` (4 days), then transitions to Warm
- Data remains in Warm phase until `ES_RETENTION_15MIN` (8 days), then transitions to Cold
- Data remains in Cold phase until `ES_RETENTION_60MIN` (730 days = 2 years), then is deleted

**Important**: Current retention values are test/lab values for rapid validation. Delete threshold follows Elastic best practice of 2 years for metrics data.

### Enterprise Production Recommendations

For production deployments, consider Elastic's best practices:

| Variable | Production Value | Description |
|----------|------------------|-------------|
| `ES_METRIC_SAMPLING_INTERVAL` | `0.5s` | Elastic best practice for metric sampling |
| `ES_RETENTION_BASE` | `7d` | 1 week high-resolution (base interval → 5m) |
| `ES_RETENTION_5MIN` | `30d` | 1 month at 5m intervals |
| `ES_RETENTION_15MIN` | `90d` | 3 months at 15m intervals |
| `ES_RETENTION_60MIN` | `730d` | 2 years at hourly intervals (best practice) |

**Source**: [Elasticsearch Data Tiers](https://www.elastic.co/guide/en/elasticsearch/reference/current/data-tiers.html)

## Coverage

Every data stream in the cluster must carry one of this project's policies. Elasticsearch's
built-in `logs` and `metrics` templates (priority 100) attach the built-in `logs` / `metrics`
policies, which **roll over but have no delete phase** — anything left on them grows for the life
of the cluster. That is how `metrics-kubernetes-default` reached ~460 GB, filled Lab3's root
filesystem and tainted the node `disk-pressure:NoSchedule`.

| Data stream | Policy | Retention |
|---|---|---|
| `metrics-system.cpu-default` | `system-metrics-downsampled` | delete 730d |
| `metrics-system.memory-default` | `system-metrics-downsampled` | delete 730d |
| `metrics-system.network-default` | `system-metrics-downsampled` | delete 730d |
| `metrics-system.diskio-default` | `system-metrics-downsampled` | delete 730d |
| `metrics-system.load-default` | `system-metrics-downsampled` | delete 730d |
| `metrics-system.filesystem-default` | `system-metrics-downsampled` | delete 730d |
| `metrics-kubernetes-default` | `kubernetes-metrics-downsampled` | delete 730d |
| `metrics-gpu-default` | `gpu-metrics` | per policy |
| `logs-spark_gc-default` | `spark-gc-downsampled` | per policy |
| `logs-elastic_agent-default` | `elastic-agent-logs` | delete 14d |
| `logs-elastic_agent.filebeat-default` | `elastic-agent-logs` | delete 14d |
| `logs-elastic_agent.metricbeat-default` | `elastic-agent-logs` | delete 14d |
| `metrics-elastic_agent.elastic_agent-default` | `elastic-agent-metrics` | delete 14d |
| `metrics-elastic_agent.filebeat-default` | `elastic-agent-metrics` | delete 14d |
| `metrics-elastic_agent.filebeat_input-default` | `elastic-agent-metrics` | delete 14d |
| `metrics-elastic_agent.metricbeat-default` | `elastic-agent-metrics` | delete 14d |

The remaining indices on the cluster are Elasticsearch's own (`.internal.alerts-*`,
`.kibana-*`); the stack manages their lifecycle itself.

### Retention floor templates

Attaching a policy to a data stream settles its *current* backing indices. The next rollover
takes its settings from whichever index template matches, so an attach alone is undone the first
time a stream rolls.

Each family therefore has a `*-lifecycle.template.json` at **priority 150**: above the built-in
`logs` / `metrics` templates (100), below this project's full specification templates (200+),
which set the same policy alongside their own mappings. A retention floor template carries
nothing but `index.lifecycle.name` and composes the stock component templates, so mappings are
identical whether or not the full template is installed. `init-index.sh` STEP 12.5 installs them.

To verify what the next backing index will get:

```bash
esapi POST /_index_template/_simulate_index/metrics-kubernetes-default
```

### Downsampling does not run on these streams

The `downsample` action requires an index in time series mode (TSDS). None of the streams above
is TSDS today — the stock `metrics` template does not set `index.mode: time_series`, and neither
does `kubernetes-metrics.template.json`.

Measured on this cluster (2026-12-06): ILM **skips** the downsample action on a non-TSDS index
rather than failing it. A probe index rolled over and finished its hot phase at
`action: complete, step: complete`, with no error and no `downsample-5m-*` index produced. So the
policies above still reach their delete phase and retention works — but the storage reduction
these policies are named for is not happening. Making the streams TSDS is a separate change.

Two consequences worth weighing:

- `delete` at 730d assumes downsampled data. `metrics-kubernetes-default` was measured at
  **~2.3 GB in under 3 hours (~20 GB/day)** of raw documents. Undownsampled, 730 days of that is
  far past any disk this lab has, so the delete phase is not a working bound for this stream —
  either shorten it or make the stream TSDS.
- The savings table above this section describes the intended TSDS behaviour, not what the
  cluster does today.

## Automatic Application

ILM policies are automatically created and attached by `init-index.sh` (STEP 10):

```bash
cd /home/gxbrooks/repos/elastic-on-spark/automation/ansible/scripts/elasticsearch
./init-index.sh
```

The script:
1. Creates all 4 downsampling ILM policies
2. Checks if data streams exist
3. Attaches policies to existing data streams
4. Skips gracefully if streams don't exist yet

## Time Series Data Stream (TSDS) Requirements

For downsampling to work, data streams must support time series features:

1. **@timestamp field**: Primary time dimension
2. **Dimensions**: Fields identifying unique series (e.g., `host.name`, `pod.name`)
3. **Metrics**: Numeric fields with proper types (gauge, counter, histogram)

The Elastic Agent automatically configures system and docker metrics as TSDS-compatible.

## Monitoring

### Check Policy Status

```bash
# View ILM policy
esapi GET /_ilm/policy/system-metrics-downsampled

# Check policy attachment
esapi GET /metrics-system.cpu-default/_ilm/explain

# List all ILM policies
esapi GET /_ilm/policy
```

### Verify Downsampling Execution

```bash
# Check for downsampled indices (after 2+ days)
esapi GET '/_cat/indices/.ds-*downsample*?v'

# Monitor ILM execution
esapi GET /metrics-system.cpu-default/_ilm/explain
```

### ILM Service Status

```bash
# Check ILM is running
esapi GET /_ilm/status

# Start ILM if stopped
esapi POST /_ilm/start

# Force ILM to check policies
esapi POST /_ilm/poll
```

### ILM Polling Frequency

**Default**: ILM polls policies every **10 minutes** (`indices.lifecycle.poll_interval`)

This is an Elasticsearch cluster setting, not configurable per-policy. To check current setting:

```bash
# Check ILM poll interval
esapi GET /_cluster/settings?include_defaults=true&filter_path=**.lifecycle.poll_interval
```

**Note**: No custom polling configuration is set in this deployment, so the default 10-minute interval applies.

## Storage Savings

Progressive downsampling provides significant storage reduction:

| Interval | Compression Ratio | Storage Reduction |
|----------|-------------------|-------------------|
| 30s → 5m | 10:1 | ~90% |
| 5m → 15m | 3:1 | ~67% (cumulative ~97%) |
| 15m → 60m | 4:1 | ~75% (cumulative ~99%) |

**Overall**: ~95% storage savings while maintaining 730-day (2-year) retention for downsampled data.

## Limitations

### Irreversible Operation
- Downsampling cannot be reversed
- Original high-resolution data is permanently removed
- Plan retention periods carefully

### Aggregation Compatibility
- Some aggregations don't work on downsampled data
- Percentile aggregations not supported
- Histogram fields cannot be downsampled

### Field Requirements
- Only numeric gauge and counter fields are downsampled
- Text and keyword fields are preserved
- Join relationships are not downsampled

## Grafana Integration

The "Spark System Metrics" dashboard automatically queries the appropriate data:
- Elasticsearch serves downsampled data transparently
- No special dashboard configuration needed
- Queries use standard `-default` index patterns

**Dashboard**: http://GaryPC.local:3000/d/spark-system-metrics-aggregated

### Date Histogram and Derivative Alignment

When using derivative aggregations for rate calculations (network, disk I/O):

1. **Date Histogram Interval**: Must be >= base metric sampling frequency (10s)
2. **Derivative Unit**: Should match the date histogram interval
3. **Critical Rule**: If date_histogram interval < derivative unit, derivative values may be NULL

**Why derivatives return NULL when interval < unit**:

The Elasticsearch derivative aggregation calculates rates by comparing the current bucket's value with a previous bucket that is exactly `unit` time before it. When the date_histogram creates buckets smaller than the derivative unit (e.g., 1s buckets with 10s unit):

- The derivative needs to find a bucket that is exactly `unit` time before the current bucket
- With smaller intervals, it must look back multiple buckets (e.g., 10 buckets for 1s interval with 10s unit)
- If the target bucket is empty (no documents), outside the query window, or misaligned, Elasticsearch returns NULL
- **Solution**: Always ensure `date_histogram.interval >= derivative.unit`, and ideally they should match

**Example of the problem**:
```
Date Histogram: 1s intervals
Derivative Unit: 10s

Buckets:
  10:00:00 → value: 1000
  10:00:01 → derivative needs bucket at 09:59:51 (may not exist or be empty) → NULL
  10:00:02 → derivative needs bucket at 09:59:52 (may not exist or be empty) → NULL
  ...
  10:00:10 → derivative finds bucket at 10:00:00 ✅ (10s before) → Calculated
```

**Recommended Configuration**:
- For current data (< 4 days): Use intervals matching `ES_METRIC_SAMPLING_INTERVAL` (currently 10s) to match base sampling rate
- For downsampled data (4-8 days): Use 5m or larger intervals to match downsampled granularity (5m)
- For older data (8-730 days): Use 15m or larger intervals to match downsampled granularity (15m, 60m)
- Use fixed base interval in queries, let Grafana handle display downsampling (see Derivative_Metric_Calculation.md)

See `/specifications/grafana/docs/Derivative_Metric_Calculation.md` for detailed examples.

## Known Issue: First-Write Race on Fresh Clusters

On a freshly-wiped cluster, `otel-collector`'s Prometheus `remote_write` receiver
retries continuously and can successfully write the very first
`metrics-kubernetes-*` document within seconds of Elasticsearch becoming
healthy — before `init-index.sh` (STEP 7.10) has had a chance to `PUT` the
custom `kubernetes-metrics` index template. Elasticsearch's x-pack-installed
built-in `metrics` template (pattern `metrics-*-*`, priority 100) then wins by
default, auto-creating the data stream with the generic `metrics` ILM policy
instead of `kubernetes-metrics-downsampled`. Once a data stream's first
backing index is created, a template applied afterward does **not**
retroactively change it — only new rollovers/backing indices pick up a newly
matching template.

Observed and fixed once (2026-10-01): `kubernetes-metrics.template.json`'s
priority was raised from 210 to 500 (defensive — all other built-in Elastic
templates seen on this cluster are priority <= 210, but headroom avoids
re-litigating this every time a new x-pack template version ships), and the
data stream was deleted and allowed to recreate once the corrected,
higher-priority template was confirmed in place:

```bash
esapi DELETE /_data_stream/metrics-kubernetes-default
# wait for the next Prometheus scrape/remote_write cycle (~30s) to recreate it
esapi GET /metrics-kubernetes-default/_ilm/explain   # confirm policy: kubernetes-metrics-downsampled
```

Other data streams observed unaffected by this race (their source pipelines
only send data when an actual application event occurs — a Spark chapter
run, an OTel trace — so by the time any real data landed, `init-index.sh` had
already finished creating the matching custom template). If a future reset
shows the same symptom on a different stream, the fix is the same: confirm
the custom template exists and has a comfortably higher priority than any
overlapping built-in template, then delete and let the data stream recreate.

## Troubleshooting

### Downsampling Not Occurring

**Check**:
1. ILM is running: `GET /_ilm/status`
2. Data has rolled over: `GET /_cat/indices/.ds-metrics-*`
3. Data is old enough: Check `age` in `_ilm/explain`
4. No errors: Look for `step_info.error` in `_ilm/explain`

**Solution**: Force rollover if needed:
```bash
esapi POST /metrics-system.cpu-default/_rollover
```

### Policy Not Applying

**Check**: Verify policy attachment
```bash
esapi GET /metrics-system.cpu-default/_settings | grep lifecycle
```

**Solution**: Rerun STEP 10 attachment logic from init-index.sh manually

## References

- **Implementation**: `/observability/DOWNSAMPLING_IMPLEMENTATION.md`
- **Quick Start**: `/observability/QUICK_START_DOWNSAMPLING.md`
- **Elasticsearch Guide**: https://www.elastic.co/guide/en/elasticsearch/reference/8.15/downsampling.html
- **Data Tiers**: https://www.elastic.co/guide/en/elasticsearch/reference/current/data-tiers.html

