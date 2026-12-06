# Elastic Agent self-monitoring metrics

The standalone Elastic Agent reports on its own health into four data streams that no other
specification here owns:

- `metrics-elastic_agent.elastic_agent-default`
- `metrics-elastic_agent.filebeat-default`
- `metrics-elastic_agent.filebeat_input-default`
- `metrics-elastic_agent.metricbeat-default`

They are the metrics counterpart of `elastic-agent-logs/`, and carry the same retention: roll
over at 1 GB or 14 days, delete 14 days after rollover. Agent self-monitoring is for answering
"was the agent collecting last week", not for long-term analysis, so nothing here is downsampled
and nothing is kept for a quarter.

Without this policy the four streams inherit Elasticsearch's built-in `metrics` policy, which
rolls over but has **no delete phase** — they grow for the life of the cluster. See
`../docs/Lifecycle_Policies.md`, "Coverage".

Applied by `init-index.sh` STEP 7.95.
