---
title: Dynatrace and ServiceNow Specification Guide
---

# Dynatrace and ServiceNow Specification Guide

## Purpose

This guide is the **primary reference for application modelers** — senior developers, application architects, and enterprise architects — who define how workloads appear in **ServiceNow CSDM** and **Dynatrace**. It explains what to declare in version-controlled specification files, what runtime labels to apply on workloads, and how the two platforms correlate at deploy and compare time.

Operational install steps (users, MID Server, ACLs, playbooks) remain in [install.md](install.md). Normative YAML schema details remain in [CSDM_Specifications.md](CSDM_Specifications.md). Drift detection workflow is in [DT_SN_Comparison_Process.md](DT_SN_Comparison_Process.md). For why Ansible sometimes reads runtime instead of relying on ServiceNow Discovery alone, see [SN_Tag_Gaps.md](SN_Tag_Gaps.md).

---

## How it fits together

Most enterprises maintain three layers that must stay aligned over time.

The **business model** lives in ServiceNow as CSDM objects — Business Applications, Business Services, and Application Services — and answers portfolio and service-management questions: who owns a capability, how it fits the product map, and which team receives an incident. The **runtime inventory** is what Discovery and the Kubernetes Visibility Agent actually find: pods, containers, hosts, and the label rows attached to those configuration items in **`cmdb_key_value`**. The **observability partition** in Dynatrace holds metrics, logs, traces, and problems, scoped by management zones and tags so alerts do not bleed across environments or products.

Discovery and KVA populate the runtime inventory from deployed workloads. CSDM deploy materializes the business model that would otherwise be entered manually in the ServiceNow UI. The **`servicenow.com/service-instance`** tag on running services is copied into **`cmdb_key_value`** and becomes the join key that binds discovered CIs to Service Instances (Application Services) as members in **`svc_ci_assoc`** for tag-based Service Mapping. Dynatrace uses the same names and boundaries so Event Management, SGC, and topology import land on the correct CMDB objects.

```mermaid
%%{init: {'themeVariables': {'fontSize': '32px', 'fontFamily': 'arial'}}}%%
flowchart TB
  subgraph Spec["Version control"]
    CSDM["*.csdm.yaml"]
    Region["region.yaml"]
    Compose["docker-compose.yml"]
    K8s["K8s manifests"]
  end
  subgraph SN["ServiceNow"]
    BA["Business Application"]
    BS["Business Service"]
    AS["Service Instance"]
    CI["Discovered CIs + cmdb_key_value"]
    SM["Tag-based Service Mapping"]
    BA --> BS --> AS
    AS --> SM
    CI --> SM
  end
  subgraph DT["Dynatrace"]
    MZ["Management zone"]
    Ent["Entities"]
    MZ --> Ent
  end
  CSDM -->|csdm/deploy.yml| BA
  Compose -->|Discovery / KVA| CI
  K8s -->|Discovery / KVA| CI
  AS -.->|names| MZ
  Region --> CSDM
```

A practical modeling order is: declare the ServiceNow CSDM model, author runtime labels on workloads, run native discovery, align Dynatrace partitioning, then use **compare** to detect drift between specification, CMDB, and Dynatrace.

---

## Audience and outcomes

After reading this guide you should be able to explain why each class of model entity exists, declare a CSDM hierarchy in `*.csdm.yaml`, author runtime labels in container or Kubernetes specifications as the single source of truth for deployed tags, choose platform and Service Mapping method, and hand off to operators for deploy, discovery, and compare.

---

## Model entities

### CSDM hierarchy

CSDM specifications declare the Business Application → Business Service → Application Service hierarchy. This model ties discovered, operational configuration items to portfolio and service-management context so observability signals — alerts, errors, SLO breaches, topology changes — can drive Incident, Event Management, Change, and portfolio processes.

| Level | CMDB class | Role |
|-------|------------|------|
| **Business Application** | `cmdb_ci_business_app` | Portfolio or product boundary |
| **Business Service** | `cmdb_ci_service` | Logical capability the organization recognizes |
| **Service Instance** (Application Service) | `cmdb_ci_service_discovered`; reclassed to `cmdb_ci_service_by_tags` when tag-based | Deployable unit that Service Mapping populates and binds to discovered CIs |

Each Service Instance carries a stable **`identifier`** (slug: `[a-z0-9-]+`, max 63 characters) used only as an internal logical key — cross-references within specs, `{host}`/`{host_lower}` expansion, and log labels. It is not sent to ServiceNow and not used in any tag. For tag-based Service Mapping, the join key is the display **`name`**: the workload carries **`servicenow.com/service-instance`** set to that name, sanitized to the Kubernetes label charset when the platform is Kubernetes (for example `Spark Master` → `Spark-Master`).

**Business Application and Business Service relationships are declared only in CSDM** (or the ServiceNow UI) through **`parent_business_application`** and **`parent_business_service`**. Do not repeat those relationships as container labels — they are not join keys and would duplicate authoritative CMDB hierarchy.

CSDM files also carry **`depends_on`**, ownership, location, **`platform`**, and **`service_mapping`** method on each entity explicitly. They do **not** carry Docker Compose service names, Kubernetes recommended labels, or runtime **`servicenow.com/*`** values.

### Region registry

Each management region has a **`region.yaml`** under `specifications/servicenow/regions/<region_id>/`. The registry records CMDB location, Dynatrace tenant and management zone references, the list of CSDM spec files for that region, and compare scope.

### Runtime workload specifications

Runtime workload specifications describe services as they are deployed: Docker Compose files, Kubernetes manifests, Helm charts, or DynaKube configuration. They define images, ports, volumes, and — for Service Mapping — **labels** that Discovery stores in the CMDB.

The container or Kubernetes specification is the **authoritative source** for the **`servicenow.com/service-instance`** label on a running workload. See [Single source of truth for runtime tags](#single-source-of-truth-for-runtime-tags).

---

## Single source of truth for runtime tags

Every tag value on a deployed workload must have **one** authoritative definition. For Docker and Kubernetes, that authority is the **container specification** — not `*.csdm.yaml`.

| Concern | Where it is specified |
|---------|------------------------|
| **`servicenow.com/service-instance` on containers and pods** | `docker-compose.yml`, Kubernetes manifests or templates, DynaKube pod labels |
| **`com.docker.compose.*`, `app.kubernetes.io/*`** | Same container specifications only |
| **Service Instance display `name`** | `*.csdm.yaml` — the **`servicenow.com/service-instance`** label value must equal this name (Kubernetes-sanitized for `platform: kubernetes`); the deploy generates the ServiceNow-side tag population rule from the same name |
| **Service Instance `identifier`** | `*.csdm.yaml` — internal logical key only (cross-references, `{host}` expansion, log labels); not sent to ServiceNow, not used in any tag |
| **BA → BS → AS hierarchy, `depends_on`, ownership** | `*.csdm.yaml` (or ServiceNow UI) only |
| **CMDB `location` on CSDM records** | Explicit **`location`** on each Service Instance in CSDM — a CI field only, not emitted as a workload label |

Do not duplicate Compose service names or Kubernetes label selectors in CSDM. CSDM declares the Application Service and its relationships; the container spec carries everything Discovery must read from the runtime.

Host agents without a container or pod label surface are modeled as a **technology management service** with one Technical Dynamic CI Group over their process CIs, not as per-host service instances and never via the host — see [Modeling Best Practices, statements 3.4–3.7(https://optimiz-my.sharepoint.com/personal/gbrooks_optimiz_ca/Documents/Documents/Technology/CSDM-CMdb/Modeling_Best_Practices.adoc).

---

## Region layout

Version-controlled specifications for a management region live under `specifications/servicenow/regions/<region_id>/`:

| File | Role |
|------|------|
| **`region.yaml`** | Region id, CMDB location, Dynatrace references, list of CSDM spec files, compare scope |
| **`*.csdm.yaml`** | CSDM hierarchy and application services for one stack or domain |
| **`dynatrace-correlation.yaml`** | Optional compare-time join keys |

Register each new `*.csdm.yaml` in **`region.yaml`** → **`csdm_specs`**.

---

## CSDM specifications

CSDM files declare business hierarchy, application services, relationships, and Service Mapping method. **Every entity must declare its own attributes explicitly** — ownership, criticality, environment, and location are not inherited from file-level defaults. Compare validates that each entity in a specification file declares required attributes before drift analysis runs.

### Business application

```yaml
business_applications:
  - name: Data and Analytic Services
    identifier: data-and-analytic-services
    short_description: Data processing and analytics platform services
    operational_status: "1"
    active: "true"
    business_owner: example-owner
    it_application_owner: example-owner
```

### Business service

```yaml
business_services:
  - name: Apache Spark
    identifier: apache-spark
    short_description: Distributed data processing cluster
    operational_status: "1"
    parent_business_application: Data and Analytic Services
    owned_by: example-owner
    business_criticality: "4 - not critical"
```

### Application service — Docker platform

```yaml
service_instances:
  - name: Elasticsearch
    identifier: elasticsearch
    short_description: Elasticsearch — HTTPS API
    operational_status: "1"
    parent_business_service: Elasticsearch
    platform: docker
    service_mapping: tags
    discover: false
    environment: on-prem
    location: my-region
    owned_by: example-owner
    business_criticality: "4 - not critical"
    depends_on:
      - OpenTelemetry Collector
      - Logstash
      - Elasticsearch
```

The display **`name`** must appear on the running container as **`servicenow.com/service-instance: Elasticsearch`** in the Compose file. Docker labels carry the exact display name — spaces are allowed (for example `servicenow.com/service-instance: OpenTelemetry Collector`).

### Application service — Kubernetes platform

```yaml
service_instances:
  - name: Spark Master
    identifier: spark-master
    short_description: Spark master StatefulSet
    operational_status: "1"
    parent_business_service: Apache Spark
    platform: kubernetes
    service_mapping: tags
    discover: false
    environment: on-prem
    location: my-region
    owned_by: example-owner
    business_criticality: "4 - not critical"
    depends_on:
      - OpenTelemetry Collector
      - Logstash
      - Elasticsearch
```

Do **not** declare Application Service → `cmdb_ci_linux_server` `depends_on` edges. Host placement is reached through discovered workload CIs (for example pod **Runs on** host).

Pod templates must carry **`servicenow.com/service-instance: Spark-Master`** — the display name sanitized to the Kubernetes label charset (`Spark Master` → `Spark-Master`). When one pod template serves multiple Service Instances (for example Dynatrace OneAgent per node), set the label explicitly per pod — not by inferring from pod name prefixes.

### Application service — host platform

```yaml
service_instances:
  - name: "Elastic Agent ({host})"
    identifier: "elastic-agent-{host_lower}"
    short_description: "Elastic Agent on {host}"
    operational_status: "1"
    parent_business_service: Elastic Agent
    platform: host
    service_mapping: tags
    discover: false
    environment: on-prem
    location: my-region
    owned_by: example-owner
    business_criticality: "4 - not critical"
    expand:
      inventory_group: k8s_nodes
```

### Application service — SaaS or manual mapping

```yaml
service_instances:
  - name: Dynatrace Tenant
    identifier: dynatrace-tenant
    platform: saas
    service_mapping: manual
    discover: false
    owned_by: example-owner
    business_criticality: "4 - not critical"
```

No runtime tags; map manually or through SGC import.

---

## Container and Kubernetes specifications

Container and Kubernetes specifications describe **what is deployed**. For tag-based Service Mapping, each service or pod template must include the **`servicenow.com/service-instance`** label that Discovery copies into **`cmdb_key_value`**.

After you change labels, redeploy the workload so running objects match the specification, then allow Discovery or KVA to refresh the CMDB. **`discovery/k8s/start.yml`** copies pod labels from the cluster into **`cmdb_key_value`** when KVA has not yet ingested them.

### Required ServiceNow labels

| Label key | Required? | Notes |
|-----------|-----------|-------|
| `servicenow.com/service-instance` | **Yes** | Must equal the CSDM Service Instance display **`name`** — Kubernetes-sanitized for `platform: kubernetes` (characters outside `A-Za-z0-9._-` collapse to `-`, leading/trailing `-._` stripped); exact name with spaces allowed for Docker Compose and host platforms |

This is the only ServiceNow label. Do **not** add environment, location, business-application, or business-service labels: BA and BS relationships belong only in CSDM, and `environment`/`location` are CI fields on the service record, not workload labels.

### Docker Compose example

```yaml
services:
  elasticsearch:
    image: elasticsearch:8.15.0
    labels:
      com.docker.compose.project: observability
      com.docker.compose.service: elasticsearch
      servicenow.com/service-instance: Elasticsearch
```

### Kubernetes pod template example

```yaml
metadata:
  labels:
    app.kubernetes.io/name: spark-master
    app.kubernetes.io/component: master
    servicenow.com/service-instance: Spark-Master
```

### Per-node Kubernetes workloads (Dynatrace OneAgent)

Dynatrace OneAgent is the one workload that needs a **post-deploy labeling step** in addition to normal pod template labels. DynaKube creates a single DaemonSet for all nodes; the DynaKube CR can set **shared** labels on every OneAgent pod, but each node maps to a **different** Service Instance in CSDM (one OneAgent service per node). Kubernetes cannot vary `servicenow.com/service-instance` per node from one static DaemonSet template without per-node manifests.

The labeling step is **not** a separate modeling path — it sets the same explicit join key every other workload carries in its spec:

1. **`apply_dynakube.yml`** applies shared labels from `dynakube.yaml.j2` and runs **`label_oneagent_servicenow.yml`** once OneAgent pods are ready.
2. **`discovery/k8s/start.yml`** re-applies per-node service-instance labels when pods are recreated (for example after a DynaKube rollout) without a full Dynatrace deploy.
3. **`discovery/k8s/start.yml`** reads labels from the cluster into `cmdb_key_value` — the same bridge used for Spark and other pods.

There is no name-prefix inference: each pod receives an explicit `servicenow.com/service-instance` label for its node's Service Instance.

---

## Compare outputs

Running **`compare.yml`** writes a timestamped directory under **`tmp/compare/`** (gitignored):

| File | Purpose |
|------|---------|
| **`DT_SN_Model_Comparison.json`** | Raw export: full ServiceNow CMDB slice and Dynatrace tenant entities collected for the run, plus CSDM intent parsed from `*.csdm.yaml`. Default scope is **all** CMDB / **all** tenant — not limited to a single lab location. |
| **`DT_SN_Model_Comparison_Report.json`** | Annotated report: findings (severity, category, resolution steps), inventory sections, and deep links to ServiceNow and Dynatrace entities. |

**Report structure (v1.2):**

- **`scope_applied`** — what was actually filtered during the run (`servicenow.mode`, `dynatrace.mode`, optional location or management zone). Default: `all` on both platforms.
- **`csdm_intent_sources`** — which CSDM specification files were loaded for comparison. Each entry has a **`registry`** block (scope unit id, region id, location — metadata about where intent came from) and an **`intent`** block (parsed application services). Registry fields are **not** the compare boundary unless you enable scope filters.
- **`findings`** — flat list of drift and alignment issues (`servicenow_tags`, `cross_platform_alignment`, `dynatrace_setup`, etc.).
- **`inventory`** — host alignment, application service diff, tag bindings, Dynatrace entity summaries.

Optional filters (enterprise repair scope):

```bash
ansible-playbook ... -e sn_compare_filter_by_cmdb_location=true
ansible-playbook ... -e sn_compare_filter_by_dynatrace_mz=true
```

See [DT_SN_Comparison_Process.md](DT_SN_Comparison_Process.md) for the full workflow.

### Presentation

**[DT_SN_Concepts.odp](DT_SN_Concepts.odp)** — high-level slides for model enrichment and cross-correlation (regenerate with `specifications/servicenow/docs/tools/build_dt_sn_concepts_odp.py`).

---

## How tags reach the CMDB

| Platform | Workload | CMDB CI | Typical ingestion |
|----------|----------|---------|-------------------|
| Docker | Compose service | `cmdb_ci_docker_container` | **`discovery/docker/start.yml`** label sync (Docker Pattern enriches the container graph but not custom label rows) |
| Kubernetes | Pod | `cmdb_ci_kubernetes_pod` | KVA Informer (source `system`); **`k8s/tasks/sync-pod-labels.yml`** bridges gaps |
| Host | systemd agent | process CI `cmdb_ci_appl` (e.g. `elastic-agent@lab1`), in a Technical Dynamic CI Group; `DT_TAGS` copied to the CI by `discovery/host/deploy.yml` | sn-sync (`dynamic_ci_groups`) |

All Ansible label mirrors match and copy only **`servicenow.com/*`** keys. Tag-based Service Mapping matches **`servicenow.com/service-instance`** only; matching CIs become service members in **`svc_ci_assoc`**.

---

## Dynatrace alignment

Define ServiceNow boundaries first, then configure Dynatrace to match. Use **`compare.yml`** to verify alignment — [DT_SN_Comparison_Process.md](DT_SN_Comparison_Process.md).

### `DT_*` variables in `vars/variables.yaml`

Ansible still defines **`DT_TENANT_URL`**, **`DT_API_URL`**, tokens, and partitioning keys such as **`DT_MANAGEMENT_ZONE`** for Dynatrace deploy playbooks. The same values also appear in **`region.yaml`** and **`dynatrace-correlation.yaml`**; compare loads correlation from the region first and uses **`DT_*`** only as fallback.

---

## Modeler workflow

1. Author or update **`*.csdm.yaml`** — hierarchy, explicit attributes on each entity, **identifiers**, platform, **`depends_on`**, Service Mapping method.
2. Register the spec in **`region.yaml`**.
3. Add the **`servicenow.com/service-instance`** label and platform labels to container or Kubernetes specifications, using the service instance display **`name`** (Kubernetes-sanitized on Kubernetes).
4. Deploy workloads so Discovery and KVA see current labels.
5. Run **`csdm/deploy.yml`** to create or update Service Instances in the CMDB; for tag-based services it also sets the tag population rule (via the `/populate_tags` Scripted REST API) and triggers membership recalculation.
6. Run native discovery; run **`discovery/k8s/start.yml`** when needed.
7. Ensure the **Service Instance** tag category exists (**`service-mapping/tasks/ensure-tag-categories.yml`**) — [Tag_Based_Service_Mapping.md](Tag_Based_Service_Mapping.md).
8. Run **`compare.yml`** and review **`DT_SN_Model_Comparison_Report.json`** for drift.

---

## Related documents

| Document | Role |
|----------|------|
| [SN_Tag_Gaps.md](SN_Tag_Gaps.md) | Native ServiceNow tag ingestion vs Ansible workarounds |
| [CSDM_Specifications.md](CSDM_Specifications.md) | Normative YAML schema and deploy processor rules |
| [Tag_Based_Service_Mapping.md](Tag_Based_Service_Mapping.md) | ServiceNow UI: tag categories and application service filters |
| [install.md](install.md) | Instance prerequisites, ACLs, phased install |
| [DT_SN_Comparison_Process.md](DT_SN_Comparison_Process.md) | Compare workflow and finding categories |
