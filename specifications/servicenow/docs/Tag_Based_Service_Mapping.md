# Tag-Based Service Mapping — Brooks Lab

This guide explains **where and how** tag-based Service Mapping is configured on the ServiceNow instance for service instances declared in `csdm.yaml` with `service_mapping: tags`.

Tag-based mapping matches discovered workload CIs to service instances using **`cmdb_key_value`** rows (label key → value on each CI). The deploy processor creates the CSDM hierarchy and configures the tag population rule on each service; the Service Populator adds matching CIs as members in **`svc_ci_assoc`**.

## Prerequisites (automation in this repo)

| Step | Playbook | Purpose |
|------|----------|---------|
| 1 | `csdm/deploy.yml` | Create BA / BS / service instance CIs; configure tag population rules |
| 2 | `discovery/docker/start.yml` | Sync containers; upsert `servicenow.com/*` on container CIs |
| 3 | **Docker Pattern** horizontal discovery on Lab3 (`discovery/start.yml --tags discovery_scan`) | Enriches container/process relationships (vertical SM) |
| 4 | KVA + `discovery/k8s/start.yml` | K8s pod CIs; KVA copies pod labels (including `servicenow.com/service-instance`); pod sync mirrors `servicenow.com/*` |
| 5 | `discovery/host/deploy.yml` | Copies `servicenow.com/*` tags from Dynatrace process nodes to their process CIs (the SaaS connector does not import process tags). Host agents are **not** tag-based services: they are a TMS/TMO with a Technical Dynamic CI Group (see [Modeling Best Practices(https://optimiz-my.sharepoint.com/personal/gbrooks_optimiz_ca/Documents/Documents/Technology/CSDM-CMdb/Modeling_Best_Practices.adoc), agents and daemons installed on hosts) |
| 6 | **Instance UI** (below) | Verify the Tag Category + tag population rule on each service instance |

### cmdb_key_value and table ACLs

**`cmdb_key_value`** (list label: **Key Values**) is a **CMDB table**, not a role. Tag-based Service Mapping reads label key/value pairs from this table. KVA and Discovery write rows as the internal user **`system`**, which bypasses REST table ACLs that block the automation account.

On **optimizincdemo1**, **`admin_brooks_lab`** already has **`cmdb_inst_admin`**, **`sn_cmdb_admin`**, **`ecmdb_admin`**, **`discovery_admin`**, and related CMDB roles — but REST **POST** to **`cmdb_key_value`** still returns:

```text
ACL Exception Insert Failed due to security constraints
```

So **`cmdb_inst_admin` does not grant insert on `cmdb_key_value`** on this instance. **`discovery/docker/start.yml`** can read and upsert labels only after a **table ACL** change (or an elevated import path).

#### How to fix (instance admin with security_admin)

Follow **`docs/install.md` [§6.3 — Enable automation to update key-value pairs](../docs/install.md#63-enable-automation-to-update-key-value-pairs)** (rationale, ACL steps, verification, and re-run commands).

Requires **`security_admin`** elevation to create or edit ACL rules.

#### Other options

- **Import Set / Transform** into **`cmdb_key_value`** (if your process allows batch load).
- **Scripted REST** endpoint that inserts rows under an elevated application scope (more work; use only if ACL change is not acceptable).
- **Manual** entry via **`cmdb_key_value.list`** (not scalable).

Until label rows exist, configure tag-based Service Mapping rules in the UI but Docker application services will not bind to container CIs.

Verify labels in CMDB:

```text
cmdb_key_value.list  →  key=servicenow.com/service-instance
```

Each observability Docker container should have a row whose **value** matches the service instance **display name** (the `name:` attribute) in `csdm.yaml` (for example `Grafana`, `Elasticsearch`).

## Where to configure tag-based rules (ServiceNow UI)

Navigation (Zurich / Service Mapping Workspace):

1. **All** → **Service Mapping** → **Service Mapping Workspace**
2. Left nav: **Tag-Based Mapping**
   - **Tag Categories** — normalize label keys
   - **Tag-Based Service Families** — group categories into service definitions
   - **Service Candidates** — auto-generated combinations (optional path for net-new services)

Direct list URLs (replace instance host):

- Tag Categories: `https://<instance>/now/svc-map/tag-categories`
- Tag-Based Service Families: `https://<instance>/now/svc-map/tag-based-service-families`
- Service Candidates: `https://<instance>/now/svc-map/service-candidates`

Required role: **`service_mapping_admin`** on Zurich ( **`sm_admin`** is often absent). Classic UI: Filter Navigator → **CI tag categories** (`svc_tag_categories_list.do`). Workspace `/now/svc-map/tag-categories` requires full **`sn_itom_map_app`** Store entitlement.

## Tag Categories to create

One category covers all workloads in this lab (created automatically by `ansible/playbooks/servicenow/service-mapping/tasks/ensure-tag-categories.yml`; key variable `sn_csdm_tag_key_service_instance` in `service-mapping/common/vars.yml`):

| Tag Category (display name) | Label key to include | Used for |
|----------------------------|------------------------|----------|
| **Service Instance** | `servicenow.com/service-instance` | Primary map key — value is the service instance **display name** (`name:` in `csdm.yaml`; K8s-sanitized for `platform: kubernetes`) |

For Kubernetes-only services, also map **`app.kubernetes.io/name`**, **`app.kubernetes.io/component`**, and **`app.kubernetes.io/part-of`** if you use family-based candidates instead of per-service filters.

## Which service instances need tag-based mapping

### Observability Docker Compose (`specifications/servicenow/regions/brooks-lab/observability-platform.csdm.yaml`)

All seven use `service_mapping: tags`. The **`servicenow.com/service-instance`** label value must match the service instance **display name**. See [DT_SN_Specification_Guide.md](DT_SN_Specification_Guide.md) for compose label examples.

| Service Instance | Display name (tag value) | Compose service |
|--------------------|------------------------|-----------------|
| Elasticsearch | `Elasticsearch` | `es01` |
| Kibana | `Kibana` | `kibana` |
| Grafana | `Grafana` | `grafana` |
| Prometheus | `Prometheus` | `prometheus` |
| Grafana Tempo | `Grafana Tempo` | `tempo` |
| OpenTelemetry Collector | `OpenTelemetry Collector` | `otel-collector` |
| Logstash | `Logstash` | `logstash01` |

### Spark Kubernetes (`specifications/servicenow/regions/brooks-lab/spark.csdm.yaml`)

Values are the display names sanitized to the Kubernetes label charset (illegal characters collapse to `-`).

| Service Instance | Tag value (K8s-sanitized) | Runtime labels |
|--------------------|------------|----------------|
| Spark Master | `Spark-Master` | `servicenow.com/service-instance` on pod + `app.kubernetes.io/*` (KVA) |
| Spark History Server | `Spark-History-Server` | … |
| Spark Worker | `Spark-Worker` | same value on every worker pod (all nodes) |

Sync canonical tags: `discovery/k8s/start.yml` (included in `discovery/k8s/start.yml`).

### Host agents (tag-based, per node)

| Spec file | Service Instance pattern | Tag target CI |
|-----------|----------------------------|---------------|
| `elastic-agent.csdm.yaml` | none — TMS/TMO + Dynamic CI Group `Elastic Agents (brooks-lab)` (`nameSTARTSWITHelastic-agent@` on `cmdb_ci_appl`) | — |

Run `discovery/host/deploy.yml` after CSDM deploy.

### Kubernetes agent pods (tag-based, per node)

| Spec file | Service Instance pattern | Tag target CI |
|-----------|----------------------------|---------------|
| `dynatrace-monitoring.csdm.yaml` | `Dynatrace OneAgent (Lab1)` … (K8s-sanitized on the pod, e.g. `Dynatrace-OneAgent-Lab1`) | `cmdb_ci_kubernetes_pod` (Dynakube OneAgent pod) |

Run `discovery/k8s/start.yml`. Do **not** use tag-based mapping for host agents: the base-system traversal rule *Application > Runs on::Runs > Hardware* (reverse) pulls every application on the host into the service, even when the tag is on the process CI. Model the agent as a TMS/TMO with a Technical Dynamic CI Group.

### Excluded from tag-based SM

| Service Instance | Reason |
|--------------------|--------|
| **Dynatrace Tenant** | `service_mapping: manual` (SaaS) |
| Synthetic / test CIs | `csdm/test/*` |

## How to attach tags to an existing CSDM service instance

We pre-create service instance records via `csdm/deploy.yml` → `sn-sync-inject`; services with `service_mapping: tags` are reclassed to **`cmdb_ci_service_by_tags`**, and inject configures the tag population rule automatically (`/populate_tags` Scripted REST API under `service-mapping/`, which calls `SMServiceByTagsUtils.updateServiceFromTagsList()` and triggers `SNC.ServicePopulatorRunner('INTERACTIVE')`). Do **not** create duplicate services from Service Candidates unless you retire the CSDM-created CI first.

Manual UI path (verification / troubleshooting only — the deploy automates this):

1. Open **Configuration** → **Application Services** (or `cmdb_ci_service_by_tags.list`).
2. Open the service instance (for example **Grafana**).
3. Use **Service Mapping** related links / **Manage Service Map** (wording varies by version).
4. Add population method **Tags** (or run **Convert to tag-based service** wizard if offered — **irreversible**; prefer adding tag filter without class conversion when possible).
5. Define tag filter: **`servicenow.com/service-instance`** = **`Grafana`** (the service instance display name from `csdm.yaml`; K8s-sanitized for `platform: kubernetes`, e.g. `Spark-Worker`).
6. Save and run **Update map** / wait for the tag-based scheduled job.
7. Confirm the Docker container CI (or K8s pod/deployment) appears as a member in **`svc_ci_assoc`**.

Alternative (family-based, net-new services): define a **Tag-Based Service Family** using the Service Instance category, review **Service Candidates**, and create maps — only when not using CSDM-precreated service instances.

## Traversal rules

Default **`svc_traversal_rules`** on the instance control parent/child edges in tag-based maps (for example Docker container → Linux Server). Review in **Service Mapping** → **Traversal Rules** if maps appear flat.

## Automation reference

```bash
cd automation/ansible
# Target instance: -e target=demo1|demo3 (default: the active instance), on every command.

# Repopulate containers + cmdb_key_value labels + retire stale container CIs
ansible-playbook -i inventory.yml playbooks/servicenow/discovery/docker/start.yml \
  -e @../vars/secrets.yaml

# Kubernetes pod servicenow.com labels (after KVA sync)
ansible-playbook -i inventory.yml playbooks/servicenow/discovery/k8s/start.yml \
  -e @../vars/secrets.yaml

# Host agent servicenow.com labels on the agents' process CIs
ansible-playbook -i inventory.yml playbooks/servicenow/discovery/host/deploy.yml \
  -e @../vars/secrets.yaml

# Diagnose
ansible-playbook -i inventory.yml playbooks/servicenow/csdm/diagnose.yml \
  -e @../vars/secrets.yaml
```

## Related documents

- [DT_SN_Specification_Guide.md](DT_SN_Specification_Guide.md) — **primary modeling guide** (CSDM + runtime labels + Dynatrace alignment)
- [CSDM_Specifications.md](CSDM_Specifications.md) — normative `service_mapping: tags` rules
- [Business_Service_Offerings.md](Business_Service_Offerings.md) — BSO/BS/service-instance relationship schema
- [ServiceNow Quick Start Guide for Service Mapping](https://www.servicenow.com/community/itom-articles/quick-start-guide-for-service-mapping/ta-p/3521583)
