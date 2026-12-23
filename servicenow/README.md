# ServiceNow specifications

ServiceNow **configuration** for this repository lives here — outside `ansible/`. Ansible playbooks under `ansible/playbooks/servicenow/` are **management automation** only (deploy, diagnose, compare, discovery, SGC); they read paths from this tree.

## Layout

```
servicenow/
  README.md
  docs/                          # Platform-wide TPG and process docs
  integrations/
    sgc/                         # ServiceNow-side SGC integration artifacts (business rules, scripts)
  regions/
    {region-id}/                 # Management region (enterprise: team / geography / portfolio boundary)
      region.yaml                # Cross-platform registry (CMDB location, Dynatrace tenant/MZ refs, spec list)
      {stack}.csdm.yaml          # CSDM specifications (ServiceNow CMDB/CSDM object definitions)
```

### Optimiz lab (`regions/brooks-lab/`)

| File | Purpose |
|------|---------|
| `region.yaml` | Registry for brooks-lab: CMDB location, Dynatrace tenant/MZ, compare scope, linked specs |
| `observability-platform.csdm.yaml` | Elastic observability stack BA/BS/AS |
| `spark.csdm.yaml` | Apache Spark on Kubernetes |
| `elastic-agent.csdm.yaml` | Elastic Agent per node |
| `dynatrace-monitoring.csdm.yaml` | Dynatrace Tenant and OneAgent AS |

## Specification vs automation

- **`*.csdm.yaml`** — Declarative **specifications**: shorthand for ServiceNow UI/API steps to create Business Applications, Business Services, Application Services, relationships, tags, and discovery triggers. Not “intent”; these are the authoritative model for what should exist in CMDB.
- **`region.yaml`** — Cross-platform join point: links CMDB placement to Dynatrace partitioning and lists which CSDM specs belong to this management region. Compare and deploy automation scan `regions/*/region.yaml`.

## Variables (spec locations outside Git)

Automation resolves specifications from:

| Variable | Default |
|----------|---------|
| `sn_specs_root` | `{repo}/servicenow` |
| `sn_regions_dir` | `{sn_specs_root}/regions` |
| `sn_specs_root_override` | `-e` override when specs are managed outside the clone |

Deploy and compare **sweep** `sn_regions_dir/*/region.yaml` to discover regions. Filter one region with `-e sn_region_filter=brooks-lab`.

## Related paths

| Path | Role |
|------|------|
| `ansible/playbooks/servicenow/` | Ansible playbooks (csdm, discovery, sgc) |
| `servicenow/comparator/` | Python compare (export + report); specs: `entity_taxonomy.yaml`, `dynatrace-correlation.yaml` |

## Adding a management region

1. Create `specifications/servicenow/regions/{region-id}/region.yaml` (copy from `brooks-lab`).
2. Add one or more `{name}.csdm.yaml` specifications per [`~/repos/sn-sync/docs/CSDM_Specifications.md`](../../sn-sync/docs/CSDM_Specifications.md).
3. Point `region.yaml` `dynatrace.tenant_id` and `dynatrace.management_zone` at the Dynatrace specs under `observability/dynatrace/` (management zones, integrations).
4. Prefer `sn-sync-inject` / `sn-sync-delete` from **sn-sync** (see below), or re-run `csdm/deploy.yml`, then `python -m servicenow.comparator` (no registry edit required when using region discovery).

## Python CSDM tools (`sn-sync`)

Normative TPG and CLI docs live in **`~/repos/sn-sync`**. Specs under `regions/` are pure declarative — use operators, not `csdm_op`:

```bash
# One instance at a time (its URL from SN_INSTANCES, its SN_USER<suffix> /
# SN_PASSWORD<suffix>, and its deploy facts file); <id> = demo1 | demo3.
export SN_URL=...
export SN_USER=...
export SN_PASSWORD=...
export SN_SM_POPULATE_TAGS_URI=$(jq -r .sm_rest_populate_tags_uri vars/contexts/servicenow_sm_deploy_<id>.json)

sn-sync-inject --specs-root ~/repos/spark-observability/servicenow --region brooks-lab \
  --inventory ~/repos/spark-observability/ansible/inventory.yml
sn-sync-delete --all --specs path/to/file.csdm.yaml
```

Full env and flag reference: [`sn-sync/docs/usage.md`](../../sn-sync/docs/usage.md).

### Compliance audit

`sn-sync-compliance` audits a region's CSDM model against
[Modeling_Best_Practices.adoc (SharePoint: Technology/CSDM-CMdb)(https://optimiz-my.sharepoint.com/personal/gbrooks_optimiz_ca/Documents/Documents/Technology/CSDM-CMdb/Modeling_Best_Practices.adoc).
It is read-only and names the statement each finding fails:

```bash
sn-sync-compliance --specs-root ~/repos/spark-observability/specifications/servicenow \
  --region brooks-lab --inventory ~/repos/spark-observability/automation/ansible/inventory.yml \
  --out tmp/compliance_brooks-lab.md
```

It separates **non-compliance** (someone wrote the record, a statement says not to) from
**platform artifacts** (ServiceNow's service population rewrites them every run, so Statement
4.6.8.1 forbids deleting them without changing the population call). Exit status is 1 when there
is non-compliance, 0 when only platform artifacts remain.
